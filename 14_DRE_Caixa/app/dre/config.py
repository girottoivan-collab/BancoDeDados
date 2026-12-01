"""Configuracao da aplicacao via variaveis de ambiente (nunca gravar credenciais no codigo)."""
import os


def _env(name, default=None, required=False):
    value = os.environ.get(name, default)
    if required and (value is None or value == ""):
        raise RuntimeError("Variavel de ambiente obrigatoria nao definida: %s" % name)
    return value


class Settings:
    # Chave (Fernet) usada para cifrar as senhas das conexoes DB2 gravadas no banco de controle.
    # Gerar: python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"
    secret_key = _env("APP_SECRET_KEY", "")
    # Banco de controle: guarda o cadastro de conexoes e qual esta ativa
    pg_control_database = _env("PG_CONTROL_DATABASE", "dre_admin")

    # DB2 (origem, somente leitura). As variaveis DB2_* servem so para criar a PRIMEIRA conexao
    # (semente) quando o cadastro esta vazio; depois, as conexoes sao geridas na tela de administracao.
    db2_host = _env("DB2_HOST", "10.250.4.67")
    db2_port = _env("DB2_PORT", "50500")
    db2_database = _env("DB2_DATABASE", "QUEIROZ")
    db2_user = _env("DB2_USER", "")
    db2_password = _env("DB2_PASSWORD", "")

    # PostgreSQL (destino)
    pg_host = _env("PG_HOST", "db")
    pg_port = int(_env("PG_PORT", "5432"))
    pg_database = _env("PG_DATABASE", "dre_caixa")
    pg_user = _env("PG_USER", "dre")
    pg_password = _env("PG_PASSWORD", "")

    # ETL
    etl_ativo = _env("ETL_AGENDADO", "true").lower() == "true"
    etl_cron = _env("ETL_CRON", "0 2 * * *")             # diario as 02:00
    etl_janela_dias = int(_env("ETL_JANELA_DIAS", "7"))   # reprocessa os ultimos N dias
    etl_chunk_dias = int(_env("ETL_CHUNK_DIAS", "1"))     # tamanho da janela de extracao
    etl_data_inicial = _env("ETL_DATA_INICIAL", "2024-05-01")
    # A SP_PROCESSAFILADRE ESCREVE no DB2 (define contrapartida dos titulos a receber).
    # Mantida desligada por padrao para o extrator ser estritamente somente leitura.
    etl_rodar_sp_fila = _env("ETL_RODAR_SP_FILA", "false").lower() == "true"
    etl_admin_token = _env("ETL_ADMIN_TOKEN", "")
    timezone = _env("TZ", "America/Cuiaba")


settings = Settings()
