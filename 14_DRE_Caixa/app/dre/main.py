"""API e servidor web da DRE em regime de caixa."""
import contextlib
import datetime as dt
import hmac
import logging
import os
import threading
import time
from typing import List, Optional

from fastapi import Depends, FastAPI, Header, HTTPException, Query
from fastapi.responses import JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from . import calc, conexoes, etl, pg
from .config import settings

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
log = logging.getLogger("dre.api")

app = FastAPI(title="DRE Caixa", version="2.0.0")
_scheduler = None

_rodando = {}                 # pg_database -> descricao da carga em andamento nesta aplicacao
_rodando_lock = threading.Lock()


@app.exception_handler(conexoes.ConexaoInvalida)
def _h_invalida(_, exc):
    return JSONResponse(status_code=400, content={"detail": str(exc)})


@app.exception_handler(conexoes.SemConexao)
def _h_sem_conexao(_, exc):
    return JSONResponse(status_code=409, content={"detail": str(exc)})


# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------
def _empresas(txt: Optional[str]) -> List[int]:
    if not txt:
        with pg.cursor() as cur:
            cur.execute("SELECT DISTINCT idempresa FROM caixa_empresa ORDER BY 1")
            return [r["idempresa"] for r in cur.fetchall()]
    try:
        return [int(x) for x in txt.split(",") if x.strip()]
    except ValueError:
        raise HTTPException(400, "empresas deve ser uma lista de inteiros separados por virgula")


def _periodos(visao: str, inicio: dt.date, fim: dt.date):
    if visao == "total":
        return ["total"], "'total'"
    if visao == "diaria":
        if (fim - inicio).days > 93:
            raise HTTPException(400, "A visao diaria aceita no maximo 93 dias.")
        dias, d = [], inicio
        while d <= fim:
            dias.append(d.isoformat())
            d += dt.timedelta(days=1)
        return dias, "to_char(dtpagamento, 'YYYY-MM-DD')"
    if visao == "mensal":
        meses, y, m = [], inicio.year, inicio.month
        while (y, m) <= (fim.year, fim.month):
            meses.append("%04d-%02d" % (y, m))
            y, m = (y + 1, 1) if m == 12 else (y, m + 1)
        return meses, "to_char(dtpagamento, 'YYYY-MM')"
    raise HTTPException(400, "visao deve ser mensal, diaria ou total")


def _check(inicio: dt.date, fim: dt.date):
    if fim < inicio:
        raise HTTPException(400, "A data final nao pode ser anterior a inicial.")


def _base(conexao_id: Optional[int]):
    """Conexao (sem senha) a consultar: a informada ou a ativa."""
    if conexao_id is None:
        return conexoes.ativa()
    c = conexoes.obter(conexao_id)
    if not c:
        raise HTTPException(404, "Conexao nao encontrada.")
    return c


def admin(x_admin_token: Optional[str] = Header(None)):
    """Protege as operacoes administrativas (enquanto nao ha login de usuarios)."""
    if not settings.etl_admin_token:
        raise HTTPException(503, "ETL_ADMIN_TOKEN nao configurado: administracao desabilitada.")
    if not x_admin_token or not hmac.compare_digest(x_admin_token.encode(), settings.etl_admin_token.encode()):
        raise HTTPException(401, "Token de administracao invalido.")


# ---------------------------------------------------------------------------
# leitura da DRE (sempre na base ativa)
# ---------------------------------------------------------------------------
@app.get("/api/health")
def health():
    with pg.cursor(settings.pg_control_database) as cur:
        cur.execute("SELECT 1 AS ok")
    return {"status": "ok"}


@app.get("/api/bases")
def bases():
    """Bases cadastradas (so identificacao, sem host/usuario) e qual esta ativa."""
    return [{"id": c["id"], "nome": c["nome"], "ativa": c["ativa"]} for c in conexoes.listar()]


@app.get("/api/filtros")
def filtros():
    base = conexoes.ativa()
    with pg.cursor() as cur:
        cur.execute("SELECT idempresa, COALESCE(nomefantasia, 'Empresa ' || idempresa) AS nome FROM empresa ORDER BY 1")
        empresas = cur.fetchall()
        cur.execute("SELECT iddrecaixa, descricao FROM caixa ORDER BY 1")
        dres = cur.fetchall()
        cur.execute("SELECT min(dtpagamento) AS ini, max(dtpagamento) AS fim FROM fato_caixa")
        faixa = cur.fetchone()
    return {"base": {"id": base["id"], "nome": base["nome"]}, "empresas": empresas, "dres": dres,
            "dados_de": faixa["ini"], "dados_ate": faixa["fim"]}


