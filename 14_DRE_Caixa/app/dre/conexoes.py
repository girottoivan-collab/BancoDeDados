"""Cadastro de conexoes: cada conexao liga uma base DB2 (origem) a um banco PostgreSQL proprio
(destino) na mesma instancia. Uma delas e a "ativa": e a que a aplicacao le e apresenta.

O cadastro mora no banco de controle (PG_CONTROL_DATABASE). As senhas do DB2 sao cifradas (Fernet)
com APP_SECRET_KEY e nunca retornam pela API.
"""
import logging
import re
import threading

import psycopg2
import psycopg2.extras
from cryptography.fernet import Fernet, InvalidToken
from psycopg2 import sql

from . import db2, pg
from .config import settings

log = logging.getLogger("dre.conexoes")

CONTROL_DDL = """
CREATE TABLE IF NOT EXISTS conexao (
    id               serial PRIMARY KEY,
    nome             text    NOT NULL UNIQUE,
    db2_host         text    NOT NULL,
    db2_port         integer NOT NULL,
    db2_database     text    NOT NULL,
    db2_user         text    NOT NULL,
    db2_password_enc text    NOT NULL,
    pg_database      text    NOT NULL UNIQUE,
    agendar          boolean NOT NULL DEFAULT true,
    criado_em        timestamptz NOT NULL DEFAULT now(),
    atualizado_em    timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS parametro (
    chave text PRIMARY KEY,
    valor text
);
"""

COLUNAS_PUBLICAS = ("id, nome, db2_host, db2_port, db2_database, db2_user, pg_database, agendar, "
                    "criado_em, atualizado_em")
BANCOS_RESERVADOS = {"postgres", "template0", "template1"}
RE_NOME_PG = re.compile(r"^[a-z][a-z0-9_]{2,40}$")
RE_HOST = re.compile(r"^[A-Za-z0-9._-]{1,253}$")
RE_DB2 = re.compile(r"^[A-Za-z0-9_]{1,128}$")


class ConexaoInvalida(ValueError):
    pass


class SemConexao(RuntimeError):
    pass


_lock = threading.Lock()
_cache = {"ativa": None}


# ---------------------------------------------------------------------------
# cifra
# ---------------------------------------------------------------------------
def _fernet():
    if not settings.secret_key:
        raise RuntimeError("APP_SECRET_KEY nao definida. Gere uma chave Fernet e coloque no .env.")
    return Fernet(settings.secret_key.encode())


def cifrar(texto):
    return _fernet().encrypt(texto.encode()).decode()


def decifrar(token):
    try:
        return _fernet().decrypt(token.encode()).decode()
    except InvalidToken:
        raise RuntimeError("Nao foi possivel decifrar a senha da conexao: APP_SECRET_KEY diferente da usada no cadastro.")


# ---------------------------------------------------------------------------
# banco de controle
# ---------------------------------------------------------------------------
def _controle():
    return pg.connect(settings.pg_control_database)


def _criar_banco(nome):
    """Cria o banco no PostgreSQL se nao existir (conecta no banco de manutencao `postgres`)."""
    conn = pg.connect("postgres")
    conn.autocommit = True
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT 1 FROM pg_database WHERE datname = %s", (nome,))
            if cur.fetchone():
                return False
            cur.execute(sql.SQL("CREATE DATABASE {} ENCODING 'UTF8'").format(sql.Identifier(nome)))
            log.info("Banco PostgreSQL criado: %s", nome)
            return True
    finally:
        conn.close()


def preparar_banco(nome):
    """Garante o banco e o schema da DRE."""
    _criar_banco(nome)
    pg.ensure_schema(nome)


def iniciar():
    """Chamado na subida da aplicacao: cria o controle, semeia a 1a conexao e prepara os bancos."""
    _criar_banco(settings.pg_control_database)
    conn = _controle()
    try:
        with conn.cursor() as cur:
            cur.execute(CONTROL_DDL)
            cur.execute("SELECT count(*) FROM conexao")
            vazio = cur.fetchone()[0] == 0
            if vazio and settings.db2_user and settings.db2_password:
                cur.execute(
                    """INSERT INTO conexao (nome, db2_host, db2_port, db2_database, db2_user, db2_password_enc, pg_database)
                       VALUES (%s,%s,%s,%s,%s,%s,%s) RETURNING id""",
                    (settings.db2_database, settings.db2_host, int(settings.db2_port), settings.db2_database,
                     settings.db2_user, cifrar(settings.db2_password), settings.pg_database))
                novo = cur.fetchone()[0]
                cur.execute("INSERT INTO parametro (chave, valor) VALUES ('conexao_ativa', %s) "
                            "ON CONFLICT (chave) DO NOTHING", (str(novo),))
                log.info("Conexao inicial criada a partir do ambiente: %s", settings.db2_database)
        conn.commit()
    finally:
        conn.close()
    for c in listar():
        preparar_banco(c["pg_database"])
    with _lock:
        _cache["ativa"] = None


# ---------------------------------------------------------------------------
# leitura
# ---------------------------------------------------------------------------
def _consulta(query, args=()):
    conn = _controle()
    try:
        with conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor) as cur:
            cur.execute(query, args)
            return cur.fetchall()
    finally:
        conn.close()


