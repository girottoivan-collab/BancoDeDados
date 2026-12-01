-- DB2: executar com o terminador @ (exemplo: db2 -td@ -vf arquivo.sql).
CREATE OR REPLACE TRIGGER DBA.TR_BD_PEDIDO_COMPRA_BLOQUEIA_DELETE
NO CASCADE BEFORE DELETE ON DBA.PEDIDO_COMPRA
FOR EACH ROW
BEGIN ATOMIC
    SIGNAL SQLSTATE '75001'
        SET MESSAGE_TEXT = 'Processo não permitido: exclusão de registros da tabela PEDIDO_COMPRA.';
END
@
