CREATE OR REPLACE FUNCTION DBA.UF_BUSCACUSTOMEDIO (
    @EMPRESA        INTEGER,
    @PRODUTO        INTEGER,
    @SUBPRODUTO     INTEGER,
    @LOCALESTOQUE   INTEGER,
    @MOVIMENTO      DATE
)
RETURNS NUMERIC(15,6)
LANGUAGE SQL
READS SQL DATA
DETERMINISTIC
BEGIN ATOMIC
    DECLARE LDE_CUSTOMEDIO          DECIMAL(15,6);
    DECLARE LI_TIPOCUSTO            INTEGER;
    DECLARE LC_CUSTOMEDIOREPLICADO  CHAR(1);   /* DB2 NAO ACEITA BOOLEAN EM FUNCOES... DISPARA ERRO SQLSTATE 428H2. VAI ENTENDER... */

    SET LC_CUSTOMEDIOREPLICADO = DBA.UF_GET_CUSTO_REPLICADO(@EMPRESA,@MOVIMENTO);

    -- 1-Local de estoque com custo médio maior que 0
    -- 2-Local de estoque com custo médio e quantidade em estoque maior que 0
    -- 3-Local de estoque com quantidade em estoque maior que 0
    -- 4-Considerar o saldo inicial como 0 do local de estoque caso negativo
    SET LI_TIPOCUSTO = ( SELECT IDTIPOCUSTO
                         FROM   DBA.CONFIG_ESCRITURACAO_FISCAL
                         WHERE  IDEMPRESA = @EMPRESA );

    --
    -- HABILITADO: Custo medio replicado para locais da mesma empresa
    --
    IF LC_CUSTOMEDIOREPLICADO = 'T' THEN
        -- CUSTO MEDIO REPLICADO, IGNORA LOCAL DE ESTOQUE EM TODAS AS CONDICOES
        SET LDE_CUSTOMEDIO = (
            SELECT
                MAX(CME.VALCUSTOMEDIO)
            FROM
                DBA.CUSTO_MEDIO_EMPRESA AS CME
            WHERE
                CME.IDEMPRESA       = @EMPRESA      AND
                CME.IDPRODUTO       = @PRODUTO      AND
                CME.IDSUBPRODUTO    = @SUBPRODUTO   AND
                CME.DTMOVIMENTO     = (
                    SELECT
                        MAX(CME2.DTMOVIMENTO)
                    FROM
                        DBA.CUSTO_MEDIO_EMPRESA AS CME2
                    WHERE
                        CME2.IDEMPRESA       = @EMPRESA      AND
                        CME2.IDPRODUTO       = @PRODUTO      AND
                        CME2.IDSUBPRODUTO    = @SUBPRODUTO   AND
                        CME2.DTMOVIMENTO    <= @MOVIMENTO
                )
        );

        SET LDE_CUSTOMEDIO = COALESCE(LDE_CUSTOMEDIO,0);

        IF LDE_CUSTOMEDIO <= 0 THEN
            --
            -- 1-Local de estoque com custo médio maior que 0
            --
            IF LI_TIPOCUSTO = 1 THEN
                SET LDE_CUSTOMEDIO = (
                    SELECT
                        CASE
                            WHEN(SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) > 0 THEN
                                CASE
                                    WHEN SUM(ESTOQUE.VALSALDOINICIAL) = 0 AND SUM(ESTOQUE.QTDSALDOINICIAL) < 0 THEN
                                        CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                        CAST((SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                                    ELSE
                                        CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                        CAST((SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                                END
                            ELSE
                                CAST(0 AS DECIMAL(15,6))
                        END AS CUSTOMEDIO
                    FROM
                        (
                        SELECT
                            V0.QTDATUALESTOQUE,
                            V0.VALATUALESTOQUE,
                            V0.QTDSALDOINICIAL,
                            V0.QTDENTRAESTOQUE,
                            V0.QTDAJUSTEBALANCO,
                            V0.VALSALDOINICIAL,
                            V0.VALENTRAESTOQUE,
                            V0.VALAJUSTEBALANCO,
                            ROW_NUMBER() OVER(
                                PARTITION BY
                                    COALESCE(V0.IDEMPRESAPROPRIETARIA, V0.IDEMPRESA),
                                    V0.IDPRODUTO,
                                    V0.IDSUBPRODUTO
                                ORDER BY
                                    V0.DTMOVIMENTO DESC
                            ) AS LINHA
                         FROM
                            (
                            SELECT
                                ECL.IDEMPRESAPROPRIETARIA,
                                ES.IDEMPRESA,
                                ES.IDPRODUTO,
                                ES.IDSUBPRODUTO,
                                ES.DTMOVIMENTO,
                                SUM(ES.QTDATUALESTOQUE) AS QTDATUALESTOQUE,
                                SUM(ES.VALATUALESTOQUE) AS VALATUALESTOQUE,
                                SUM(ES.QTDSALDOINICIAL) AS QTDSALDOINICIAL,
                                SUM(ES.QTDENTRAESTOQUE) AS QTDENTRAESTOQUE,
                                SUM(ES.QTDAJUSTEBALANCO) AS QTDAJUSTEBALANCO,
                                SUM(ES.VALSALDOINICIAL) AS VALSALDOINICIAL,
                                SUM(ES.VALENTRAESTOQUE) AS VALENTRAESTOQUE,
                                SUM(ES.VALAJUSTEBALANCO) AS VALAJUSTEBALANCO
                             FROM
                                DBA.ESTOQUE_SINTETICO AS ES
                             JOIN
                                DBA.ESTOQUE_CADASTRO_LOCAL ECL
                                    ON ( ES.IDLOCALESTOQUE = ECL.IDLOCALESTOQUE )
                             WHERE
                                LI_TIPOCUSTO = 1 AND
                                COALESCE(ECL.IDEMPRESAPROPRIETARIA, ES.IDEMPRESA) = @EMPRESA AND
                                ES.IDPRODUTO    = @PRODUTO AND
                                ES.IDSUBPRODUTO = @SUBPRODUTO AND
                                ES.DTMOVIMENTO <= @MOVIMENTO AND
                                COALESCE(ECL.FLAGESTOQUETERCEIROS,'F') = 'F'

                            GROUP BY
                                ECL.IDEMPRESAPROPRIETARIA,
                                ES.IDEMPRESA,
                                ES.IDPRODUTO,
                                ES.IDSUBPRODUTO,
                                ES.DTMOVIMENTO
                            ) AS V0
                        WHERE
                            ( QTDSALDOINICIAL + QTDENTRAESTOQUE + QTDAJUSTEBALANCO ) > 0 AND
                            ( VALSALDOINICIAL + VALENTRAESTOQUE + VALAJUSTEBALANCO ) > 0
                        ) AS ESTOQUE
                    WHERE
                        LINHA = 1
                );

            END IF;

            --
            -- 2-Local de estoque com custo médio e quantidade em estoque maior que 0
            --
            IF LI_TIPOCUSTO = 2 THEN

                SET LDE_CUSTOMEDIO = (
                    SELECT
                        CASE
                            WHEN(SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) > 0 THEN
                                CASE
                                    WHEN SUM(ESTOQUE.VALSALDOINICIAL) = 0 AND SUM(ESTOQUE.QTDSALDOINICIAL) < 0 THEN
                                        CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                        CAST((SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                                    ELSE
                                        CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                        CAST((SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                                END
                            ELSE
                                CAST(0 AS DECIMAL(15,6))
                        END AS CUSTOMEDIO
                    FROM
                        (
                        SELECT
                            V0.QTDATUALESTOQUE,
                            V0.VALATUALESTOQUE,
                            V0.QTDSALDOINICIAL,
                            V0.QTDENTRAESTOQUE,
                            V0.QTDAJUSTEBALANCO,
                            V0.VALSALDOINICIAL,
                            V0.VALENTRAESTOQUE,
                            V0.VALAJUSTEBALANCO,
                            ROW_NUMBER() OVER(
                                PARTITION BY
                                    COALESCE(V0.IDEMPRESAPROPRIETARIA, V0.IDEMPRESA),
                                    V0.IDPRODUTO,
                                    V0.IDSUBPRODUTO
                                ORDER BY
                                    V0.DTMOVIMENTO DESC
                            ) AS LINHA
                         FROM
                            (
                            SELECT
                                ECL.IDEMPRESAPROPRIETARIA,
                                ES.IDEMPRESA,
                                ES.IDPRODUTO,
                                ES.IDSUBPRODUTO,
                                ES.DTMOVIMENTO,
                                SUM(ES.QTDATUALESTOQUE) AS QTDATUALESTOQUE,
                                SUM(ES.VALATUALESTOQUE) AS VALATUALESTOQUE,
                                SUM(ES.QTDSALDOINICIAL) AS QTDSALDOINICIAL,
                                SUM(ES.QTDENTRAESTOQUE) AS QTDENTRAESTOQUE,
                                SUM(ES.QTDAJUSTEBALANCO) AS QTDAJUSTEBALANCO,
                                SUM(ES.VALSALDOINICIAL) AS VALSALDOINICIAL,
                                SUM(ES.VALENTRAESTOQUE) AS VALENTRAESTOQUE,
                                SUM(ES.VALAJUSTEBALANCO) AS VALAJUSTEBALANCO
                             FROM
                                DBA.ESTOQUE_SINTETICO AS ES
                             JOIN
                                DBA.ESTOQUE_CADASTRO_LOCAL ECL
                                    ON ( ES.IDLOCALESTOQUE = ECL.IDLOCALESTOQUE )
                             WHERE
                                LI_TIPOCUSTO = 2 AND
                                COALESCE(ECL.IDEMPRESAPROPRIETARIA, ES.IDEMPRESA) = @EMPRESA AND
                                ES.IDPRODUTO    = @PRODUTO    AND
                                ES.IDSUBPRODUTO = @SUBPRODUTO AND
                                ES.DTMOVIMENTO <= @MOVIMENTO  AND
                                COALESCE(ECL.FLAGESTOQUETERCEIROS,'F') = 'F'
                            GROUP BY
                                ECL.IDEMPRESAPROPRIETARIA,
                                ES.IDEMPRESA,
                                ES.IDPRODUTO,
                                ES.IDSUBPRODUTO,
                                ES.DTMOVIMENTO
                            ) AS V0
                        WHERE
                            ( QTDSALDOINICIAL + QTDENTRAESTOQUE + QTDAJUSTEBALANCO ) > 0 AND
                            ( VALSALDOINICIAL + VALENTRAESTOQUE + VALAJUSTEBALANCO ) > 0
                        ) AS ESTOQUE
                    WHERE
                        LINHA = 1 AND
                        QTDATUALESTOQUE > 0
                );

            END IF;

            --
            -- 3-Local de estoque com quantidade em estoque maior que 0
            --
            IF LI_TIPOCUSTO = 3 THEN

                SET LDE_CUSTOMEDIO = (
                    SELECT
                        CASE
                            WHEN(SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) > 0 THEN
                                CASE
                                    WHEN SUM(ESTOQUE.VALSALDOINICIAL) = 0 AND SUM(ESTOQUE.QTDSALDOINICIAL) < 0 THEN
                                        CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                        CAST((SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                                    ELSE
                                        CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                        CAST((SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                                END
                            ELSE
                                CAST(0 AS DECIMAL(15,6))
                        END AS CUSTOMEDIO
                    FROM
                        (
                        SELECT
                            V0.QTDATUALESTOQUE,
                            V0.VALATUALESTOQUE,
                            V0.QTDSALDOINICIAL,
                            V0.QTDENTRAESTOQUE,
                            V0.QTDAJUSTEBALANCO,
                            V0.VALSALDOINICIAL,
                            V0.VALENTRAESTOQUE,
                            V0.VALAJUSTEBALANCO,
                            ROW_NUMBER() OVER(
                                PARTITION BY
                                    COALESCE(V0.IDEMPRESAPROPRIETARIA, V0.IDEMPRESA),
                                    V0.IDPRODUTO,
                                    V0.IDSUBPRODUTO
                                ORDER BY
                                    V0.DTMOVIMENTO DESC
                            ) AS LINHA
                         FROM
                            (
                            SELECT
                                ECL.IDEMPRESAPROPRIETARIA,
                                ES.IDEMPRESA,
                                ES.IDPRODUTO,
                                ES.IDSUBPRODUTO,
                                ES.DTMOVIMENTO,
                                SUM(ES.QTDATUALESTOQUE) AS QTDATUALESTOQUE,
                                SUM(ES.VALATUALESTOQUE) AS VALATUALESTOQUE,
                                SUM(ES.QTDSALDOINICIAL) AS QTDSALDOINICIAL,
                                SUM(ES.QTDENTRAESTOQUE) AS QTDENTRAESTOQUE,
                                SUM(ES.QTDAJUSTEBALANCO) AS QTDAJUSTEBALANCO,
                                SUM(ES.VALSALDOINICIAL) AS VALSALDOINICIAL,
                                SUM(ES.VALENTRAESTOQUE) AS VALENTRAESTOQUE,
                                SUM(ES.VALAJUSTEBALANCO) AS VALAJUSTEBALANCO
                             FROM
                                DBA.ESTOQUE_SINTETICO AS ES
                             JOIN
                                DBA.ESTOQUE_CADASTRO_LOCAL ECL
                                    ON ( ES.IDLOCALESTOQUE = ECL.IDLOCALESTOQUE )
                             WHERE
                                LI_TIPOCUSTO = 3 AND
                                COALESCE(ECL.IDEMPRESAPROPRIETARIA, ES.IDEMPRESA) = @EMPRESA AND
                                ES.IDPRODUTO    = @PRODUTO    AND
                                ES.IDSUBPRODUTO = @SUBPRODUTO AND
                                ES.DTMOVIMENTO <= @MOVIMENTO  AND
                                COALESCE(ECL.FLAGESTOQUETERCEIROS,'F') = 'F'
                            GROUP BY
                                ECL.IDEMPRESAPROPRIETARIA,
                                ES.IDEMPRESA,
                                ES.IDPRODUTO,
                                ES.IDSUBPRODUTO,
                                ES.DTMOVIMENTO
                            ) AS V0
                        ) AS ESTOQUE
                    WHERE
                        LINHA = 1 AND
                        QTDATUALESTOQUE > 0
                );

            END IF;

            --
            -- 4-Considerar o saldo inicial como 0 do local de estoque caso negativo
            --
            IF LI_TIPOCUSTO = 4 THEN
                -- Na teoria, este cálculo deve funcionar se removermos o IDLOCALESTOQUE.
                SET LDE_CUSTOMEDIO = (
                    SELECT
                        CASE
                            WHEN(SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) > 0 THEN
                                    CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                    CAST((SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                            ELSE
                                    CAST(0 AS DECIMAL(15,6))
                        END AS CUSTOMEDIO
                    FROM
                        (
                        SELECT
                            V0.QTDATUALESTOQUE,
                            V0.VALATUALESTOQUE,
                            V0.QTDSALDOINICIAL,
                            V0.QTDENTRAESTOQUE,
                            V0.QTDAJUSTEBALANCO,
                            V0.VALSALDOINICIAL,
                            V0.VALENTRAESTOQUE,
                            V0.VALAJUSTEBALANCO,
                            ROW_NUMBER() OVER(
                                PARTITION BY
                                    COALESCE(V0.IDEMPRESAPROPRIETARIA, V0.IDEMPRESA),
                                    V0.IDPRODUTO,
                                    V0.IDSUBPRODUTO
                                ORDER BY
                                    V0.DTMOVIMENTO DESC
                            ) AS LINHA
                         FROM
                            (
                            SELECT
                                ECL.IDEMPRESAPROPRIETARIA,
                                ES.IDEMPRESA,
                                ES.IDPRODUTO,
                                ES.IDSUBPRODUTO,
                                ES.DTMOVIMENTO,
                                SUM(ES.QTDATUALESTOQUE) AS QTDATUALESTOQUE,
                                SUM(ES.VALATUALESTOQUE) AS VALATUALESTOQUE,
                                SUM(CASE WHEN ES.VALSALDOINICIAL = 0 AND ES.QTDSALDOINICIAL < 0 THEN 0 ELSE ES.QTDSALDOINICIAL END) AS QTDSALDOINICIAL,
                                SUM(ES.QTDENTRAESTOQUE) AS QTDENTRAESTOQUE,
                                SUM(ES.QTDAJUSTEBALANCO) AS QTDAJUSTEBALANCO,
                                SUM(ES.VALSALDOINICIAL) AS VALSALDOINICIAL,
                                SUM(ES.VALENTRAESTOQUE) AS VALENTRAESTOQUE,
                                SUM(ES.VALAJUSTEBALANCO) AS VALAJUSTEBALANCO
                            FROM
                                DBA.ESTOQUE_SINTETICO AS ES
                            JOIN
                                DBA.ESTOQUE_CADASTRO_LOCAL ECL
                                    ON ( ES.IDLOCALESTOQUE = ECL.IDLOCALESTOQUE )
                            WHERE
                                LI_TIPOCUSTO = 4 AND
                                COALESCE(ECL.IDEMPRESAPROPRIETARIA, ES.IDEMPRESA) = @EMPRESA AND
                                ES.IDPRODUTO    = @PRODUTO    AND
                                ES.IDSUBPRODUTO = @SUBPRODUTO AND
                                ES.DTMOVIMENTO <= @MOVIMENTO  AND
                                COALESCE(ECL.FLAGESTOQUETERCEIROS,'F') = 'F'
                            GROUP BY
                                ECL.IDEMPRESAPROPRIETARIA,
                                ES.IDEMPRESA,
                                ES.IDPRODUTO,
                                ES.IDSUBPRODUTO,
                                ES.DTMOVIMENTO
                            ) AS V0
                        ) AS ESTOQUE
                    WHERE
                        LINHA = 1 AND
                        QTDATUALESTOQUE > 0
                );

            END IF;
        END IF;
    END IF;

    --
    -- DESABILITADO: Custo medio não é replicado para locais da mesma empresa
    --               Considera o custo individualmente para cada local.
    --
    IF LC_CUSTOMEDIOREPLICADO = 'F' THEN
        IF @LOCALESTOQUE > 0 THEN
            SET LDE_CUSTOMEDIO = (
                SELECT
                    ESA.VALCUSTOMEDIO
                FROM
                    DBA.ESTOQUE_SALDO_ATUAL AS ESA
                WHERE
                    ESA.IDEMPRESA      = @EMPRESA       AND
                    ESA.IDPRODUTO      = @PRODUTO       AND
                    ESA.IDSUBPRODUTO   = @SUBPRODUTO    AND
                    ESA.IDLOCALESTOQUE = @LOCALESTOQUE  AND
                    ESA.DTMOVIMENTO   <= @MOVIMENTO );

            IF COALESCE(LDE_CUSTOMEDIO,0) <= 0 THEN
                SET LDE_CUSTOMEDIO = (
                    SELECT
                        VALCUSTOMEDIO
                    FROM
                        (
                        SELECT
                            EST_SIN.VALCUSTOMEDIO,
                            ROW_NUMBER()
                                OVER(PARTITION BY EST_SIN.IDEMPRESA,
                                                  EST_SIN.IDPRODUTO,
                                                  EST_SIN.IDSUBPRODUTO,
                                                  EST_SIN.IDLOCALESTOQUE
                                     ORDER BY EST_SIN.DTMOVIMENTO DESC ) AS LINHA
                        FROM
                            DBA.ESTOQUE_SINTETICO AS EST_SIN
                        WHERE
                            EST_SIN.IDEMPRESA       = @EMPRESA      AND
                            EST_SIN.IDPRODUTO       = @PRODUTO      AND
                            EST_SIN.IDSUBPRODUTO    = @SUBPRODUTO   AND
                            EST_SIN.IDLOCALESTOQUE  = @LOCALESTOQUE AND
                            EST_SIN.DTMOVIMENTO    <= @MOVIMENTO
                        ) AS TMP
                    WHERE
                        TMP.LINHA = 1
                );
            END IF;

            IF COALESCE(LDE_CUSTOMEDIO,0) <= 0 THEN
                SET LDE_CUSTOMEDIO = (
                    SELECT
                        MAX(CUSTOMEDIO)
                    FROM
                        (SELECT
                            CASE
                                WHEN EST_SIN.VALSALDOINICIAL = 0 AND EST_SIN.QTDSALDOINICIAL < 0 THEN
                                    CAST((EST_SIN.VALSALDOINICIAL+EST_SIN.VALENTRAESTOQUE+EST_SIN.VALAJUSTEBALANCO)/(EST_SIN.QTDENTRAESTOQUE+EST_SIN.QTDAJUSTEBALANCO) AS DECIMAL(15,6))
                                ELSE
                                    CAST((EST_SIN.VALSALDOINICIAL+EST_SIN.VALENTRAESTOQUE+EST_SIN.VALAJUSTEBALANCO)/(EST_SIN.QTDSALDOINICIAL+EST_SIN.QTDENTRAESTOQUE+EST_SIN.QTDAJUSTEBALANCO) AS DECIMAL(15,6))
                            END AS CUSTOMEDIO,
                            ROW_NUMBER() OVER(PARTITION BY IDEMPRESA, IDPRODUTO, IDSUBPRODUTO, IDLOCALESTOQUE
                                              ORDER BY DTMOVIMENTO DESC) AS LINHA
                        FROM
                            DBA.ESTOQUE_SINTETICO AS EST_SIN
                        WHERE
                            IDEMPRESA       = @EMPRESA        AND
                            IDPRODUTO       = @PRODUTO        AND
                            IDSUBPRODUTO    = @SUBPRODUTO     AND
                            DTMOVIMENTO    <= @MOVIMENTO      AND
                            IDLOCALESTOQUE  = @LOCALESTOQUE   AND
                            (QTDSALDOINICIAL+QTDENTRAESTOQUE+QTDAJUSTEBALANCO) > 0 AND
                            (VALSALDOINICIAL+VALENTRAESTOQUE+VALAJUSTEBALANCO) > 0
                        ) AS EST
                    WHERE
                        EST.LINHA = 1
                );
            END IF;
        ELSE
            --
            -- 1-Local de estoque com custo médio maior que 0
            --
            IF LI_TIPOCUSTO = 1 THEN
                SET LDE_CUSTOMEDIO = (
                    SELECT
                        CASE
                            WHEN(SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) > 0 THEN
                                CASE
                                    WHEN SUM(ESTOQUE.VALSALDOINICIAL) = 0 AND SUM(ESTOQUE.QTDSALDOINICIAL) < 0 THEN
                                        CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                        CAST((SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                                    ELSE
                                        CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                        CAST((SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                                END
                            ELSE
                                CAST(0 AS DECIMAL(15,6))
                        END AS CUSTOMEDIO
                    FROM
                        (
                        SELECT
                            ES.QTDATUALESTOQUE,
                            ES.VALATUALESTOQUE,
                            ES.QTDSALDOINICIAL,
                            ES.QTDENTRAESTOQUE,
                            ES.QTDAJUSTEBALANCO,
                            ES.VALSALDOINICIAL,
                            ES.VALENTRAESTOQUE,
                            ES.VALAJUSTEBALANCO,
                            ROW_NUMBER() OVER(PARTITION BY COALESCE(ECL.IDEMPRESAPROPRIETARIA, ES.IDEMPRESA),
                                                           ES.IDPRODUTO,
                                                           ES.IDSUBPRODUTO,
                                                           ES.IDLOCALESTOQUE
                                              ORDER BY     ES.DTMOVIMENTO DESC ) AS LINHA
                         FROM
                            DBA.ESTOQUE_SINTETICO AS ES
                         JOIN
                            DBA.ESTOQUE_CADASTRO_LOCAL ECL
                                ON ( ES.IDLOCALESTOQUE = ECL.IDLOCALESTOQUE )
                         WHERE
                            LI_TIPOCUSTO = 1 AND
                            COALESCE(ECL.IDEMPRESAPROPRIETARIA, ES.IDEMPRESA) = @EMPRESA AND
                            ES.IDPRODUTO    = @PRODUTO AND
                            ES.IDSUBPRODUTO = @SUBPRODUTO AND
                            ES.DTMOVIMENTO <= @MOVIMENTO AND
                            COALESCE(ECL.FLAGESTOQUETERCEIROS,'F') = 'F' AND
                            ( ES.QTDSALDOINICIAL + ES.QTDENTRAESTOQUE + ES.QTDAJUSTEBALANCO ) > 0 AND
                            ( ES.VALSALDOINICIAL + ES.VALENTRAESTOQUE + ES.VALAJUSTEBALANCO ) > 0
                        ) AS ESTOQUE
                    WHERE
                        LINHA = 1
                );

            END IF;

            --
            -- 2-Local de estoque com custo médio e quantidade em estoque maior que 0
            --
            IF LI_TIPOCUSTO = 2 THEN

                SET LDE_CUSTOMEDIO = (
                    SELECT
                        CASE
                            WHEN(SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) > 0 THEN
                                CASE
                                    WHEN SUM(ESTOQUE.VALSALDOINICIAL) = 0 AND SUM(ESTOQUE.QTDSALDOINICIAL) < 0 THEN
                                        CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                        CAST((SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                                    ELSE
                                        CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                        CAST((SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                                END
                            ELSE
                                CAST(0 AS DECIMAL(15,6))
                        END AS CUSTOMEDIO
                    FROM
                        (
                        SELECT
                            ES.QTDATUALESTOQUE,
                            ES.VALATUALESTOQUE,
                            ES.QTDSALDOINICIAL,
                            ES.QTDENTRAESTOQUE,
                            ES.QTDAJUSTEBALANCO,
                            ES.VALSALDOINICIAL,
                            ES.VALENTRAESTOQUE,
                            ES.VALAJUSTEBALANCO,
                            ROW_NUMBER() OVER( PARTITION BY COALESCE(ECL.IDEMPRESAPROPRIETARIA, ES.IDEMPRESA),
                                                            ES.IDPRODUTO,
                                                            ES.IDSUBPRODUTO,
                                                            ES.IDLOCALESTOQUE
                                                 ORDER BY   ES.DTMOVIMENTO DESC ) AS LINHA
                         FROM
                            DBA.ESTOQUE_SINTETICO AS ES
                         JOIN
                            DBA.ESTOQUE_CADASTRO_LOCAL ECL
                                ON ( ES.IDLOCALESTOQUE = ECL.IDLOCALESTOQUE )
                         WHERE
                            LI_TIPOCUSTO = 2 AND
                            COALESCE(ECL.IDEMPRESAPROPRIETARIA, ES.IDEMPRESA) = @EMPRESA AND
                            ES.IDPRODUTO    = @PRODUTO    AND
                            ES.IDSUBPRODUTO = @SUBPRODUTO AND
                            ES.DTMOVIMENTO <= @MOVIMENTO  AND
                            COALESCE(ECL.FLAGESTOQUETERCEIROS,'F') = 'F' AND
                            ( ES.QTDSALDOINICIAL + ES.QTDENTRAESTOQUE + ES.QTDAJUSTEBALANCO ) > 0 AND
                            ( ES.VALSALDOINICIAL + ES.VALENTRAESTOQUE + ES.VALAJUSTEBALANCO ) > 0
                        ) AS ESTOQUE
                    WHERE
                        LINHA = 1 AND
                        QTDATUALESTOQUE > 0
                );

            END IF;

            --
            -- 3-Local de estoque com quantidade em estoque maior que 0
            --
            IF LI_TIPOCUSTO = 3 THEN

                SET LDE_CUSTOMEDIO = (
                    SELECT
                        CASE
                            WHEN(SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) > 0 THEN
                                CASE
                                    WHEN SUM(ESTOQUE.VALSALDOINICIAL) = 0 AND SUM(ESTOQUE.QTDSALDOINICIAL) < 0 THEN
                                        CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                        CAST((SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                                    ELSE
                                        CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                        CAST((SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                                END
                            ELSE
                                CAST(0 AS DECIMAL(15,6))
                        END AS CUSTOMEDIO
                    FROM
                        (
                        SELECT
                            ES.QTDATUALESTOQUE,
                            ES.VALATUALESTOQUE,
                            ES.QTDSALDOINICIAL,
                            ES.QTDENTRAESTOQUE,
                            ES.QTDAJUSTEBALANCO,
                            ES.VALSALDOINICIAL,
                            ES.VALENTRAESTOQUE,
                            ES.VALAJUSTEBALANCO,
                            ROW_NUMBER() OVER( PARTITION BY COALESCE(ECL.IDEMPRESAPROPRIETARIA, ES.IDEMPRESA),
                                                            ES.IDPRODUTO,
                                                            ES.IDSUBPRODUTO,
                                                            ES.IDLOCALESTOQUE
                                                ORDER BY    ES.DTMOVIMENTO DESC ) AS LINHA
                         FROM
                            DBA.ESTOQUE_SINTETICO AS ES
                         JOIN
                            DBA.ESTOQUE_CADASTRO_LOCAL ECL
                                ON ( ES.IDLOCALESTOQUE = ECL.IDLOCALESTOQUE )
                         WHERE
                            LI_TIPOCUSTO = 3 AND
                            COALESCE(ECL.IDEMPRESAPROPRIETARIA, ES.IDEMPRESA) = @EMPRESA AND
                            ES.IDPRODUTO    = @PRODUTO    AND
                            ES.IDSUBPRODUTO = @SUBPRODUTO AND
                            ES.DTMOVIMENTO <= @MOVIMENTO  AND
                            COALESCE(ECL.FLAGESTOQUETERCEIROS,'F') = 'F'
                        ) AS ESTOQUE
                    WHERE
                        LINHA = 1 AND
                        QTDATUALESTOQUE > 0
                );

            END IF;

            --
            -- 4-Considerar o saldo inicial como 0 do local de estoque caso negativo
            --
            IF LI_TIPOCUSTO = 4 THEN
                SET LDE_CUSTOMEDIO = (
                    SELECT
                        CASE
                            WHEN(SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) > 0 THEN
                                    CAST(CAST((SUM(ESTOQUE.VALSALDOINICIAL)+SUM(ESTOQUE.VALENTRAESTOQUE)+SUM(ESTOQUE.VALAJUSTEBALANCO)) AS DECIMAL(15,6))/
                                    CAST((SUM(ESTOQUE.QTDSALDOINICIAL)+SUM(ESTOQUE.QTDENTRAESTOQUE)+SUM(ESTOQUE.QTDAJUSTEBALANCO)) AS DECIMAL(15,6)) AS DECIMAL(15,6))
                            ELSE
                                    CAST(0 AS DECIMAL(15,6))
                        END AS CUSTOMEDIO
                    FROM
                        (
                        SELECT
                            ES.QTDATUALESTOQUE,
                            ES.VALATUALESTOQUE,
                            CASE WHEN ES.VALSALDOINICIAL = 0 AND ES.QTDSALDOINICIAL < 0 THEN 0 ELSE ES.QTDSALDOINICIAL END AS QTDSALDOINICIAL,
                            ES.QTDENTRAESTOQUE,
                            ES.QTDAJUSTEBALANCO,
                            ES.VALSALDOINICIAL,
                            ES.VALENTRAESTOQUE,
                            ES.VALAJUSTEBALANCO,
                            ROW_NUMBER() OVER( PARTITION BY COALESCE(ECL.IDEMPRESAPROPRIETARIA, ES.IDEMPRESA),
                                                            ES.IDPRODUTO,
                                                            ES.IDSUBPRODUTO,
                                                            ES.IDLOCALESTOQUE
                                               ORDER BY     ES.DTMOVIMENTO DESC ) AS LINHA
                         FROM
                            DBA.ESTOQUE_SINTETICO AS ES
                         JOIN
                            DBA.ESTOQUE_CADASTRO_LOCAL ECL
                                ON ( ES.IDLOCALESTOQUE = ECL.IDLOCALESTOQUE )
                         WHERE
                            LI_TIPOCUSTO = 4 AND
                            COALESCE(ECL.IDEMPRESAPROPRIETARIA, ES.IDEMPRESA) = @EMPRESA AND
                            ES.IDPRODUTO    = @PRODUTO    AND
                            ES.IDSUBPRODUTO = @SUBPRODUTO AND
                            ES.DTMOVIMENTO <= @MOVIMENTO  AND
                            COALESCE(ECL.FLAGESTOQUETERCEIROS,'F') = 'F'
                        ) AS ESTOQUE
                    WHERE
                        LINHA = 1 AND
                        QTDATUALESTOQUE > 0
                );

            END IF;

        END IF;
    END IF;

    IF ( COALESCE(LDE_CUSTOMEDIO,0) = 0 ) THEN
        IF ( SELECT COUNT(*) FROM DBA.PRODUTO_GRADE WHERE IDPRODUTO = @PRODUTO AND IDSUBPRODUTO = @SUBPRODUTO AND FLAGTINTA = 'T' ) > 0 THEN
            SET LDE_CUSTOMEDIO = (SELECT CUSTOULTIMACOMPRA FROM PRODUTO_CUSTO WHERE IDPRODUTO = @PRODUTO AND IDSUBPRODUTO = @SUBPRODUTO AND IDEMPRESA = @EMPRESA AND DATE(DTMOVIMENTO) <= @MOVIMENTO ORDER BY DTMOVIMENTO DESC FETCH FIRST 1 ROWS ONLY);
        END IF;
    END IF;

    RETURN COALESCE(LDE_CUSTOMEDIO,0);
END