-- Adequacao da estrutura original informada: Db2 LUW 11.1/11.5.
-- NAO executar contra Db2 for i ou z/OS sem adaptar e validar a sintaxe.
-- Executar UMA VEZ, conectado ao destino, com backup e aplicacoes/integracoes
-- que leem ou gravam estas tabelas paradas durante TODO o procedimento.
-- Homologar antes. Nao executar automaticamente em producao.
-- Db2 CLP (autocommit habilitado e parada no primeiro erro):
-- db2 -s -v -td@ -f 05_wms/adequacao_wms_pallet_sequence.sql
-- Em editor SQL, configurar @ como delimitador e parar no primeiro erro.
-- Ha commits entre etapas e REORG: o arquivo inteiro NAO e uma transacao.
-- Em caso de erro, nao reiniciar do inicio: avaliar a etapa e a recuperacao.
-- Usuarios da aplicacao precisam de USAGE na nova sequence (ou privilegio
-- equivalente). Conceder ao usuario/role real antes de reabrir a aplicacao.
--
-- PKs finais:
-- PALLET: (IDWMSPALLET)
-- PEDIDO: (IDWMSPALLET, IDPEDIDOCOMPRA)
-- PRODUTO: (IDWMSPALLET, IDPEDIDOCOMPRA, IDPRODUTO, IDSUBPRODUTO)
-- IDLOTE permanece anulavel e FORA da PK. Caso o mesmo produto/subproduto
-- possa ocorrer em varios lotes no mesmo pedido/pallet, rever esta PK antes.
-- NUMSEQUENCIA, QTDPRODUTO, IDLOTE e demais atributos sao preservados.
-- Os IDs artificiais das duas tabelas filhas serao removidos apos o backfill.
-- O trigger informado, que preenche IDPRODUTO a partir de IDSUBPRODUTO,
-- permanece: ele nao referencia as colunas removidas.

-- 1. Verificacoes ANTES de qualquer alteracao persistente.
BEGIN ATOMIC
    IF EXISTS (
        SELECT 1 FROM WMS.TB_WMS_PALLET_PEDIDO
        WHERE IDWMSPALLET IS NULL OR IDPEDIDOCOMPRA IS NULL
    ) THEN
        SIGNAL SQLSTATE '75001'
            SET MESSAGE_TEXT = 'Pedido com pallet/pedido nulo. Corrigir antes de migrar.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM WMS.TB_WMS_PALLET_PEDIDO P
        WHERE NOT EXISTS (
            SELECT 1 FROM WMS.TB_WMS_PALLET H
            WHERE H.IDWMSPALLET = P.IDWMSPALLET
        )
    ) THEN
        SIGNAL SQLSTATE '75002'
            SET MESSAGE_TEXT = 'Pedido sem pallet correspondente. Corrigir antes de migrar.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM WMS.TB_WMS_PALLET_PEDIDO
        GROUP BY IDWMSPALLET, IDPEDIDOCOMPRA
        HAVING COUNT(*) > 1
    ) THEN
        SIGNAL SQLSTATE '75003'
            SET MESSAGE_TEXT = 'Pedidos duplicados na nova PK. Consolidar antes de migrar.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM WMS.TB_WMS_PALLET_PEDIDO_PRODUTO
        WHERE IDWMSPALLETPEDIDO IS NULL
           OR IDPRODUTO IS NULL OR IDSUBPRODUTO IS NULL
    ) THEN
        SIGNAL SQLSTATE '75004'
            SET MESSAGE_TEXT = 'Produto com chave nula. Corrigir antes de migrar.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM WMS.TB_WMS_PALLET_PEDIDO_PRODUTO I
        WHERE NOT EXISTS (
            SELECT 1 FROM WMS.TB_WMS_PALLET_PEDIDO P
            WHERE P.IDWMSPALLETPEDIDO = I.IDWMSPALLETPEDIDO
        )
    ) THEN
        SIGNAL SQLSTATE '75005'
            SET MESSAGE_TEXT = 'Produto sem pedido correspondente. Corrigir antes de migrar.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM WMS.TB_WMS_PALLET_PEDIDO_PRODUTO I
        JOIN WMS.TB_WMS_PALLET_PEDIDO P
          ON P.IDWMSPALLETPEDIDO = I.IDWMSPALLETPEDIDO
        GROUP BY P.IDWMSPALLET, P.IDPEDIDOCOMPRA,
                 I.IDPRODUTO, I.IDSUBPRODUTO
        HAVING COUNT(*) > 1
    ) THEN
        SIGNAL SQLSTATE '75006'
            SET MESSAGE_TEXT = 'Produtos duplicados na nova PK (inclusive lotes diferentes). Rever dados/PK.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM SYSCAT.SEQUENCES
        WHERE SEQSCHEMA = 'WMS' AND SEQNAME = 'SEQ_WMS_PALLET'
    ) THEN
        SIGNAL SQLSTATE '75007'
            SET MESSAGE_TEXT = 'WMS.SEQ_WMS_PALLET ja existe. Verificar migracao anterior.';
    END IF;

    IF (SELECT COALESCE(MAX(BIGINT(IDWMSPALLET)), BIGINT(0))
        FROM WMS.TB_WMS_PALLET) >= 2147483647 THEN
        SIGNAL SQLSTATE '75008'
            SET MESSAGE_TEXT = 'IDWMSPALLET esgotou INTEGER. Migrar tipo antes de criar sequence.';
    END IF;

    -- Outras tabelas nao podem perder seus relacionamentos silenciosamente.
    IF EXISTS (
        SELECT 1 FROM SYSCAT.REFERENCES R
        WHERE R.REFTABSCHEMA = 'WMS'
          AND (
              (R.REFTABNAME = 'TB_WMS_PALLET_PEDIDO'
               AND NOT (R.TABSCHEMA = 'WMS'
                        AND R.TABNAME = 'TB_WMS_PALLET_PEDIDO_PRODUTO'
                        AND R.CONSTNAME = 'TB_WMS_PALLET_PEDIDO_PRODUTO_TB_WMS_PALLET_PEDIDO_FK'))
              OR R.REFTABNAME = 'TB_WMS_PALLET_PEDIDO_PRODUTO'
          )
    ) THEN
        SIGNAL SQLSTATE '75009'
            SET MESSAGE_TEXT = 'Existem FKs adicionais para as filhas. Adaptar migracao aos dependentes.';
    END IF;