@app.get("/api/dre")
def dre(inicio: dt.date, fim: dt.date, empresas: Optional[str] = None,
        visao: str = "mensal", iddrecaixa: Optional[int] = None):
    _check(inicio, fim)
    emps = _empresas(empresas)
    periodos, expr = _periodos(visao, inicio, fim)
    with pg.cursor() as cur:
        if iddrecaixa is None:
            cur.execute("SELECT iddrecaixa FROM caixa ORDER BY (dtfimvigencia IS NULL OR dtfimvigencia >= current_date) DESC, iddrecaixa LIMIT 1")
            row = cur.fetchone()
            if not row:
                raise HTTPException(409, "Configuracao da DRE nao carregada nesta base. Execute uma carga em Administracao.")
            iddrecaixa = row["iddrecaixa"]
        cur.execute("SELECT idestrutura, iddregrupo, numsequenciagrupo FROM estrutura WHERE iddrecaixa = %s", (iddrecaixa,))
        estrutura = cur.fetchall()
        cur.execute("SELECT iddregrupo, descricao, tipoagrupador FROM grupo")
        grupos = {r["iddregrupo"]: r for r in cur.fetchall()}
        cur.execute("""SELECT c.tipocomposicao, c.idestrutura, c.idctacontabil, c.iddregrupo, c.tipovalorgrupo
                       FROM estrutura_composicao c JOIN estrutura e USING (idestrutura) WHERE e.iddrecaixa = %s""", (iddrecaixa,))
        comp = cur.fetchall()
        cur.execute("SELECT idctacontabil, classificacao, descricao FROM plano_contas")
        plano = {r["idctacontabil"]: r for r in cur.fetchall()}
        cur.execute("""SELECT iddregrupo, idctacontabil, %s AS periodo, sum(valor) AS valor
                       FROM fato_caixa
                       WHERE dtpagamento BETWEEN %%s AND %%s AND idempresa = ANY(%%s)
                         AND (iddrecaixa = %%s OR iddrecaixa IS NULL)
                       GROUP BY 1, 2, 3""" % expr, (inicio, fim, emps, iddrecaixa))
        fatos = [(r["iddregrupo"], r["idctacontabil"], r["periodo"], r["valor"]) for r in cur.fetchall()]
    linhas = calc.Dre(estrutura, grupos, comp, plano, fatos, periodos).montar()
    return {"inicio": inicio, "fim": fim, "empresas": emps, "visao": visao, "iddrecaixa": iddrecaixa,
            "periodos": periodos, "linhas": linhas}


@app.get("/api/lancamentos")
def lancamentos(inicio: dt.date, fim: dt.date, empresas: Optional[str] = None,
                grupo: Optional[str] = None, conta: Optional[int] = None,
                periodo: Optional[str] = None, limite: int = Query(200, ge=1, le=1000),
                deslocamento: int = Query(0, ge=0)):
    """Lancamentos de um no da arvore. grupo='nc' = nao classificados; conta inclui as subcontas."""
    _check(inicio, fim)
    emps = _empresas(empresas)
    where, args = ["dtpagamento BETWEEN %s AND %s", "idempresa = ANY(%s)"], [inicio, fim, emps]
    if grupo == "nc":
        where.append("iddregrupo IS NULL")
    elif grupo:
        where.append("iddregrupo = %s")
        args.append(int(grupo))
    if conta is not None:
        if conta == 0:
            where.append("idctacontabil IS NULL")
        else:
            where.append("idctacontabil::text LIKE %s")
            args.append("%d%%" % conta)
    if periodo and periodo != "total":
        if len(periodo) == 7:
            where.append("to_char(dtpagamento, 'YYYY-MM') = %s")
        else:
            where.append("dtpagamento = %s::date")
        args.append(periodo)
    clause = " AND ".join(where)
    with pg.cursor() as cur:
        cur.execute("SELECT count(*) AS n, COALESCE(sum(valor), 0) AS soma FROM fato_caixa WHERE " + clause, args)
        tot = cur.fetchone()
        cur.execute("""SELECT dtpagamento, idempresa, cont, origemmovimento, idctacontabil, descrctacontabil,
                              tiponaturezalcto, valor, idtitulo, digitotitulo, idplanilha, nomeusuario,
                              left(complemento, 300) AS complemento
                       FROM fato_caixa WHERE """ + clause + """
                       ORDER BY dtpagamento, idempresa, id LIMIT %s OFFSET %s""", args + [limite, deslocamento])
        itens = cur.fetchall()
    return {"total": tot["n"], "soma": tot["soma"], "itens": itens}


