"""ETL DB2 -> PostgreSQL.

Estrategia:
  1. Copia integral da configuracao da DRE e do plano de contas (tabelas pequenas).
  2. Para cada janela de datas (ETL_CHUNK_DIAS), executa a consulta analitica no DB2 para TODAS as
     empresas da DRE de uma vez e substitui no PostgreSQL as linhas daquela janela (delete + insert
     na mesma transacao). Isso e idempotente: reexecutar nao duplica.
     (Rodar por empresa isolada nao serve: o bloco 2 da consulta pode devolver linhas de outra empresa.)
  3. Carrega o saldo diario das contas base (CONTABIL_SALDO) para a conciliacao.

Cada carga roda contra UMA conexao (um DB2 de origem e um banco PostgreSQL de destino) e grava o
andamento em etl_execucao/etl_janela do banco de destino, para o painel de acompanhamento.
"""
import argparse
import datetime as dt
import logging
import sys
import time
from decimal import Decimal, InvalidOperation

from psycopg2.extras import execute_values

from . import conexoes, db2, pg
from .config import settings
from .config_queries import CONFIG_TABLES, SALDO_BASE_SQL

log = logging.getLogger("dre.etl")
LOCK_KEY = 7240001

FATO_COLS = [
    "cont", "idctacontabil", "idplanilha", "idplanilha2", "tiponaturezalcto", "valor",
    "origemmovimento", "dtpagamento", "idempresa", "tiponaturezacta", "complemento", "flagagrupado",
    "idusuario", "nomeusuario", "idcaixa", "idrecebimento", "idabertura", "idtitulo", "digitotitulo",
    "idctacontabil1", "descrctacontabil", "dtalteracao", "iddregrupo", "iddrecaixa",
]
INSERT_FATO = "INSERT INTO fato_caixa (%s, carga_id) VALUES %%s" % ", ".join(FATO_COLS)
IDX_DATA = FATO_COLS.index("dtpagamento")


class EtlOcupado(RuntimeError):
    pass


def _dec(value):
    """O driver DB2 devolve DECIMAL como texto, com virgula conforme o locale."""
    if value is None:
        return None
    if isinstance(value, Decimal):
        return value.quantize(Decimal("0.01"))
    try:
        return Decimal(str(value).strip().replace(",", ".")).quantize(Decimal("0.01"))
    except InvalidOperation:
        raise ValueError("valor numerico invalido vindo do DB2: %r" % (value,))


def _text(value):
    return None if value is None else str(value).strip()


def _ts(value):
    if value is None or isinstance(value, (dt.datetime, dt.date)):
        return value
    txt = str(value).strip()   # formato DB2: YYYY-MM-DD-HH.MM.SS.ffffff
    for fmt in ("%Y-%m-%d-%H.%M.%S.%f", "%Y-%m-%d %H:%M:%S.%f", "%Y-%m-%d"):
        try:
            return dt.datetime.strptime(txt, fmt)
        except ValueError:
            continue
    return None


def to_fato(row, carga_id):
    r = list(row)
    r[5] = _dec(r[5])
    for i in (10, 13, 17, 18, 20):          # complemento, nomeusuario, idtitulo, digitotitulo, descr.
        r[i] = _text(r[i])
    r[21] = _ts(r[21])
    return tuple(r) + (carga_id,)


# ---------------------------------------------------------------------------
def chunks(inicio, fim, dias):
    cur = inicio
    while cur <= fim:
        end = min(cur + dt.timedelta(days=dias - 1), fim)
        yield cur, end
        cur = end + dt.timedelta(days=1)


def sync_config(db2c, pgc):
    """Recarrega as tabelas de configuracao (copia integral)."""
    with pgc.cursor() as cur:
        for tabela, cols, sql in CONFIG_TABLES:
            rows = db2.fetch_all(db2c, sql)
            cur.execute("DELETE FROM %s" % tabela)
            if rows:
                execute_values(cur, "INSERT INTO %s (%s) VALUES %%s" % (tabela, ", ".join(cols)), rows)
            log.info("config %-22s %5d linhas", tabela, len(rows))
    pgc.commit()


