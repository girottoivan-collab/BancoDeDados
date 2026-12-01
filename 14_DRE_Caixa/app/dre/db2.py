"""Acesso ao DB2 (origem). Somente leitura, exceto a SP opcional da fila de contrapartida."""
import datetime as dt
import os
import re
from decimal import Decimal

import ibm_db

SQL_DIR = os.path.join(os.path.dirname(os.path.dirname(__file__)), "sql")
_PARAM = re.compile(r":RA_[A-Z_]+")


def connect(con, timeout=30):
    """Abre conexao com o DB2 descrito em `con` (db2_host, db2_port, db2_database, db2_user, db2_password)."""
    conn_str = (
        "DATABASE={d};HOSTNAME={h};PORT={p};PROTOCOL=TCPIP;UID={u};PWD={w};"
        "CONNECTTIMEOUT={t};"
    ).format(d=con["db2_database"], h=con["db2_host"], p=con["db2_port"],
             u=con["db2_user"], w=con["db2_password"], t=timeout)
    try:
        return ibm_db.connect(conn_str, "", "")
    except Exception as exc:
        # a mensagem do driver nao deve vazar a senha
        raise RuntimeError(str(exc).replace(str(con["db2_password"]), "***")) from None


def _lit(value):
    """Converte um valor tipado em literal SQL. So aceita int, date e listas de int (sem injecao)."""
    if isinstance(value, bool):
        raise TypeError("booleano nao suportado")
    if isinstance(value, int):
        return str(value)
    if isinstance(value, dt.date):
        return "'%s'" % value.strftime("%Y-%m-%d")
    if isinstance(value, (list, tuple)):
        if not value:
            raise ValueError("lista vazia")
        return ",".join(_lit(v) for v in value)
    raise TypeError("tipo de parametro nao suportado: %r" % type(value))


def render(sql_text, params):
    """Substitui :RA_* por literais. Falha se faltar parametro."""
    def repl(match):
        key = match.group(0)[1:]
        if key not in params:
            raise KeyError("parametro ausente: %s" % key)
        return _lit(params[key])
    return _PARAM.sub(repl, sql_text)


def load_sql(name):
    with open(os.path.join(SQL_DIR, name), "r", encoding="utf-8") as fh:
        return fh.read()


def _clean(value):
    if isinstance(value, Decimal):
        return value
    if isinstance(value, str):
        return value.replace("\x00", "")
    return value


def iter_rows(conn, sql, batch=5000):
    """Itera o resultado em lotes (lista de tuplas) sem carregar tudo em memoria."""
    stmt = ibm_db.exec_immediate(conn, sql)
    buf = []
    row = ibm_db.fetch_tuple(stmt)
    while row:
        buf.append(tuple(_clean(v) for v in row))
        if len(buf) >= batch:
            yield buf
            buf = []
        row = ibm_db.fetch_tuple(stmt)
    if buf:
        yield buf
    ibm_db.free_result(stmt)


def fetch_all(conn, sql):
    out = []
    for lote in iter_rows(conn, sql):
        out.extend(lote)
    return out


def exec_sp_fila(conn, dtini, dtfim):
    """ATENCAO: ESCREVE no DB2. Preenche a contrapartida dos titulos a receber. Opcional (ETL_RODAR_SP_FILA)."""
    ibm_db.exec_immediate(conn, "CALL DBA.SP_PROCESSAFILADRE('%s', '%s')" % (
        dtini.strftime("%Y-%m-%d"), dtfim.strftime("%Y-%m-%d")))


def analitico(conn, dtini, dtfim, empresas, idplanilhas=0, idctacontabil=0):
    sql = render(load_sql("analitico.sql"), {
        "RA_DTINI": dtini, "RA_DTFIM": dtfim, "RA_IDEMPRESA": list(empresas),
        "RA_IDPLANILHAS": idplanilhas, "RA_IDCTACONTABIL": idctacontabil,
    })
    return iter_rows(conn, sql)
