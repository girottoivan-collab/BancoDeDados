CREATE FUNCTION UF_BUSCACUSTOMEDIOATUAL(
    @Empresa        INTEGER,
    @Produto        INTEGER,
    @SubProduto     INTEGER,
    @LocalEstoque   INTEGER,
    @Movimento      DATE
)
RETURNS NUMERIC(15,6)
LANGUAGE SQL
RETURN
    SELECT
        CASE WHEN SALDO > 0 THEN
            UF_BUSCACUSTOMEDIO( @Empresa, @Produto, @SubProduto, @LocalEstoque, @Movimento )
        ELSE
            CAST(0 AS NUMERIC(15,6))
        END AS CM
    FROM
        (
        SELECT
            (
            SELECT
                QTDATUALESTOQUE
            FROM
                DBA.ESTOQUE_SINTETICO E
            WHERE
                E.IDEMPRESA = @Empresa AND
                E.IDPRODUTO = @Produto AND
                E.IDSUBPRODUTO = @SubProduto AND
                E.idlocalestoque = @LocalEstoque AND
                E.dtmovimento = (
                    SELECT
                        MAX(DTMOVIMENTO)
                    FROM
                        DBA.ESTOQUE_SINTETICO ES
                    WHERE
                        ES.IDEMPRESA = @Empresa AND
                        ES.IDPRODUTO = @Produto AND
                        ES.IDSUBPRODUTO = @SubProduto AND
                        ES.idlocalestoque = @LocalEstoque AND
                        ES.dtmovimento <= @Movimento
                )
            ) AS SALDO
        FROM
            SYSIBM.SYSDUMMY1
        ) TMP