def _empresas(pgc, override=None):
    if override:
        return list(override)
    with pgc.cursor() as cur:
        cur.execute("SELECT DISTINCT idempresa FROM caixa_empresa ORDER BY 1")
        emp = [r[0] for r in cur.fetchall()]
    if not emp:
        raise RuntimeError("Nenhuma empresa em dre.caixa_empresa; execute a sincronizacao de configuracao.")
    return emp


def carregar_janela(db2c, pgc, d1, d2, empresas, carga_id):
    t0 = time.time()
    total = 0
    fora = 0
    with pgc.cursor() as cur:
        cur.execute("DELETE FROM fato_caixa WHERE dtpagamento BETWEEN %s AND %s", (d1, d2))
        for lote in db2.analitico(db2c, d1, d2, empresas):
            dados = []
            for row in lote:
                if not (d1 <= row[IDX_DATA] <= d2):
                    fora += 1          # guarda contra duplicar linhas ao reprocessar janelas vizinhas
                    continue
                dados.append(to_fato(row, carga_id))
            if dados:
                execute_values(cur, INSERT_FATO, dados, page_size=2000)
                total += len(dados)
        # saldo diario das contas base
        cur.execute("DELETE FROM saldo_base WHERE dtmovimento BETWEEN %s AND %s", (d1, d2))
        saldo = db2.fetch_all(db2c, SALDO_BASE_SQL.format(
            dtini=d1.isoformat(), dtfim=d2.isoformat(), empresas=",".join(str(e) for e in empresas)))
        if saldo:
            execute_values(cur, "INSERT INTO saldo_base (idempresa, dtmovimento, valcredito, valdebito) VALUES %s",
                           [(s[0], s[1], _dec(s[2]), _dec(s[3])) for s in saldo])
    pgc.commit()
    seg = time.time() - t0
    if fora:
        log.warning("janela %s..%s: %d linhas ignoradas por estarem fora do periodo", d1, d2, fora)
    return total, seg


def disponivel(database):
    """True se nao ha carga rodando no banco informado (testa o lock sem manter)."""
    conn = pg.connect(database)
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT pg_try_advisory_lock(%s)", (LOCK_KEY,))
            livre = cur.fetchone()[0]
            if livre:
                cur.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))
        conn.commit()
        return livre
    finally:
        conn.close()


def _cancelada(pgc, exec_id):
    with pgc.cursor() as cur:
        cur.execute("SELECT cancelar FROM etl_execucao WHERE id = %s", (exec_id,))
        row = cur.fetchone()
    pgc.commit()
    return bool(row and row[0])


