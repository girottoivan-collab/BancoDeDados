-- Schema do banco DRE Caixa (PostgreSQL). Executado automaticamente na primeira subida do container.
CREATE SCHEMA IF NOT EXISTS dre;
SET search_path = dre, public;

-- ---------------------------------------------------------------------------
-- Configuracao (copia integral do DB2, recarregada a cada ETL)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS empresa (
    idempresa     integer PRIMARY KEY,
    nomefantasia  text
);

CREATE TABLE IF NOT EXISTS plano_contas (
    idctacontabil   integer PRIMARY KEY,
    classificacao   text,
    descricao       text,
    tipo            char(1),        -- A analitica / S sintetica
    tiponatureza    char(1),        -- C credora / D devedora
    codigonatureza  text,
    nivel           integer,
    flagctabancaria char(1)
);

CREATE TABLE IF NOT EXISTS grupo (
    iddregrupo    integer PRIMARY KEY,
    descricao     text NOT NULL,
    tipoagrupador char(1) NOT NULL,   -- T totalizador / A agrupador
    observacao    text
);

CREATE TABLE IF NOT EXISTS caixa (
    iddrecaixa    integer PRIMARY KEY,
    descricao     text NOT NULL,
    dtfimvigencia date
);

CREATE TABLE IF NOT EXISTS caixa_empresa (
    iddrecaixa integer NOT NULL,
    idempresa  integer NOT NULL,
    PRIMARY KEY (iddrecaixa, idempresa)
);

CREATE TABLE IF NOT EXISTS estrutura (
    idestrutura       integer PRIMARY KEY,
    iddrecaixa        integer NOT NULL,
    iddregrupo        integer NOT NULL,
    numsequenciagrupo integer NOT NULL,
    tiponatureza      char(1)           -- C / D / T
);

CREATE TABLE IF NOT EXISTS estrutura_composicao (
    idestruturacomposicao integer PRIMARY KEY,
    tipocomposicao        char(1),      -- A grupo / C conta
    idestrutura           integer NOT NULL,
    idctacontabil         integer,
    iddregrupo            integer,
    tipovalorgrupo        char(1)       -- S soma / D desconta
);

CREATE TABLE IF NOT EXISTS caixa_contas_base (
    iddrecaixa    integer NOT NULL,
    idctacontabil integer NOT NULL,
    PRIMARY KEY (iddrecaixa, idctacontabil)
);

CREATE TABLE IF NOT EXISTS caixa_relaciona_conta (
    idcodigo      integer PRIMARY KEY,
    descricao     text,
    idctacontabil integer,
    tipomovimento char(1)
);