@app.get("/api/conciliacao")
def conciliacao(inicio: dt.date, fim: dt.date, somente_divergentes: bool = True):
    _check(inicio, fim)
    with pg.cursor() as cur:
        cur.execute("""SELECT dia, saldo_dre, saldo_conta_base, diferenca FROM vw_conciliacao
                       WHERE dia BETWEEN %s AND %s AND (NOT %s OR abs(diferenca) >= 0.01) ORDER BY dia""",
                    (inicio, fim, somente_divergentes))
        dias = cur.fetchall()
        cur.execute("""SELECT COALESCE(sum(saldo_dre),0) AS saldo_dre, COALESCE(sum(saldo_conta_base),0) AS saldo_conta_base,
                              COALESCE(sum(diferenca),0) AS diferenca FROM vw_conciliacao WHERE dia BETWEEN %s AND %s""",
                    (inicio, fim))
        total = cur.fetchone()
    return {"total": total, "dias": dias}


# ---------------------------------------------------------------------------
# painel de carga (leitura aberta; aceita conexao_id para olhar outra base)
# ---------------------------------------------------------------------------
def _encerrar_orfas(database):
    """Marca como interrompida uma execucao 'executando' cujo processo ja nao existe."""
    conn = pg.connect(database)
    try:
        with conn.cursor() as cur:
            cur.execute("""UPDATE etl_execucao SET status='interrompida', fim_em=now(),
                           mensagem='Interrompida: a aplicacao foi reiniciada durante a carga.'
                           WHERE status='executando'""")
        conn.commit()
    finally:
        conn.close()


@app.get("/api/etl/status")
def etl_status(conexao_id: Optional[int] = None):
    base = _base(conexao_id)
    db = base["pg_database"]
    colunas = ("id, tipo, inicio, fim, status, linhas, janelas, janelas_total, dt_atual, cancelar, "
               "com_config, mensagem, iniciado_em, fim_em")
    with pg.cursor(db) as cur:
        cur.execute("SELECT %s FROM etl_execucao ORDER BY id DESC LIMIT 15" % colunas)
        execs = cur.fetchall()
    if any(e["status"] == "executando" for e in execs) and etl.disponivel(db):
        _encerrar_orfas(db)               # ninguem segura o lock: a carga morreu
        with pg.cursor(db) as cur:
            cur.execute("SELECT %s FROM etl_execucao ORDER BY id DESC LIMIT 15" % colunas)
            execs = cur.fetchall()
    with pg.cursor(db) as cur:
        cur.execute("SELECT count(*) AS linhas, min(dtpagamento) AS dados_de, max(dtpagamento) AS dados_ate FROM fato_caixa")
        fato = cur.fetchone()
        cur.execute("SELECT max(fim_em) AS ultima_ok FROM etl_execucao WHERE status = 'ok'")
        ultima = cur.fetchone()["ultima_ok"]
        cur.execute("SELECT COALESCE(avg(segundos), 0) AS seg FROM (SELECT segundos FROM etl_janela ORDER BY id DESC LIMIT 60) t")
        seg = float(cur.fetchone()["seg"])
    return {
        "base": {"id": base["id"], "nome": base["nome"], "pg_database": db, "ativa": base["id"] == conexoes.ativa()["id"]},
        "agendamento": settings.etl_cron if settings.etl_ativo else None,
        "agendada": base["agendar"] and settings.etl_ativo,
        "janela_agendada_dias": settings.etl_janela_dias,
        "em_execucao": next((e for e in execs if e["status"] == "executando"), None),
        "execucoes": execs,
        "dados": {**fato, "ultima_ok": ultima},
        "segundos_por_janela": seg,
        "chunk_dias": settings.etl_chunk_dias,
    }


