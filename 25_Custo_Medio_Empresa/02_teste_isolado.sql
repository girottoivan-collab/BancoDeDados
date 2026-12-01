CREATE TABLE DBA.ZZ_T_ES_20261028 AS (SELECT IDEMPRESA, IDPRODUTO, IDSUBPRODUTO, IDLOCALESTOQUE, DTMOVIMENTO, QTDATUALESTOQUE, VALCUSTOMEDIO, VALCUSTOMEDIOBRUTO FROM DBA.ESTOQUE_SINTETICO) WITH NO DATA@
CREATE TABLE DBA.ZZ_T_CM_20261028 AS (SELECT * FROM DBA.CUSTO_MEDIO_EMPRESA) WITH NO DATA@
CREATE OR REPLACE PROCEDURE DBA.ZZ_T_CME_20261028(
    P_IDEMPRESA     INTEGER,
    P_IDPRODUTO     INTEGER,
    P_IDSUBPRODUTO  INTEGER,
    P_DTMOVIMENTO   DATE
)
BEGIN ATOMIC
    DECLARE LC_CONFIG CHAR(1);

    SET LC_CONFIG = 'T';

    -- SOMENTE CONFIG ATIVADA
    IF LC_CONFIG = 'T' THEN

        FOR V_DT AS C_DT CURSOR FOR
            SELECT
                E0.DTMOVIMENTO      AS A_DTMOVIMENTO_0
            FROM
                DBA.ZZ_T_ES_20261028 AS E0
            WHERE
                E0.IDEMPRESA     = P_IDEMPRESA
            AND E0.IDPRODUTO     = P_IDPRODUTO
            AND E0.IDSUBPRODUTO  = P_IDSUBPRODUTO
            AND E0.DTMOVIMENTO   >= P_DTMOVIMENTO
            GROUP BY
                E0.DTMOVIMENTO
            ORDER BY
                E0.DTMOVIMENTO ASC
        DO

            -- Se ainda nao existe registro, insere
            IF NOT EXISTS (
                SELECT
                    1
                FROM
                    DBA.ZZ_T_CM_20261028 AS C
                WHERE
                    C.IDEMPRESA     = P_IDEMPRESA
                AND C.IDPRODUTO     = P_IDPRODUTO
                AND C.IDSUBPRODUTO  = P_IDSUBPRODUTO
                AND C.DTMOVIMENTO   = A_DTMOVIMENTO_0
            ) THEN
                INSERT INTO DBA.ZZ_T_CM_20261028(
                    IDEMPRESA,
                    IDPRODUTO,
                    IDSUBPRODUTO,
                    DTMOVIMENTO,
                    QTDESTOQUE,
                    VALESTOQUE,
                    VALESTOQUEBRUTO,
                    VALCUSTOMEDIO,
                    VALCUSTOMEDIOBRUTO
                ) VALUES (
                    P_IDEMPRESA,
                    P_IDPRODUTO,
                    P_IDSUBPRODUTO,
                    A_DTMOVIMENTO_0,
                    0,
                    0,
                    0,
                    0,
                    0
                );
            END IF;

            -- Atualiza o custo medio usando o ultimo saldo e custo de
            -- cada local
            FOR V_EST AS C_ESD CURSOR FOR
                SELECT
                    -- CALCULO DO CUSTO SEM LOCAL
                    SUM(A_QTDATUALESTOQUE)      AS A_QTDATUALESTOQUE,
                    SUM(A_VALATUALESTOQUE)      AS A_VALATUALESTOQUE,
                    SUM(A_VALATUALESTOQUEBRUTO) AS A_VALATUALESTOQUEBRUTO,

                    CASE WHEN SUM(A_QTDATUALESTOQUE) <> 0 THEN
                        SUM(A_VALATUALESTOQUE) / SUM(A_QTDATUALESTOQUE)
                    ELSE
                        COALESCE((
                            SELECT C_ANT.VALCUSTOMEDIO
                            FROM DBA.ZZ_T_CM_20261028 AS C_ANT
                            WHERE C_ANT.IDEMPRESA = P_IDEMPRESA
                              AND C_ANT.IDPRODUTO = P_IDPRODUTO
                              AND C_ANT.IDSUBPRODUTO = P_IDSUBPRODUTO
                              AND C_ANT.DTMOVIMENTO < A_DTMOVIMENTO_0
                            ORDER BY C_ANT.DTMOVIMENTO DESC
                            FETCH FIRST 1 ROW ONLY
                        ), 0)
                    END                         AS A_VALCUSTOMEDIO,

                    CASE WHEN SUM(A_QTDATUALESTOQUE) <> 0 THEN
                        SUM(A_VALATUALESTOQUEBRUTO) / SUM(A_QTDATUALESTOQUE)
                    ELSE
                        COALESCE((
                            SELECT C_ANT.VALCUSTOMEDIOBRUTO
                            FROM DBA.ZZ_T_CM_20261028 AS C_ANT
                            WHERE C_ANT.IDEMPRESA = P_IDEMPRESA
                              AND C_ANT.IDPRODUTO = P_IDPRODUTO
                              AND C_ANT.IDSUBPRODUTO = P_IDSUBPRODUTO
                              AND C_ANT.DTMOVIMENTO < A_DTMOVIMENTO_0
                            ORDER BY C_ANT.DTMOVIMENTO DESC
                            FETCH FIRST 1 ROW ONLY
                        ), 0)
                    END                         AS A_VALCUSTOMEDIOBRUTO
                FROM
                    (
                    SELECT
                        E.IDLOCALESTOQUE,
                        DEC(QTDATUALESTOQUE,20,8)                                   AS A_QTDATUALESTOQUE,
                        DEC(QTDATUALESTOQUE,20,8) * DEC(VALCUSTOMEDIO,20,8)         AS A_VALATUALESTOQUE,
                        DEC(QTDATUALESTOQUE,20,8) * DEC(VALCUSTOMEDIOBRUTO,20,8)    AS A_VALATUALESTOQUEBRUTO
                    FROM
                        DBA.ZZ_T_ES_20261028 AS E
                    WHERE
                        E.IDEMPRESA     = P_IDEMPRESA
                    AND E.IDPRODUTO     = P_IDPRODUTO
                    AND E.IDSUBPRODUTO  = P_IDSUBPRODUTO
                    AND E.DTMOVIMENTO   = (
                            SELECT
                                MAX(E2.DTMOVIMENTO)
                            FROM
                                DBA.ZZ_T_ES_20261028 AS E2
                            WHERE
                                E2.IDEMPRESA        = E.IDEMPRESA
                            AND E2.IDLOCALESTOQUE   = E.IDLOCALESTOQUE
                            AND E2.IDPRODUTO        = E.IDPRODUTO
                            AND E2.IDSUBPRODUTO     = E.IDSUBPRODUTO
                            AND E2.DTMOVIMENTO     <= A_DTMOVIMENTO_0
                        )
                    ) AS V0
            DO
                UPDATE
                    DBA.ZZ_T_CM_20261028
                SET
                    VALESTOQUE      = A_VALATUALESTOQUE,
                    VALESTOQUEBRUTO = A_VALATUALESTOQUEBRUTO,
                    QTDESTOQUE      = A_QTDATUALESTOQUE,
                    VALCUSTOMEDIO   = A_VALCUSTOMEDIO,
                    VALCUSTOMEDIOBRUTO   = A_VALCUSTOMEDIOBRUTO
               WHERE
                    IDEMPRESA     = P_IDEMPRESA
                AND IDPRODUTO     = P_IDPRODUTO
                AND IDSUBPRODUTO  = P_IDSUBPRODUTO
                AND DTMOVIMENTO   = A_DTMOVIMENTO_0
                ;
            END FOR;
        END FOR;
    END IF;
