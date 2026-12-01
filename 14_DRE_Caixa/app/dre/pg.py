"""Acesso ao PostgreSQL. Uma mesma instancia hospeda varios bancos (um por conexao cadastrada)
mais o banco de controle. Cada banco tem o seu proprio pool de conexoes."""
import contextlib
import os
import threading

import psycopg2
import psycopg2.extras
import psycopg2.pool

from .config import settings

_pools = {}
_pools_lock = threading.Lock()


def dsn(database):
    return dict(host=settings.pg_host, port=settings.pg_port, dbname=database,
                user=settings.pg_user, password=settings.pg_password,
                options="-c search_path=dre,public", connect_timeout=15)


def connect(database):
    """Conexao dedicada (usada pelo ETL e pela administracao, que controlam commit/rollback)."""
    return psycopg2.connect(**dsn(database))


def _ddl():
    path = os.path.join(os.path.dirname(os.path.dirname(__file__)), "sql", "schema.sql")
    with open(path, "r", encoding="utf-8") as fh:
        return fh.read()


def ensure_schema(database):
    """Aplica o schema da DRE no banco informado (idempotente; tambem migra versoes antigas)."""
    conn = connect(database)
    try:
        with conn.cursor() as cur:
            cur.execute(_ddl())
        conn.commit()
    finally:
        conn.close()


def _pool(database):
    with _pools_lock:
        if database not in _pools:
            _pools[database] = psycopg2.pool.ThreadedConnectionPool(1, 6, **dsn(database))
        return _pools[database]


def close_pool(database):
    with _pools_lock:
        pool = _pools.pop(database, None)
    if pool:
        pool.closeall()


@contextlib.contextmanager
def cursor(database=None):
    """Cursor de leitura para a API. Sem `database`, usa o banco da conexao ativa."""
    if database is None:
        from . import conexoes          # import tardio: conexoes depende deste modulo
        database = conexoes.ativa()["pg_database"]
    pool = _pool(database)
    conn = pool.getconn()
    try:
        with conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor) as cur:
            yield cur
        conn.rollback()
    except Exception:
        conn.rollback()
        raise
    finally:
        pool.putconn(conn)
