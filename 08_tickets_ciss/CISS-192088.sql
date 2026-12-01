Objetivo
Validar a modelagem DB2 para auditoria da exportação TagSell V2, mantendo o arquivo JSON fora do banco de dados.

Conforme orientação do Leandro Antonelli, o arquivo deverá ser gravado no Oracle Storage. O schema TAGSELL armazenará somente metadados e o vínculo com a requisição.

Tabelas
TAGSELL.REQUISICAO: metadados da chamada recebida do CISSPoder.

TAGSELL.REQUISICAO_LOTE: resultado e metadados de cada lote enviado à TagSell.

TAGSELL.REQUISICAO_ARQUIVO: referência do objeto armazenado no Oracle Storage, vinculada por IDREQUISICAO. Esta tabela não deve possuir coluna BLOB ou CLOB.

Fluxo de gravação
Registrar a requisição e os lotes no schema TAGSELL.

Gerar o JSON sanitizado.

Enviar o objeto ao Oracle Storage.

Após sucesso do upload, persistir os metadados em TAGSELL.REQUISICAO_ARQUIVO.

Se a gravação dos metadados falhar após o upload, executar exclusão compensatória do objeto no Storage.

Se o upload falhar, registrar a falha da requisição sem criar metadado de arquivo apontando para objeto inexistente.

Retenção e limpeza
Os registros serão mantidos por 30 dias, calculados a partir de DTREGISTRO da requisição.

O scheduler deverá localizar requisições vencidas e, para cada objeto:

Solicitar a exclusão no Oracle Storage.

Confirmar que o objeto foi removido.

Remover o metadado de TAGSELL.REQUISICAO_ARQUIVO.

Remover os lotes e a requisição no DB2.

Se a exclusão no Storage falhar, o metadado deve ser mantido com status ERRO_EXCLUSAO para nova tentativa. O DB2 não pode remover a referência antes da confirmação da exclusão do objeto externo.

Regras individuais / critérios de aceite
Regra 1 — Arquivo no Oracle Storage
Quando uma requisição precisar ter seu JSON preservado para auditoria.
Então o Middleware enviar o arquivo sanitizado ao Oracle Storage.
Deve acontecer que TAGSELL.REQUISICAO não contenha JSON, BLOB ou CLOB.

Regra 2 — Metadado de arquivo
Quando o upload no Oracle Storage for concluído.
Então gravar em TAGSELL.REQUISICAO_ARQUIVO os metadados e o IDREQUISICAO.
Deve acontecer que o DB2 possua referência suficiente para localizar e excluir o objeto posteriormente.

Regra 3 — Falha na gravação
Quando o upload funcionar, mas a persistência do metadado no DB2 falhar.
Então executar a exclusão compensatória do objeto no Oracle Storage.
Deve acontecer que não permaneça objeto órfão no Storage.

Regra 4 — Limpeza após 30 dias
Quando uma requisição completar mais de 30 dias.
Então o scheduler solicitar a exclusão do objeto no Oracle Storage antes da remoção no DB2.
Deve acontecer que arquivo, metadado, lote e requisição sejam removidos somente após a confirmação da exclusão externa.

Regra 5 — Falha na limpeza
Quando a exclusão do objeto no Oracle Storage falhar.
Então manter o metadado no DB2 e marcar o status de erro de exclusão.
Deve acontecer uma nova tentativa posterior, sem apagar a referência do banco antecipadamente.

Regra 6 — Migration Liquibase
Quando a modelagem for aprovada.
Então criar migration Liquibase exclusivamente para o schema TAGSELL.
Deve acontecer que TAGSELL.REQUISICAO_ARQUIVO contenha somente os metadados do Oracle Storage, sem coluna BLOB ou CLOB.

Scripts SQL para validação
Migration Liquibase — V1__cria_auditoria_tagsell.sql