@app.get("/api/etl/execucoes/{exec_id}/janelas")
def etl_janelas(exec_id: int, conexao_id: Optional[int] = None):
    db = _base(conexao_id)["pg_database"]
    with pg.cursor(db) as cur:
        cur.execute("SELECT dtini, dtfim, linhas, segundos FROM etl_janela WHERE exec_id = %s ORDER BY id", (exec_id,))
        return {"janelas": cur.fetchall()}


@app.get("/api/etl/cobertura")
def etl_cobertura(conexao_id: Optional[int] = None):
    """Por mes: linhas, dias com dados e dias com divergencia na conciliacao (lacunas e problemas)."""
    db = _base(conexao_id)["pg_database"]
    with pg.cursor(db) as cur:
        cur.execute("""
            SELECT to_char(m.mes, 'YYYY-MM') AS mes, count(f.id) AS linhas,
                   count(DISTINCT f.dtpagamento) AS dias_com_dados,
                   extract(day FROM (m.mes + interval '1 month - 1 day'))::int AS dias_mes
            FROM generate_series(
                   (SELECT date_trunc('month', min(dtpagamento)) FROM fato_caixa),
                   (SELECT date_trunc('month', max(dtpagamento)) FROM fato_caixa),
                   interval '1 month') AS m(mes)
            LEFT JOIN fato_caixa f ON f.dtpagamento >= m.mes AND f.dtpagamento < m.mes + interval '1 month'
            GROUP BY m.mes ORDER BY m.mes""")
        meses = cur.fetchall()
        cur.execute("""SELECT to_char(dia, 'YYYY-MM') AS mes, count(*) AS n FROM vw_conciliacao
                       WHERE abs(diferenca) >= 0.01 GROUP BY 1""")
        div = {r["mes"]: r["n"] for r in cur.fetchall()}
    for m in meses:
        m["dias_divergentes"] = div.get(m["mes"], 0)
    return {"meses": meses}


# ---------------------------------------------------------------------------
# execucao de cargas
# ---------------------------------------------------------------------------
@contextlib.contextmanager
def _reservar(database):
    with _rodando_lock:
        if database in _rodando:
            raise HTTPException(409, "Ja existe uma carga em andamento nesta base.")
        _rodando[database] = True
    try:
        yield
    finally:
        with _rodando_lock:
            _rodando.pop(database, None)


def _worker(con, inicio, fim, tipo, com_config):
    try:
        etl.run(con, inicio, fim, tipo, com_config=com_config)
    except etl.EtlOcupado:
        log.warning("[%s] carga ignorada: ja ha outra em andamento", con["pg_database"])
    except Exception:
        log.exception("[%s] carga falhou", con["pg_database"])
    finally:
        with _rodando_lock:
            _rodando.pop(con["pg_database"], None)


class CargaIn(BaseModel):
    inicio: dt.date
    fim: dt.date
    config: bool = True
    conexao_id: Optional[int] = None


@app.post("/api/admin/carga", status_code=202, dependencies=[Depends(admin)])
def carga_manual(p: CargaIn):
    _check(p.inicio, p.fim)
    if p.fim > dt.date.today():
        raise HTTPException(400, "A data final nao pode estar no futuro.")
    if (p.fim - p.inicio).days > 366 * 5:
        raise HTTPException(400, "Periodo maior que 5 anos: divida em cargas menores.")
    base = _base(p.conexao_id)
    con = conexoes.obter(base["id"], com_senha=True)
    db = con["pg_database"]
    with _rodando_lock:
        if db in _rodando:
            raise HTTPException(409, "Ja existe uma carga em andamento nesta base.")
        _rodando[db] = True
    try:
        if not etl.disponivel(db):
            raise HTTPException(409, "Ja existe uma carga em andamento nesta base.")
        threading.Thread(target=_worker, args=(con, p.inicio, p.fim, "manual", p.config), daemon=True).start()
    except Exception:
        with _rodando_lock:
            _rodando.pop(db, None)
        raise
    dias = (p.fim - p.inicio).days + 1
    return {"mensagem": "Carga iniciada: %s a %s (%d dias) na base %s." % (p.inicio, p.fim, dias, base["nome"])}


class CancelarIn(BaseModel):
    conexao_id: Optional[int] = None