def listar():
    ativa_id = _ativa_id()
    rows = _consulta("SELECT %s FROM conexao ORDER BY nome" % COLUNAS_PUBLICAS)
    for r in rows:
        r["ativa"] = r["id"] == ativa_id
    return rows


def obter(conexao_id, com_senha=False):
    rows = _consulta("SELECT %s, db2_password_enc FROM conexao WHERE id = %%s" % COLUNAS_PUBLICAS, (conexao_id,))
    if not rows:
        return None
    r = rows[0]
    enc = r.pop("db2_password_enc")
    if com_senha:
        r["db2_password"] = decifrar(enc)
    return r


def _ativa_id():
    rows = _consulta("SELECT valor FROM parametro WHERE chave = 'conexao_ativa'")
    if rows and rows[0]["valor"]:
        return int(rows[0]["valor"])
    return None


def ativa():
    """Conexao ativa (sem senha). Em cache; invalidado ao trocar a ativa ou editar/excluir conexoes."""
    with _lock:
        if _cache["ativa"] is not None:
            return _cache["ativa"]
    ativa_id = _ativa_id()
    conn = obter(ativa_id) if ativa_id else None
    if conn is None:                       # sem ativa definida: usa a primeira cadastrada
        todas = listar()
        if not todas:
            raise SemConexao("Nenhuma conexao configurada. Cadastre uma em Administracao > Conexoes.")
        conn = obter(todas[0]["id"])
        definir_ativa(conn["id"])
    with _lock:
        _cache["ativa"] = conn
    return conn


def agendadas():
    """Conexoes marcadas para a carga automatica, ja com a senha decifrada."""
    out = []
    for r in _consulta("SELECT id FROM conexao WHERE agendar ORDER BY id"):
        out.append(obter(r["id"], com_senha=True))
    return out


# ---------------------------------------------------------------------------
# escrita
# ---------------------------------------------------------------------------
def _validar(d, criando):
    erros = []
    nome = (d.get("nome") or "").strip()
    if not 2 <= len(nome) <= 60:
        erros.append("nome deve ter de 2 a 60 caracteres")
    host = (d.get("db2_host") or "").strip()
    if not RE_HOST.match(host):
        erros.append("host do DB2 invalido")
    try:
        porta = int(d.get("db2_port"))
        if not 1 <= porta <= 65535:
            raise ValueError
    except (TypeError, ValueError):
        porta = None
        erros.append("porta do DB2 invalida")
    base = (d.get("db2_database") or "").strip()
    if not RE_DB2.match(base):
        erros.append("nome da base DB2 invalido (letras, numeros e _)")
    usuario = (d.get("db2_user") or "").strip()
    if not 1 <= len(usuario) <= 60:
        erros.append("usuario do DB2 obrigatorio")
    senha = d.get("db2_password") or ""
    if criando and not senha:
        erros.append("senha do DB2 obrigatoria")
    pgdb = (d.get("pg_database") or "").strip().lower()
    if criando:
        if not RE_NOME_PG.match(pgdb):
            erros.append("banco PostgreSQL deve ter 3 a 41 caracteres: minusculas, numeros e _, comecando por letra")
        elif pgdb in BANCOS_RESERVADOS or pgdb == settings.pg_control_database:
            erros.append("nome de banco PostgreSQL reservado")
    if erros:
        raise ConexaoInvalida("; ".join(erros))
    return dict(nome=nome, db2_host=host, db2_port=porta, db2_database=base, db2_user=usuario,
                db2_password=senha, pg_database=pgdb, agendar=bool(d.get("agendar", True)))


def criar(dados):
    v = _validar(dados, criando=True)
    conn = _controle()
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT 1 FROM conexao WHERE lower(nome) = lower(%s) OR pg_database = %s",
                        (v["nome"], v["pg_database"]))
            if cur.fetchone():
                raise ConexaoInvalida("ja existe conexao com esse nome ou com esse banco PostgreSQL")
    finally:
        conn.close()
    preparar_banco(v["pg_database"])
    conn = _controle()
    try:
        with conn.cursor() as cur:
            cur.execute(
                """INSERT INTO conexao (nome, db2_host, db2_port, db2_database, db2_user, db2_password_enc,
                                        pg_database, agendar)
                   VALUES (%s,%s,%s,%s,%s,%s,%s,%s) RETURNING id""",
                (v["nome"], v["db2_host"], v["db2_port"], v["db2_database"], v["db2_user"],
                 cifrar(v["db2_password"]), v["pg_database"], v["agendar"]))
            novo = cur.fetchone()[0]
            cur.execute("INSERT INTO parametro (chave, valor) VALUES ('conexao_ativa', %s) "
                        "ON CONFLICT (chave) DO NOTHING", (str(novo),))
        conn.commit()
    finally:
        conn.close()
    return obter(novo)