END@

-- Contagens de referencia para comparar com o resultado final.
SELECT 'ANTES' AS ETAPA,
       (SELECT COUNT_BIG(*) FROM WMS.TB_WMS_PALLET) AS PALLETS,
       (SELECT COUNT_BIG(*) FROM WMS.TB_WMS_PALLET_PEDIDO) AS PEDIDOS,
       (SELECT COUNT_BIG(*) FROM WMS.TB_WMS_PALLET_PEDIDO_PRODUTO) AS PRODUTOS
FROM SYSIBM.SYSDUMMY1@

-- 2. Sequence inicia ACIMA do maior ID existente, nunca simplesmente em 1.
-- START WITH exige constante; por isso o DDL e montado dinamicamente.
-- Bloco compilado (NOT ATOMIC) para permitir EXECUTE IMMEDIATE.
BEGIN NOT ATOMIC
    DECLARE V_INICIO BIGINT;
    DECLARE V_SQL VARCHAR(1000);

    SELECT CASE WHEN COALESCE(MAX(BIGINT(IDWMSPALLET)), BIGINT(0)) < 0
                THEN BIGINT(1)
                ELSE COALESCE(MAX(BIGINT(IDWMSPALLET)), BIGINT(0)) + 1 END
      INTO V_INICIO
      FROM WMS.TB_WMS_PALLET;

    SET V_SQL = 'CREATE SEQUENCE WMS.SEQ_WMS_PALLET AS INTEGER START WITH '
        || TRIM(CHAR(V_INICIO))
        || ' INCREMENT BY 1 MINVALUE 1 MAXVALUE 2147483647 NO CYCLE CACHE 20';
    EXECUTE IMMEDIATE V_SQL;
END@

-- Mantem os IDs existentes e a PK do pallet; remove somente a geracao.
-- Sem DEFAULT: a aplicacao deve fornecer explicitamente o ID obtido.
ALTER TABLE WMS.TB_WMS_PALLET
    ALTER COLUMN IDWMSPALLET DROP IDENTITY@

-- 3. Copiar o relacionamento antigo ANTES de remover suas colunas.
ALTER TABLE WMS.TB_WMS_PALLET_PEDIDO_PRODUTO
    ADD COLUMN IDWMSPALLET INTEGER
    ADD COLUMN IDPEDIDOCOMPRA INTEGER@