@app.post("/api/admin/carga/cancelar", dependencies=[Depends(admin)])
def carga_cancelar(p: CancelarIn):
    db = _base(p.conexao_id)["pg_database"]
    conn = pg.connect(db)
    try:
        with conn.cursor() as cur:
            cur.execute("UPDATE etl_execucao SET cancelar = true WHERE status = 'executando'")
            n = cur.rowcount
        conn.commit()
    finally:
        conn.close()
    if not n:
        raise HTTPException(409, "Nenhuma carga em andamento nesta base.")
    return {"mensagem": "Cancelamento solicitado: a carga termina a janela atual e para."}


# ---------------------------------------------------------------------------
# administracao de conexoes
# ---------------------------------------------------------------------------
class ConexaoIn(BaseModel):
    nome: str
    db2_host: str
    db2_port: int = 50000
    db2_database: str
    db2_user: str
    db2_password: Optional[str] = None
    pg_database: Optional[str] = None
    agendar: bool = True


class TesteIn(ConexaoIn):
    id: Optional[int] = None


@app.get("/api/admin/verificar", dependencies=[Depends(admin)])
def verificar():
    return {"ok": True}


@app.get("/api/admin/conexoes", dependencies=[Depends(admin)])
def conexoes_listar():
    return conexoes.listar()


@app.post("/api/admin/conexoes", status_code=201, dependencies=[Depends(admin)])
def conexoes_criar(c: ConexaoIn):
    return conexoes.criar(c.model_dump())


@app.put("/api/admin/conexoes/{conexao_id}", dependencies=[Depends(admin)])
def conexoes_atualizar(conexao_id: int, c: ConexaoIn):
    return conexoes.atualizar(conexao_id, c.model_dump())


@app.delete("/api/admin/conexoes/{conexao_id}", dependencies=[Depends(admin)])
def conexoes_excluir(conexao_id: int):
    c = conexoes.excluir(conexao_id)
    return {"mensagem": "Conexao '%s' removida. O banco PostgreSQL '%s' foi mantido." % (c["nome"], c["pg_database"])}


@app.post("/api/admin/conexoes/{conexao_id}/ativar", dependencies=[Depends(admin)])
def conexoes_ativar(conexao_id: int):
    conexoes.definir_ativa(conexao_id)
    c = conexoes.ativa()
    return {"mensagem": "Base ativa: %s (banco PostgreSQL %s)." % (c["nome"], c["pg_database"])}


@app.post("/api/admin/conexoes/testar", dependencies=[Depends(admin)])
def conexoes_testar(t: TesteIn):
    return conexoes.testar(t.model_dump(exclude={"id"}), conexao_id=t.id)


# ---------------------------------------------------------------------------
# agendamento e ciclo de vida
# ---------------------------------------------------------------------------
def _job_agendado():
    hoje = dt.date.today()
    for con in conexoes.agendadas():
        db = con["pg_database"]
        try:
            with _reservar(db):
                etl.run(con, hoje - dt.timedelta(days=settings.etl_janela_dias), hoje, "agendado")
        except HTTPException:
            log.warning("[%s] carga agendada ignorada: ja ha outra em andamento", db)
        except etl.EtlOcupado:
            log.warning("[%s] carga agendada ignorada: ja ha outra em andamento", db)
        except Exception:
            log.exception("[%s] carga agendada falhou", db)


@app.on_event("startup")
def _startup():
    global _scheduler
    for _ in range(10):          # o banco pode demorar alguns segundos a aceitar conexoes
        try:
            conexoes.iniciar()
            break
        except Exception as exc:
            log.warning("Aguardando o PostgreSQL (%s)...", exc)
            time.sleep(3)
    else:
        raise RuntimeError("PostgreSQL indisponivel")
    if not settings.etl_ativo:
        return
    from apscheduler.schedulers.background import BackgroundScheduler
    from apscheduler.triggers.cron import CronTrigger
    _scheduler = BackgroundScheduler(timezone=settings.timezone)
    _scheduler.add_job(_job_agendado, CronTrigger.from_crontab(settings.etl_cron, timezone=settings.timezone),
                       id="etl", max_instances=1, coalesce=True)
    _scheduler.start()
    log.info("ETL agendado: %s (%s)", settings.etl_cron, settings.timezone)


@app.on_event("shutdown")
def _shutdown():
    if _scheduler:
        _scheduler.shutdown(wait=False)


_static = os.path.join(os.path.dirname(os.path.dirname(__file__)), "static")
app.mount("/", StaticFiles(directory=_static, html=True), name="static")
