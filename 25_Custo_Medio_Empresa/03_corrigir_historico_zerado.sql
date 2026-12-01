-- DB2 SQL PL. Terminador: @
-- Executar com autocommit desabilitado para conferir antes do COMMIT.
-- Exemplo CLP: db2 +c -s -td@ -f 03_corrigir_historico_zerado.sql
-- Nao inclui COMMIT: confirmar a transacao apenas apos conferir o resultado.

BEGIN ATOMIC
    DECLARE V_MEDIO DECIMAL(15,6);
    DECLARE V_BRUTO DECIMAL(15,6);
    DECLARE V_ATUALIZADAS BIGINT DEFAULT 0;
    DECLARE V_AFETADAS BIGINT DEFAULT 0;

    -- A ordem permite propagar o custo por datas consecutivas zeradas.
    FOR R AS
        SELECT IDEMPRESA, IDPRODUTO, IDSUBPRODUTO, DTMOVIMENTO
        FROM DBA.CUSTO_MEDIO_EMPRESA
        WHERE VALCUSTOMEDIO = 0
          AND VALCUSTOMEDIOBRUTO = 0
        ORDER BY IDEMPRESA, IDPRODUTO, IDSUBPRODUTO, DTMOVIMENTO
    DO
        SET V_MEDIO = NULL;
        SET V_BRUTO = NULL;

        -- Sem linha anterior, a consulta escalar retorna NULL.
        SET V_MEDIO = (
            SELECT ANT.VALCUSTOMEDIO
            FROM DBA.CUSTO_MEDIO_EMPRESA AS ANT
            WHERE ANT.IDEMPRESA = R.IDEMPRESA
              AND ANT.IDPRODUTO = R.IDPRODUTO
              AND ANT.IDSUBPRODUTO = R.IDSUBPRODUTO
              AND ANT.DTMOVIMENTO < R.DTMOVIMENTO
            ORDER BY ANT.DTMOVIMENTO DESC
            FETCH FIRST 1 ROW ONLY
        );

        SET V_BRUTO = (
            SELECT ANT.VALCUSTOMEDIOBRUTO
            FROM DBA.CUSTO_MEDIO_EMPRESA AS ANT
            WHERE ANT.IDEMPRESA = R.IDEMPRESA
              AND ANT.IDPRODUTO = R.IDPRODUTO
              AND ANT.IDSUBPRODUTO = R.IDSUBPRODUTO
              AND ANT.DTMOVIMENTO < R.DTMOVIMENTO
            ORDER BY ANT.DTMOVIMENTO DESC
            FETCH FIRST 1 ROW ONLY
        );

        IF V_MEDIO IS NOT NULL AND V_MEDIO <> 0
           AND V_BRUTO IS NOT NULL AND V_BRUTO <> 0 THEN
            UPDATE DBA.CUSTO_MEDIO_EMPRESA
               SET VALCUSTOMEDIO = V_MEDIO,
                   VALCUSTOMEDIOBRUTO = V_BRUTO
             WHERE IDEMPRESA = R.IDEMPRESA
               AND IDPRODUTO = R.IDPRODUTO
               AND IDSUBPRODUTO = R.IDSUBPRODUTO
               AND DTMOVIMENTO = R.DTMOVIMENTO
               AND VALCUSTOMEDIO = 0
               AND VALCUSTOMEDIOBRUTO = 0;

            GET DIAGNOSTICS V_AFETADAS = ROW_COUNT;
            SET V_ATUALIZADAS = V_ATUALIZADAS + V_AFETADAS;
        END IF;
    END FOR;

END
@

-- Apos conferir, executar uma das opcoes na MESMA conexao:
-- COMMIT@
-- ROLLBACK@