UPDATE WMS.TB_WMS_PALLET_PEDIDO_PRODUTO AS I
   SET (IDWMSPALLET, IDPEDIDOCOMPRA) = (
       SELECT P.IDWMSPALLET, P.IDPEDIDOCOMPRA
       FROM WMS.TB_WMS_PALLET_PEDIDO P
       WHERE P.IDWMSPALLETPEDIDO = I.IDWMSPALLETPEDIDO
   )@

BEGIN ATOMIC
    IF EXISTS (
        SELECT 1 FROM WMS.TB_WMS_PALLET_PEDIDO_PRODUTO I
        LEFT JOIN WMS.TB_WMS_PALLET_PEDIDO P
          ON P.IDWMSPALLETPEDIDO = I.IDWMSPALLETPEDIDO
        WHERE I.IDWMSPALLET IS NULL OR I.IDPEDIDOCOMPRA IS NULL
           OR P.IDWMSPALLETPEDIDO IS NULL
           OR I.IDWMSPALLET <> P.IDWMSPALLET
           OR I.IDPEDIDOCOMPRA <> P.IDPEDIDOCOMPRA
    ) THEN
        SIGNAL SQLSTATE '75010'
            SET MESSAGE_TEXT = 'Falha na copia das chaves. Nao remover os IDs antigos.';
    END IF;
END@

-- 4. Remover a FK que depende da antiga PK e, depois, as antigas PKs.
-- A FK PEDIDO -> PALLET continua existente e nao precisa ser removida.
ALTER TABLE WMS.TB_WMS_PALLET_PEDIDO_PRODUTO
    DROP FOREIGN KEY TB_WMS_PALLET_PEDIDO_PRODUTO_TB_WMS_PALLET_PEDIDO_FK@

ALTER TABLE WMS.TB_WMS_PALLET_PEDIDO_PRODUTO
    DROP PRIMARY KEY@

ALTER TABLE WMS.TB_WMS_PALLET_PEDIDO
    DROP PRIMARY KEY@

-- RESTRICT impede excluir em cascata views/triggers/indices dependentes.
-- Se houver dependencia adicional, parar e adaptar antes de prosseguir.
ALTER TABLE WMS.TB_WMS_PALLET_PEDIDO_PRODUTO
    DROP COLUMN IDWMSPALLETPEDIDOPRODUTO RESTRICT
    DROP COLUMN IDWMSPALLETPEDIDO RESTRICT
    ALTER COLUMN IDWMSPALLET SET NOT NULL
    ALTER COLUMN IDPEDIDOCOMPRA SET NOT NULL
    ALTER COLUMN IDPRODUTO SET NOT NULL@

ALTER TABLE WMS.TB_WMS_PALLET_PEDIDO
    DROP COLUMN IDWMSPALLETPEDIDO RESTRICT
    ALTER COLUMN IDWMSPALLET SET NOT NULL
    ALTER COLUMN IDPEDIDOCOMPRA SET NOT NULL@

-- DROP COLUMN/SET NOT NULL podem deixar REORG pendente em Db2 LUW.
-- Reorganizar ANTES de adicionar PKs/FKs ou voltar a gravar.
CALL SYSPROC.ADMIN_CMD('REORG TABLE WMS.TB_WMS_PALLET_PEDIDO_PRODUTO')@
CALL SYSPROC.ADMIN_CMD('REORG TABLE WMS.TB_WMS_PALLET_PEDIDO')@

-- 5. Criar as chaves definitivas.
ALTER TABLE WMS.TB_WMS_PALLET_PEDIDO
    ADD CONSTRAINT TB_WMS_PALLET_PEDIDO_PK
    PRIMARY KEY (IDWMSPALLET, IDPEDIDOCOMPRA)@

ALTER TABLE WMS.TB_WMS_PALLET_PEDIDO_PRODUTO
    ADD CONSTRAINT TB_WMS_PALLET_PEDIDO_PRODUTO_PK
    PRIMARY KEY (IDWMSPALLET, IDPEDIDOCOMPRA, IDPRODUTO, IDSUBPRODUTO)@