--liquibase formatted sql
--changeset integracao-tagsell:V1__cria_auditoria_tagsell splitStatements:true endDelimiter:;
CREATE TABLE TAGSELL.REQUISICAO (
    IDREQUISICAO BIGINT NOT NULL GENERATED ALWAYS AS IDENTITY (START WITH 1 INCREMENT BY 1),
    IDEMPRESA INTEGER NOT NULL,
    IDUSUARIO INTEGER NOT NULL,
    TPPRECO VARCHAR(30) NOT NULL,
    QTPRODUTO INTEGER NOT NULL,
    STATUS VARCHAR(20) NOT NULL,
    DTREGISTRO TIMESTAMP NOT NULL DEFAULT CURRENT TIMESTAMP,
    CONSTRAINT PK_TAGSELL_REQUISICAO PRIMARY KEY (IDREQUISICAO),
    CONSTRAINT CK_TAGSELL_REQUISICAO_QTPRODUTO CHECK (QTPRODUTO > 0)
);
COMMENT ON TABLE TAGSELL.REQUISICAO IS 'Auditoria das requisições de exportação recebidas pelo Middleware TagSell';
COMMENT ON COLUMN TAGSELL.REQUISICAO.IDREQUISICAO IS 'Identificador único da requisição de exportação';
COMMENT ON COLUMN TAGSELL.REQUISICAO.IDEMPRESA IS 'Identificador da empresa CISSPoder solicitante';
COMMENT ON COLUMN TAGSELL.REQUISICAO.IDUSUARIO IS 'Identificador do usuário que originou a solicitação';
COMMENT ON COLUMN TAGSELL.REQUISICAO.TPPRECO IS 'Tipo de preço utilizado na geração das ofertas';
COMMENT ON COLUMN TAGSELL.REQUISICAO.QTPRODUTO IS 'Quantidade total de produtos recebidos';
COMMENT ON COLUMN TAGSELL.REQUISICAO.STATUS IS 'Situação atual ou final da requisição';
COMMENT ON COLUMN TAGSELL.REQUISICAO.DTREGISTRO IS 'Data e hora de registro para auditoria e retenção';
CREATE TABLE TAGSELL.REQUISICAO_LOTE (
    IDREQUISICAOLOTE BIGINT NOT NULL GENERATED ALWAYS AS IDENTITY (START WITH 1 INCREMENT BY 1),
    IDREQUISICAO BIGINT NOT NULL,
    NRLOTE INTEGER NOT NULL,
    QTOFERTA INTEGER NOT NULL,
    STATUS VARCHAR(20) NOT NULL,
    DTENVIO TIMESTAMP,
    CDHTTP SMALLINT,
    DSMOTIVO_ERRO VARCHAR(2000),
    CONSTRAINT PK_TAGSELL_REQUISICAO_LOTE PRIMARY KEY (IDREQUISICAOLOTE),
    CONSTRAINT UK_TAGSELL_REQUISICAO_LOTE UNIQUE (IDREQUISICAO, NRLOTE),
    CONSTRAINT FK_TAGSELL_REQLT_REQ FOREIGN KEY (IDREQUISICAO) REFERENCES TAGSELL.REQUISICAO (IDREQUISICAO),
    CONSTRAINT CK_TAGSELL_REQLT_NRLOTE CHECK (NRLOTE > 0)
);
COMMENT ON TABLE TAGSELL.REQUISICAO_LOTE IS 'Auditoria dos lotes enviados à TagSell por requisição de exportação';
COMMENT ON COLUMN TAGSELL.REQUISICAO_LOTE.IDREQUISICAOLOTE IS 'Identificador único do lote';
COMMENT ON COLUMN TAGSELL.REQUISICAO_LOTE.IDREQUISICAO IS 'Identificador da requisição relacionada';
COMMENT ON COLUMN TAGSELL.REQUISICAO_LOTE.NRLOTE IS 'Número sequencial do lote dentro da requisição';
COMMENT ON COLUMN TAGSELL.REQUISICAO_LOTE.QTOFERTA IS 'Quantidade de ofertas enviadas no lote';
COMMENT ON COLUMN TAGSELL.REQUISICAO_LOTE.STATUS IS 'Situação do envio do lote';
COMMENT ON COLUMN TAGSELL.REQUISICAO_LOTE.DTENVIO IS 'Data e hora da tentativa de envio';
COMMENT ON COLUMN TAGSELL.REQUISICAO_LOTE.CDHTTP IS 'Código HTTP retornado pela TagSell';
COMMENT ON COLUMN TAGSELL.REQUISICAO_LOTE.DSMOTIVO_ERRO IS 'Descrição sanitizada do erro do lote';
CREATE TABLE TAGSELL.REQUISICAO_ARQUIVO (
    IDREQUISICAOARQUIVO BIGINT NOT NULL GENERATED ALWAYS AS IDENTITY (START WITH 1 INCREMENT BY 1),
    IDREQUISICAO BIGINT NOT NULL,
    DSNAMESPACE VARCHAR(255) NOT NULL,
    DSBUCKET VARCHAR(255) NOT NULL,
    DSCHAVEOBJETO VARCHAR(1024) NOT NULL,
    DSMIMETYPE VARCHAR(100) NOT NULL,
    QTTAMANHOARQUIVO BIGINT NOT NULL,
    DSHASHARQUIVO VARCHAR(128),
    STATUS VARCHAR(30) NOT NULL,
    DTREGISTRO TIMESTAMP NOT NULL DEFAULT CURRENT TIMESTAMP,
    DTEXCLUSAO TIMESTAMP,
    DSMOTIVO_ERRO VARCHAR(2000),
    CONSTRAINT PK_TAGSELL_REQUISICAO_ARQUIVO PRIMARY KEY (IDREQUISICAOARQUIVO),
    CONSTRAINT FK_TAGSELL_REQARQ_REQ FOREIGN KEY (IDREQUISICAO) REFERENCES TAGSELL.REQUISICAO (IDREQUISICAO),
    CONSTRAINT UK_TAGSELL_REQARQ_OBJETO UNIQUE (DSNAMESPACE, DSBUCKET, DSCHAVEOBJETO),
    CONSTRAINT CK_TAGSELL_REQARQ_TAMANHO CHECK (QTTAMANHOARQUIVO >= 0)
);
COMMENT ON TABLE TAGSELL.REQUISICAO_ARQUIVO IS 'Metadados dos arquivos JSON armazenados externamente no Oracle Storage';
COMMENT ON COLUMN TAGSELL.REQUISICAO_ARQUIVO.IDREQUISICAOARQUIVO IS 'Identificador único do metadado';
COMMENT ON COLUMN TAGSELL.REQUISICAO_ARQUIVO.IDREQUISICAO IS 'Identificador da requisição relacionada';
COMMENT ON COLUMN TAGSELL.REQUISICAO_ARQUIVO.DSNAMESPACE IS 'Namespace do Oracle Storage';
COMMENT ON COLUMN TAGSELL.REQUISICAO_ARQUIVO.DSBUCKET IS 'Bucket do Oracle Storage';
COMMENT ON COLUMN TAGSELL.REQUISICAO_ARQUIVO.DSCHAVEOBJETO IS 'Chave única do objeto no Oracle Storage';
COMMENT ON COLUMN TAGSELL.REQUISICAO_ARQUIVO.DSMIMETYPE IS 'Tipo MIME do arquivo';
COMMENT ON COLUMN TAGSELL.REQUISICAO_ARQUIVO.QTTAMANHOARQUIVO IS 'Tamanho do arquivo em bytes';
COMMENT ON COLUMN TAGSELL.REQUISICAO_ARQUIVO.DSHASHARQUIVO IS 'Hash de integridade, quando aplicável';
COMMENT ON COLUMN TAGSELL.REQUISICAO_ARQUIVO.STATUS IS 'Situação do objeto no ciclo de retenção e exclusão';
COMMENT ON COLUMN TAGSELL.REQUISICAO_ARQUIVO.DTREGISTRO IS 'Data e hora de registro do metadado';
COMMENT ON COLUMN TAGSELL.REQUISICAO_ARQUIVO.DTEXCLUSAO IS 'Data e hora da confirmação de exclusão no Storage';
COMMENT ON COLUMN TAGSELL.REQUISICAO_ARQUIVO.DSMOTIVO_ERRO IS 'Descrição sanitizada da falha de exclusão';
CREATE INDEX TAGSELL.IX_REQUISICAO_DTREGISTRO ON TAGSELL.REQUISICAO (DTREGISTRO);
CREATE INDEX TAGSELL.IX_REQLT_IDREQUISICAO ON TAGSELL.REQUISICAO_LOTE (IDREQUISICAO);
CREATE INDEX TAGSELL.IX_REQARQ_IDREQUISICAO ON TAGSELL.REQUISICAO_ARQUIVO (IDREQUISICAO);
CREATE INDEX TAGSELL.IX_REQARQ_STATUS_REGISTRO ON TAGSELL.REQUISICAO_ARQUIVO (STATUS, DTREGISTRO);
Rotina de retenção — limpeza_tagsell_30_dias.sql