def run(con, inicio, fim, tipo="manual", com_config=True, empresas=None):
    """Executa uma carga para a conexao `con` (com db2_* e pg_database).
    Levanta EtlOcupado se ja houver outra carga em andamento no mesmo banco de destino."""
    database = con["pg_database"]
    pg.ensure_schema(database)
    pgc = pg.connect(database)
    exec_id = None
    db2c = None
    try:
        with pgc.cursor() as cur:
            cur.execute("SELECT pg_try_advisory_lock(%s)", (LOCK_KEY,))
            if not cur.fetchone()[0]:
                raise EtlOcupado("Ja existe uma carga em andamento nesta base.")
            # com o lock em maos, qualquer 'executando' e resto de uma carga interrompida (queda/restart)
            cur.execute("""UPDATE etl_execucao SET status='interrompida', fim_em=now(),
                           mensagem='Interrompida: a aplicacao foi reiniciada durante a carga.'
                           WHERE status='executando'""")
            total_janelas = sum(1 for _ in chunks(inicio, fim, settings.etl_chunk_dias))
            cur.execute("""INSERT INTO etl_execucao (tipo, inicio, fim, janelas_total, com_config)
                           VALUES (%s,%s,%s,%s,%s) RETURNING id""",
                        (tipo, inicio, fim, total_janelas, com_config))
            exec_id = cur.fetchone()[0]
        pgc.commit()

        db2c = db2.connect(con)
        if com_config:
            sync_config(db2c, pgc)
        emps = _empresas(pgc, empresas)
        log.info("[%s] ETL #%s %s a %s, empresas %s", database, exec_id, inicio, fim, emps)

        if settings.etl_rodar_sp_fila:
            db2.exec_sp_fila(db2c, inicio, fim)

        linhas = janelas = 0
        cancelada = False
        for d1, d2 in chunks(inicio, fim, settings.etl_chunk_dias):
            if _cancelada(pgc, exec_id):
                cancelada = True
                break
            with pgc.cursor() as cur:
                cur.execute("UPDATE etl_execucao SET dt_atual=%s WHERE id=%s", (d1, exec_id))
            pgc.commit()
            n, seg = carregar_janela(db2c, pgc, d1, d2, emps, exec_id)
            linhas += n
            janelas += 1
            with pgc.cursor() as cur:
                cur.execute("INSERT INTO etl_janela (exec_id, dtini, dtfim, linhas, segundos) VALUES (%s,%s,%s,%s,%s)",
                            (exec_id, d1, d2, n, round(seg, 2)))
                cur.execute("UPDATE etl_execucao SET linhas=%s, janelas=%s WHERE id=%s", (linhas, janelas, exec_id))
            pgc.commit()
            log.info("[%s] janela %s..%s: %d linhas em %.1fs", database, d1, d2, n, seg)

        with pgc.cursor() as cur:
            if cancelada:
                cur.execute("""UPDATE etl_execucao SET status='cancelada', fim_em=now(),
                               mensagem='Cancelada pelo usuario apos %s de %s janelas.' WHERE id=%s""",
                            (janelas, total_janelas, exec_id))
            else:
                cur.execute("UPDATE etl_execucao SET status='ok', fim_em=now(), dt_atual=NULL WHERE id=%s", (exec_id,))
        pgc.commit()
        return exec_id
    except EtlOcupado:
        raise
    except Exception as exc:
        pgc.rollback()
        log.exception("[%s] ETL falhou", database)
        if exec_id is not None:
            with pgc.cursor() as cur:
                cur.execute("UPDATE etl_execucao SET status='erro', mensagem=%s, fim_em=now() WHERE id=%s",
                            (str(exc)[:2000], exec_id))
            pgc.commit()
        raise
    finally:
        if db2c is not None:
            try:
                import ibm_db
                ibm_db.close(db2c)
            except Exception:
                pass
        try:
            with pgc.cursor() as cur:
                cur.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))
            pgc.commit()
        except Exception:
            pass
        pgc.close()


def main(argv=None):
    ap = argparse.ArgumentParser(description="Carga DB2 -> PostgreSQL da DRE em regime de caixa")
    ap.add_argument("--conexao", help="nome da conexao cadastrada (padrao: a ativa)")
    ap.add_argument("--inicio", help="AAAA-MM-DD (padrao: hoje - ETL_JANELA_DIAS)")
    ap.add_argument("--fim", help="AAAA-MM-DD (padrao: hoje)")
    ap.add_argument("--backfill", action="store_true", help="carrega de ETL_DATA_INICIAL ate hoje")
    ap.add_argument("--sem-config", action="store_true", help="nao recarrega as tabelas de configuracao")
    a = ap.parse_args(argv)
    hoje = dt.date.today()
    if a.backfill:
        ini, fim = dt.date.fromisoformat(settings.etl_data_inicial), hoje
    else:
        ini = dt.date.fromisoformat(a.inicio) if a.inicio else hoje - dt.timedelta(days=settings.etl_janela_dias)
        fim = dt.date.fromisoformat(a.fim) if a.fim else hoje
    conexoes.iniciar()
    if a.conexao:
        achada = [c for c in conexoes.listar() if c["nome"].lower() == a.conexao.lower()]
        if not achada:
            sys.exit("Conexao nao encontrada: %s" % a.conexao)
        cid = achada[0]["id"]
    else:
        cid = conexoes.ativa()["id"]
    run(conexoes.obter(cid, com_senha=True), ini, fim, "manual", com_config=not a.sem_config)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    sys.exit(main())