ALTER TABLE WMS.TB_WMS_PALLET_PEDIDO_PRODUTO
    ADD CONSTRAINT TB_WMS_PALLET_PEDIDO_PRODUTO_TB_WMS_PALLET_PEDIDO_FK
    FOREIGN KEY (IDWMSPALLET, IDPEDIDOCOMPRA)
    REFERENCES WMS.TB_WMS_PALLET_PEDIDO (IDWMSPALLET, IDPEDIDOCOMPRA)@

COMMENT ON COLUMN WMS.TB_WMS_PALLET.IDWMSPALLET
    IS 'Identificador do pallet obtido pela aplicacao em WMS.SEQ_WMS_PALLET'@
COMMENT ON COLUMN WMS.TB_WMS_PALLET_PEDIDO_PRODUTO.IDWMSPALLET
    IS 'Pallet do pedido; parte da chave estrangeira composta'@
COMMENT ON COLUMN WMS.TB_WMS_PALLET_PEDIDO_PRODUTO.IDPEDIDOCOMPRA
    IS 'Pedido de compra; parte da chave estrangeira composta'@

-- 6. Conferir contagens (devem coincidir com ANTES), colunas e constraints.
SELECT 'DEPOIS' AS ETAPA,
       (SELECT COUNT_BIG(*) FROM WMS.TB_WMS_PALLET) AS PALLETS,
       (SELECT COUNT_BIG(*) FROM WMS.TB_WMS_PALLET_PEDIDO) AS PEDIDOS,
       (SELECT COUNT_BIG(*) FROM WMS.TB_WMS_PALLET_PEDIDO_PRODUTO) AS PRODUTOS
FROM SYSIBM.SYSDUMMY1@

SELECT TABNAME, COLNAME, TYPENAME, NULLS, IDENTITY
FROM SYSCAT.COLUMNS
WHERE TABSCHEMA = 'WMS'
  AND TABNAME IN ('TB_WMS_PALLET', 'TB_WMS_PALLET_PEDIDO',
                  'TB_WMS_PALLET_PEDIDO_PRODUTO')
ORDER BY TABNAME, COLNO@

SELECT C.TABNAME, C.CONSTNAME, C.TYPE, K.COLNAME, K.COLSEQ
FROM SYSCAT.TABCONST C
JOIN SYSCAT.KEYCOLUSE K
  ON K.TABSCHEMA = C.TABSCHEMA AND K.TABNAME = C.TABNAME
 AND K.CONSTNAME = C.CONSTNAME
WHERE C.TABSCHEMA = 'WMS'
  AND C.TABNAME IN ('TB_WMS_PALLET', 'TB_WMS_PALLET_PEDIDO',
                    'TB_WMS_PALLET_PEDIDO_PRODUTO')
ORDER BY C.TABNAME, C.CONSTNAME, K.COLSEQ@

-- Uso pela aplicacao (EXEMPLO, nao executado pelo arquivo):
-- VALUES NEXT VALUE FOR WMS.SEQ_WMS_PALLET;
-- Guardar o valor retornado em :IDWMSPALLET e reutilizar nos tres INSERTs.
-- INSERT INTO WMS.TB_WMS_PALLET
--   (IDWMSPALLET, NRODOCPALLET, IDEMPRESAORIGEM, IDEMPRESADESTINO)
-- VALUES (:IDWMSPALLET, :NRODOCPALLET, :ORIGEM, :DESTINO);
-- INSERT INTO WMS.TB_WMS_PALLET_PEDIDO
--   (IDWMSPALLET, IDPEDIDOCOMPRA, NUMSEQUENCIA)
-- VALUES (:IDWMSPALLET, :IDPEDIDOCOMPRA, :NUMSEQUENCIA);
-- INSERT INTO WMS.TB_WMS_PALLET_PEDIDO_PRODUTO
--   (IDWMSPALLET, IDPEDIDOCOMPRA, IDPRODUTO, IDSUBPRODUTO, QTDPRODUTO, IDLOTE)
-- VALUES (:IDWMSPALLET, :IDPEDIDOCOMPRA, :IDPRODUTO, :IDSUBPRODUTO, :QTD, :IDLOTE);
-- Efetuar os INSERTs da unidade de negocio na mesma transacao.
-- Consumir a sequence somente UMA vez por pallet; nunca usar MAX(ID)+1
-- na aplicacao, nem NEXT VALUE FOR separadamente em cada tabela filha.
