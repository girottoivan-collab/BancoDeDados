"""Consultas de configuracao no DB2 e a tabela destino correspondente no PostgreSQL."""

# (tabela destino, colunas destino, SQL de origem no DB2)
CONFIG_TABLES = [
    ("empresa", ["idempresa", "nomefantasia"],
     "SELECT IDEMPRESA, TRIM(NOMEFANTASIA) FROM DBA.EMPRESA"),
    ("plano_contas",
     ["idctacontabil", "classificacao", "descricao", "tipo", "tiponatureza", "codigonatureza", "nivel", "flagctabancaria"],
     "SELECT IDCTACONTABIL, TRIM(CLASSIFICACAO), TRIM(DESCRCTACONTABIL), TIPOCTACONTABIL, TIPONATUREZA, "
     "CODIGONATUREZA, NIVEL, FLAGCTABANCARIA FROM DBA.CONTABIL_PLANO_CONTAS"),
    ("grupo", ["iddregrupo", "descricao", "tipoagrupador", "observacao"],
     "SELECT IDDREGRUPO, TRIM(DESCRICAO), TIPOAGRUPADOR, TRIM(OBSERVACAO) FROM DBA.DRE_GRUPO"),
    ("caixa", ["iddrecaixa", "descricao", "dtfimvigencia"],
     "SELECT IDDRECAIXA, TRIM(DESCRICAO), DTFIMVIGENCIA FROM DBA.DRE_CAIXA"),
    ("caixa_empresa", ["iddrecaixa", "idempresa"],
     "SELECT IDDRECAIXA, IDEMPRESA FROM DBA.DRE_CAIXA_EMPRESA"),
    ("estrutura", ["idestrutura", "iddrecaixa", "iddregrupo", "numsequenciagrupo", "tiponatureza"],
     "SELECT IDESTRUTURA, IDDRECAIXA, IDDREGRUPO, NUMSEQUENCIAGRUPO, TIPONATUREZA FROM DBA.DRE_ESTRUTURA"),
    ("estrutura_composicao",
     ["idestruturacomposicao", "tipocomposicao", "idestrutura", "idctacontabil", "iddregrupo", "tipovalorgrupo"],
     "SELECT IDESTRUTURACOMPOSICAO, TIPOCOMPOSICAO, IDESTRUTURA, IDCTACONTABIL, IDDREGRUPO, TIPOVALORGRUPO "
     "FROM DBA.DRE_ESTRUTURA_COMPOSICAO"),
    ("caixa_contas_base", ["iddrecaixa", "idctacontabil"],
     "SELECT IDDRECAIXA, IDCTACONTABIL FROM DBA.DRE_CAIXA_CONTAS_BASE"),
    ("caixa_relaciona_conta", ["idcodigo", "descricao", "idctacontabil", "tipomovimento"],
     "SELECT IDCODIGO, TRIM(DESCRICAO), IDCTACONTABIL, TIPOMOVIMENTO FROM DBA.DRE_CAIXA_RELACIONA_CONTA"),
]

# Saldo diario das contas base por empresa (mesma fonte da consulta sintetica: CONTABIL_SALDO)
SALDO_BASE_SQL = (
    "SELECT CS.IDEMPRESA, CS.DTMOVIMENTO, SUM(CS.VALCREDITO), SUM(CS.VALDEBITO) "
    "FROM DBA.CONTABIL_SALDO CS "
    "WHERE CS.DTMOVIMENTO BETWEEN '{dtini}' AND '{dtfim}' AND CS.IDEMPRESA IN ({empresas}) "
    "AND EXISTS (SELECT 0 FROM DBA.DRE_CAIXA_CONTAS_BASE B WHERE B.IDCTACONTABIL = CS.IDCTACONTABIL) "
    "GROUP BY CS.IDEMPRESA, CS.DTMOVIMENTO"
)