-- ---------------------------------------------------------------------------
-- Fato: um lancamento de caixa por linha (resultado da consulta analitica)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS fato_caixa (
    id               bigserial PRIMARY KEY,
    cont             smallint NOT NULL,          -- bloco da consulta (1 a 7)
    dtpagamento      date     NOT NULL,
    idempresa        integer  NOT NULL,
    idctacontabil    integer,                    -- conta de contrapartida (NULL = titulo sem contrapartida)
    tiponaturezalcto char(1),                    -- C / D
    valor            numeric(15,2) NOT NULL,
    iddregrupo       integer,                    -- NULL = nao classificado
    iddrecaixa       integer,
    origemmovimento  char(3),
    idplanilha       integer,
    idplanilha2      integer,
    tiponaturezacta  char(1),
    complemento      text,
    flagagrupado     char(1),
    idusuario        integer,
    nomeusuario      text,
    idcaixa          integer,
    idrecebimento    integer,
    idabertura       integer,
    idtitulo         text,
    digitotitulo     text,
    idctacontabil1   integer,                    -- conta de origem do titulo
    descrctacontabil text,
    dtalteracao      timestamp,
    carga_id         bigint,
    carregado_em     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_fato_dt_emp  ON fato_caixa (dtpagamento, idempresa);
CREATE INDEX IF NOT EXISTS ix_fato_grupo   ON fato_caixa (iddregrupo, dtpagamento);
CREATE INDEX IF NOT EXISTS ix_fato_conta   ON fato_caixa (idctacontabil, dtpagamento);
CREATE INDEX IF NOT EXISTS ix_fato_plan    ON fato_caixa (idplanilha);

-- Saldo diario das contas base (para conciliar com a consulta sintetica)
CREATE TABLE IF NOT EXISTS saldo_base (
    idempresa   integer NOT NULL,
    dtmovimento date    NOT NULL,
    valcredito  numeric(15,2) NOT NULL,
    valdebito   numeric(15,2) NOT NULL,
    PRIMARY KEY (idempresa, dtmovimento)
);

-- ---------------------------------------------------------------------------
-- Controle do ETL
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS etl_execucao (
    id          bigserial PRIMARY KEY,
    tipo        text NOT NULL,                   -- agendado / manual
    inicio      date NOT NULL,
    fim         date NOT NULL,
    status      text NOT NULL DEFAULT 'executando', -- executando / ok / erro
    linhas      bigint NOT NULL DEFAULT 0,
    janelas     integer NOT NULL DEFAULT 0,
    mensagem    text,
    iniciado_em timestamptz NOT NULL DEFAULT now(),
    fim_em      timestamptz
);

-- progresso e cancelamento (idempotente: tambem migra bancos criados antes desta versao)
ALTER TABLE etl_execucao ADD COLUMN IF NOT EXISTS janelas_total integer NOT NULL DEFAULT 0;
ALTER TABLE etl_execucao ADD COLUMN IF NOT EXISTS dt_atual date;
ALTER TABLE etl_execucao ADD COLUMN IF NOT EXISTS cancelar boolean NOT NULL DEFAULT false;
ALTER TABLE etl_execucao ADD COLUMN IF NOT EXISTS com_config boolean NOT NULL DEFAULT true;

CREATE TABLE IF NOT EXISTS etl_janela (
    id        bigserial PRIMARY KEY,
    exec_id   bigint NOT NULL REFERENCES etl_execucao(id) ON DELETE CASCADE,
    dtini     date NOT NULL,
    dtfim     date NOT NULL,
    linhas    integer NOT NULL,
    segundos  numeric(10,2) NOT NULL
);

-- ---------------------------------------------------------------------------
-- Conciliacao diaria: saldo da DRE (credito - debito) x saldo contabil das contas base
-- (mesma regra da consulta sintetica: SALDODRE = SUM(C) - SUM(D); SALDOCONTABASE = debito - credito)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_conciliacao AS
WITH f AS (
    SELECT dtpagamento AS dia,
           sum(CASE WHEN tiponaturezalcto = 'C' THEN valor ELSE 0 END) AS credito,
           sum(CASE WHEN tiponaturezalcto = 'D' THEN valor ELSE 0 END) AS debito
    FROM fato_caixa GROUP BY dtpagamento
), s AS (
    SELECT dtmovimento AS dia, sum(valcredito) AS credito_ctb, sum(valdebito) AS debito_ctb
    FROM saldo_base GROUP BY dtmovimento
)
SELECT COALESCE(f.dia, s.dia)                                   AS dia,
       COALESCE(f.credito, 0)                                    AS credito,
       COALESCE(f.debito, 0)                                     AS debito,
       COALESCE(s.credito_ctb, 0)                                AS credito_ctb,
       COALESCE(s.debito_ctb, 0)                                 AS debito_ctb,
       COALESCE(f.credito, 0) - COALESCE(f.debito, 0)            AS saldo_dre,
       COALESCE(s.debito_ctb, 0) - COALESCE(s.credito_ctb, 0)    AS saldo_conta_base,
       (COALESCE(f.credito, 0) - COALESCE(f.debito, 0))
         - (COALESCE(s.debito_ctb, 0) - COALESCE(s.credito_ctb, 0)) AS diferenca
FROM f FULL JOIN s ON s.dia = f.dia;