-- 1. Selecionar objetos expirados para exclusão no Oracle Storage.
SELECT ARQUIVO.IDREQUISICAOARQUIVO, ARQUIVO.IDREQUISICAO,
       ARQUIVO.DSNAMESPACE, ARQUIVO.DSBUCKET, ARQUIVO.DSCHAVEOBJETO
  FROM TAGSELL.REQUISICAO_ARQUIVO ARQUIVO
 INNER JOIN TAGSELL.REQUISICAO REQUISICAO
    ON REQUISICAO.IDREQUISICAO = ARQUIVO.IDREQUISICAO
 WHERE REQUISICAO.DTREGISTRO < CURRENT TIMESTAMP - 30 DAYS
   AND ARQUIVO.STATUS IN ('ARMAZENADO', 'ERRO_EXCLUSAO');
-- 2. Antes da chamada ao Storage. Parâmetro: IDREQUISICAOARQUIVO.
UPDATE TAGSELL.REQUISICAO_ARQUIVO
   SET STATUS = 'PENDENTE_EXCLUSAO', DSMOTIVO_ERRO = NULL
 WHERE IDREQUISICAOARQUIVO = ?;
-- 3. Em falha do Storage. Parâmetros: mensagem sanitizada e IDREQUISICAOARQUIVO.
UPDATE TAGSELL.REQUISICAO_ARQUIVO
   SET STATUS = 'ERRO_EXCLUSAO', DSMOTIVO_ERRO = ?
 WHERE IDREQUISICAOARQUIVO = ?;
-- 4. Executar somente após o Storage confirmar a exclusão de todos os objetos da requisição.
-- Parâmetro: IDREQUISICAO.
DELETE FROM TAGSELL.REQUISICAO_ARQUIVO WHERE IDREQUISICAO = ?;
DELETE FROM TAGSELL.REQUISICAO_LOTE WHERE IDREQUISICAO = ?;
DELETE FROM TAGSELL.REQUISICAO WHERE IDREQUISICAO = ?;