END
@

INSERT INTO DBA.ZZ_T_ES_20261028 VALUES
(1,1,1,1,'2026-01-01',10,12.5,15),
(1,1,1,1,'2026-01-02',0,0,0),
(1,1,1,1,'2026-01-03',0,0,0),
(1,1,1,1,'2026-01-04',4,20,25),
(2,1,1,1,'2026-01-01',0,0,0)@
CALL DBA.ZZ_T_CME_20261028(1,1,1,DATE('2026-01-01'))@
CALL DBA.ZZ_T_CME_20261028(2,1,1,DATE('2026-01-01'))@
BEGIN ATOMIC
IF (SELECT COUNT(*) FROM DBA.ZZ_T_CM_20261028 WHERE IDEMPRESA=1 AND DTMOVIMENTO IN ('2026-01-02','2026-01-03') AND QTDESTOQUE=0 AND VALCUSTOMEDIO=12.5 AND VALCUSTOMEDIOBRUTO=15) <> 2 THEN
 SIGNAL SQLSTATE '75001' SET MESSAGE_TEXT='Falha: preservacao de custo em saldo zero';
END IF;
IF (SELECT COUNT(*) FROM DBA.ZZ_T_CM_20261028 WHERE IDEMPRESA=1 AND DTMOVIMENTO='2026-01-04' AND QTDESTOQUE=4 AND VALCUSTOMEDIO=20 AND VALCUSTOMEDIOBRUTO=25) <> 1 THEN
 SIGNAL SQLSTATE '75002' SET MESSAGE_TEXT='Falha: calculo com saldo nao zero';
END IF;
IF (SELECT COUNT(*) FROM DBA.ZZ_T_CM_20261028 WHERE IDEMPRESA=2 AND QTDESTOQUE=0 AND VALCUSTOMEDIO=0 AND VALCUSTOMEDIOBRUTO=0) <> 1 THEN
 SIGNAL SQLSTATE '75003' SET MESSAGE_TEXT='Falha: ausencia de historico';
END IF;
END@
SELECT * FROM DBA.ZZ_T_CM_20261028 ORDER BY IDEMPRESA,DTMOVIMENTO@
ROLLBACK@