def atualizar(conexao_id, dados):
    atual = obter(conexao_id)
    if not atual:
        raise ConexaoInvalida("conexao nao encontrada")
    v = _validar(dict(dados, pg_database=atual["pg_database"]), criando=False)
    conn = _controle()
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT 1 FROM conexao WHERE lower(nome) = lower(%s) AND id <> %s", (v["nome"], conexao_id))
            if cur.fetchone():
                raise ConexaoInvalida("ja existe outra conexao com esse nome")
            campos = "nome=%s, db2_host=%s, db2_port=%s, db2_database=%s, db2_user=%s, agendar=%s, atualizado_em=now()"
            args = [v["nome"], v["db2_host"], v["db2_port"], v["db2_database"], v["db2_user"], v["agendar"]]
            if v["db2_password"]:                      # vazio = manter a senha atual
                campos += ", db2_password_enc=%s"
                args.append(cifrar(v["db2_password"]))
            cur.execute("UPDATE conexao SET %s WHERE id=%%s" % campos, args + [conexao_id])
        conn.commit()
    finally:
        conn.close()
    with _lock:
        _cache["ativa"] = None
    return obter(conexao_id)


def definir_ativa(conexao_id):
    if not obter(conexao_id):
        raise ConexaoInvalida("conexao nao encontrada")
    conn = _controle()
    try:
        with conn.cursor() as cur:
            cur.execute("INSERT INTO parametro (chave, valor) VALUES ('conexao_ativa', %s) "
                        "ON CONFLICT (chave) DO UPDATE SET valor = EXCLUDED.valor", (str(conexao_id),))
        conn.commit()
    finally:
        conn.close()
    with _lock:
        _cache["ativa"] = None


def excluir(conexao_id):
    """Remove o cadastro. O banco PostgreSQL NAO e apagado (os dados permanecem)."""
    c = obter(conexao_id)
    if not c:
        raise ConexaoInvalida("conexao nao encontrada")
    if _ativa_id() == conexao_id:
        raise ConexaoInvalida("nao e possivel excluir a conexao ativa; ative outra antes")
    conn = _controle()
    try:
        with conn.cursor() as cur:
            cur.execute("DELETE FROM conexao WHERE id = %s", (conexao_id,))
        conn.commit()
    finally:
        conn.close()
    pg.close_pool(c["pg_database"])
    return c


# ---------------------------------------------------------------------------
# teste de conectividade
# ---------------------------------------------------------------------------
def testar(dados, conexao_id=None):
    """Testa DB2 e PostgreSQL. Se `conexao_id` vier e a senha estiver vazia, usa a senha cadastrada."""
    d = dict(dados)
    d["nome"] = "teste"           # o nome da conexao e irrelevante para testar a conectividade
    if conexao_id and not d.get("db2_password"):
        salva = obter(conexao_id, com_senha=True)
        if not salva:
            raise ConexaoInvalida("conexao nao encontrada")
        d["db2_password"] = salva["db2_password"]
        d.setdefault("pg_database", salva["pg_database"])
        d["pg_database"] = d.get("pg_database") or salva["pg_database"]
    resultado = {"db2": {"ok": False, "mensagem": ""}, "pg": {"ok": False, "mensagem": ""}}

    try:
        v = _validar(d, criando=False)
        if not v["db2_password"]:
            raise ConexaoInvalida("informe a senha do DB2")
        c = db2.connect(dict(db2_host=v["db2_host"], db2_port=v["db2_port"], db2_database=v["db2_database"],
                             db2_user=v["db2_user"], db2_password=v["db2_password"]), timeout=10)
        try:
            db2.fetch_all(c, "SELECT 1 FROM SYSIBM.SYSDUMMY1")
            try:
                n = db2.fetch_all(c, "SELECT COUNT(*) FROM DBA.DRE_ESTRUTURA")[0][0]
                msg = "Conectado. Configuracao da DRE encontrada (%s linhas em DBA.DRE_ESTRUTURA)." % n
                resultado["db2"]["ok"] = True
            except Exception:
                msg = "Conectado, mas a tabela DBA.DRE_ESTRUTURA nao foi encontrada: base sem o modulo DRE?"
                resultado["db2"]["ok"] = False
            resultado["db2"]["mensagem"] = msg
        finally:
            import ibm_db
            ibm_db.close(c)
    except Exception as exc:
        resultado["db2"]["mensagem"] = str(exc)[:400]

    pgdb = (d.get("pg_database") or "").strip().lower()
    try:
        if not RE_NOME_PG.match(pgdb) or pgdb in BANCOS_RESERVADOS or pgdb == settings.pg_control_database:
            raise ConexaoInvalida("nome de banco PostgreSQL invalido ou reservado")
        conn = pg.connect("postgres")
        try:
            with conn.cursor() as cur:
                cur.execute("SELECT 1 FROM pg_database WHERE datname = %s", (pgdb,))
                existe = cur.fetchone() is not None
        finally:
            conn.close()
        resultado["pg"]["ok"] = True
        resultado["pg"]["mensagem"] = ("Banco '%s' ja existe na instancia." % pgdb) if existe else \
            ("Banco '%s' sera criado ao salvar." % pgdb)
    except Exception as exc:
        resultado["pg"]["mensagem"] = str(exc)[:400]
    return resultado
