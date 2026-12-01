--
-- Tabela DBA.OPERACAO_INTERNA_CLASSIFICACAO
--
CREATE TABLE DBA.OPERACAO_INTERNA_CLASSIFICACAO (
    IDOPERACAO          INTEGER     NOT NULL,
    TIPOENTRADASAIDA    CHAR(1)     NOT NULL DEFAULT 'E',
    TIPOCOI             VARCHAR(20) NOT NULL
)
~

ALTER TABLE DBA.OPERACAO_INTERNA_CLASSIFICACAO
    ADD CONSTRAINT PK__DBA__OPEINTCLA
    PRIMARY KEY (IDOPERACAO)
~

CREATE INDEX DBA.IE__OPEINTCLA__TIPOENTRADASAIDA
    ON DBA.OPERACAO_INTERNA_CLASSIFICACAO( TIPOENTRADASAIDA )
~

CREATE INDEX DBA.IE__OPEINTCLA__TIPOCOI
    ON DBA.OPERACAO_INTERNA_CLASSIFICACAO( TIPOCOI )
~

ALTER TABLE DBA.OPERACAO_INTERNA_CLASSIFICACAO
    DROP CONSTRAINT CK__DBA__OPEINTCLA__TIPOCOI__TIPOENTRADASAIDA
~

ALTER TABLE DBA.OPERACAO_INTERNA_CLASSIFICACAO
    ADD CONSTRAINT CK__DBA__OPEINTCLA__TIPOCOI__TIPOENTRADASAIDA
    CHECK( 
        (TIPOENTRADASAIDA='E' AND (IDOPERACAO < 1000 OR IDOPERACAO=2000) AND 
            TIPOCOI IN (
                'COMPRA',
                'DEVOLUCAO',
                'BONIFICACAO',
                'TRANSFERENCIA',
                'AVULSO',
                'BALANCO'
            )
        )
        OR
        (TIPOENTRADASAIDA='S' AND IDOPERACAO > 1000 AND
            TIPOCOI IN (
                'VENDA',
                'DEVOLUCAO',
                'BONIFICACAO',
                'TRANSFERENCIA',
                'AVULSO',
                'DESAGREGACAO',
                'PERDA',
                'QUEBRA'
            )
        )
        OR
        TIPOCOI IN ('OUTROS')
    )
~

ALTER TABLE DBA.OPERACAO_INTERNA_CLASSIFICACAO
    ADD CONSTRAINT FK__DBA__OPEINTCLA__OPEINT__IDOPERACAO
    FOREIGN KEY (IDOPERACAO)
    REFERENCES DBA.OPERACAO_INTERNA (IDOPERACAO)
~


--
-- View DBA.OPERACAO_INTERNA_CLASSIFICACAO_VIEW
--
CREATE OR REPLACE VIEW DBA.OPERACAO_INTERNA_CLASSIFICACAO_VIEW AS
SELECT
    COI.IDOPERACAO,
    COI.TIPOENTRADASAIDA,
    COI.TIPOCOI,
    OPE.TIPOCATEGORIA,
    OPE.TIPOITEMCATEGORIA,
    OPE.TIPOMOVIMENTO,
    
    CASE WHEN COI.TIPOENTRADASAIDA='E' AND COI.TIPOCOI='COMPRA'         THEN 'T' ELSE 'F' END AS FLAGCOMPRA,
    CASE WHEN COI.TIPOENTRADASAIDA='S' AND COI.TIPOCOI='DEVOLUCAO'      THEN 'T' ELSE 'F' END AS FLAGDEVOLUCAOCOMPRA,
    CASE WHEN COI.TIPOENTRADASAIDA='E' AND COI.TIPOCOI='BONIFICACAO'    THEN 'T' ELSE 'F' END AS FLAGBONIFICACAOENTRADA,
    CASE WHEN COI.TIPOENTRADASAIDA='S' AND COI.TIPOCOI='BONIFICACAO'    THEN 'T' ELSE 'F' END AS FLAGBONIFICACAOSAIDA,
    CASE WHEN COI.TIPOENTRADASAIDA='E' AND COI.TIPOCOI='TRANSFERENCIA'  THEN 'T' ELSE 'F' END AS FLAGTRANSFERENCIAENTRADA,
    CASE WHEN COI.TIPOENTRADASAIDA='S' AND COI.TIPOCOI='TRANSFERENCIA'  THEN 'T' ELSE 'F' END AS FLAGTRANSFERENCIASAIDA,
    CASE WHEN COI.TIPOENTRADASAIDA='S' AND COI.TIPOCOI='VENDA'          THEN 'T' ELSE 'F' END AS FLAGVENDA,
    CASE WHEN COI.TIPOENTRADASAIDA='E' AND COI.TIPOCOI='DEVOLUCAO'      THEN 'T' ELSE 'F' END AS FLAGDEVOLUCAOVENDA,
    CASE WHEN COI.TIPOENTRADASAIDA='E' AND COI.TIPOCOI='AVULSO'         THEN 'T' ELSE 'F' END AS FLAGENTRADAAVULSA,
    CASE WHEN COI.TIPOENTRADASAIDA='S' AND COI.TIPOCOI='AVULSO'         THEN 'T' ELSE 'F' END AS FLAGSAIDAAVULSA,
    CASE WHEN COI.TIPOENTRADASAIDA='S' AND COI.TIPOCOI='QUEBRA'         THEN 'T' ELSE 'F' END AS FLAGQUEBRA,
    CASE WHEN COI.TIPOENTRADASAIDA='S' AND COI.TIPOCOI='PERDA'          THEN 'T' ELSE 'F' END AS FLAGPERDA,
    CASE WHEN COI.TIPOENTRADASAIDA='E' AND COI.TIPOCOI='BALANCO'        THEN 'T' ELSE 'F' END AS FLAGBALANCO,
    CASE WHEN COI.TIPOENTRADASAIDA='S' AND COI.TIPOCOI='DESAGREGACAO'   THEN 'T' ELSE 'F' END AS FLAGDESAGREGACAO
    
FROM
    DBA.OPERACAO_INTERNA AS OPE
    
    JOIN
    DBA.OPERACAO_INTERNA_CLASSIFICACAO AS COI
        ON  COI.IDOPERACAO = OPE.IDOPERACAO
~


--
-- Procedure DBA.SP_PROCESSA_SALDO
--
CREATE OR REPLACE PROCEDURE DBA.SP_PROCESSA_SALDO (
    IN LI_IDEMPRESA             INTEGER,
    IN LI_IDEMPRESANOTA         INTEGER,
    IN LI_IDPLANILHA            INTEGER,
    IN LI_NUMSEQUENCIA          INTEGER,
    IN LI_IDPRODUTO             INTEGER,
    IN LI_IDSUBPRODUTO          INTEGER,
    IN LI_IDLOCALESTOQUE        INTEGER,
    IN LD_DTMOVIMENTO           DATE,
    IN LDE_QTDPRODUTO           DECIMAL(12, 3),
    IN LDE_VALTOTLIQUIDO        DECIMAL(15, 6),
    IN LS_TIPOCATEGORIA         CHAR(1),
    IN LS_FLAGMOVCONTABIL       CHAR(1),
    IN LS_FLAGMOVSALDOPRO       CHAR(1),
    IN LS_FLAGCALCULOGIRO       CHAR(1),
    IN LDE_VALFRETECONHEC       DECIMAL(15, 2),
    IN LDE_VALICMS              DECIMAL(15, 2),
    IN LI_IDOPERACAO            INTEGER,
    IN LS_FLAGMOVCUSMEDIO       CHAR(1),
    IN LDE_VALPIS               DECIMAL(15, 6),
    IN LDE_VALCOFINS            DECIMAL(15, 6),
    IN LDE_VALSFRONTEIRA        DECIMAL(15, 6),
    IN LDE_VALGINTEGRAL         DECIMAL(15, 6),
    IN LS_TIPOITEMCATEGORIA     VARCHAR(3),
    IN LS_IDLOTE                CHAR(30),
    IN LDE_VALTAXASDIVERSAS     DECIMAL(15, 6),
    IN LDE_VALDIFSUBSTAJUSTADO  DECIMAL(15, 6),
    IN LDE_VALBONIFICACAO       DECIMAL(15, 6),
    IN LS_FLAGPROMOCAO          CHAR(1),
    IN LI_IDSITTRIB             INTEGER,
    IN LDE_SUFRAMA              DECIMAL(15, 6))
    NO EXTERNAL ACTION
    MODIFIES SQL DATA
BEGIN ATOMIC
DECLARE LD_DATA                   DATE;
DECLARE LDE_NEWQTDSALDOINICIAL    DECIMAL(12,3);
DECLARE LDE_QTDATUALESTOQUE       DECIMAL(12,3);
DECLARE LDE_NEWQTDATUALESTOQUE    DECIMAL(12,3);
DECLARE LDE_NEWVALSALDOINICIAL    DECIMAL(15,6);
DECLARE LDE_VALCUSTOMEDIO         DECIMAL(15,6);
DECLARE LDE_VALCUSTOMEDIOBRUTO    DECIMAL(15,6); --//#130271
DECLARE LDE_VALATUALESTOQUE       DECIMAL(15,6);
DECLARE LDE_NEWVALATUALESTOQUE    DECIMAL(15,6);
DECLARE LDE_QTDSAIDAESTOQUE       DECIMAL(12,3);
DECLARE LDE_QTDENTRAESTOQUE       DECIMAL(12,3);
DECLARE LDE_VALSAIDAESTOQUE       DECIMAL(15,6);
DECLARE LDE_VALENTRAESTOQUE       DECIMAL(15,6);
DECLARE LDE_VALENTRAESTOQUEBRUTO  DECIMAL(15,6); --//#130271
DECLARE LDE_VALAJUSTEBALANCO      DECIMAL(15,6);
DECLARE LDE_QTDAJUSTEBALANCO      DECIMAL(12,3);
DECLARE LDE_VALCUSTOMEDIOANTERIOR DECIMAL(15,6);
DECLARE LI_ATEND                  INTEGER DEFAULT 0;
DECLARE LI_RETCODE                INTEGER DEFAULT 0;
DECLARE LDE_NEWQTDATUALESTLOTE    DECIMAL(12,3);
DECLARE LDE_NEWQTDSALDOINILOTE    DECIMAL(12,3);
DECLARE LDE_QTDSALDOINILOTE       DECIMAL(12,3);
DECLARE LDE_QTDAJUSTEBALLOTE      DECIMAL(12,3);
DECLARE LDE_QTDENTRAESTOQUELOTE   DECIMAL(12,3);
DECLARE LDE_QTDCOMPRA             DECIMAL(12,3);
DECLARE LDE_QTDCOMPRA_ANT         DECIMAL(12,3);
DECLARE LDE_QTDESTOQUEATUAL       DECIMAL(12,3);
DECLARE LD_ULTVENDA               DATE;
DECLARE LD_ULTCOMPRA              DATE;
DECLARE LD_ULTVENDA_ANT           DATE;
DECLARE LD_ULTCOMPRA_ANT          DATE;
DECLARE LD_LASTESTOQUE            DATE;
DECLARE LDE_QTDGIROSUGESTCOMPRA   DECIMAL(12,3);
DECLARE LDE_DIASESTOQUE           DECIMAL(18,6);
DECLARE LS_CUSTOMEDIOBONIFICACAO  CHAR(1);
DECLARE LS_FLAGCALCULACMV         CHAR(1);
DECLARE LS_FLAGGERARREENTREGA     CHAR(1);
DECLARE LS_FLAGESTORNONFE         CHAR(1);
DECLARE LS_NAOGERACUSTOMEDIOBONIF CHAR(1);
DECLARE LS_ATUALIZACUSTO          CHAR(1);
DECLARE LD_DTMOVIMENTOOP3000      DATE;
DECLARE LS_TIPOMOVIMENTO          CHAR(1);
DECLARE LDE_VALOLDCUSTOMEDIO      DECIMAL(15,6);
DECLARE LDE_VALOLDCUSTOMEDIOBRUTO DECIMAL(15,6); --//#130271
DECLARE LDE_VALTAXASUFRAMA        DECIMAL(15, 6);
DECLARE LS_NATUREZACOI            CHAR(1);
DECLARE LS_FLAGVENDAANTECIPADA    CHAR(1);

-- VARIAVEIS DE CONTROLE
DECLARE LB_COMPRA               BOOLEAN;
DECLARE LB_DEVCOMPRA            BOOLEAN;
DECLARE LB_VENDA                BOOLEAN;
DECLARE LB_VENDAPROM            BOOLEAN;
DECLARE LB_DEVVENDA             BOOLEAN;
DECLARE LB_TRANSFENTRADA        BOOLEAN;
DECLARE LB_TRANSFSAIDA          BOOLEAN;
DECLARE LB_BONIFICACAO          BOOLEAN;

DECLARE LC_COMPRA               CHAR(1);
DECLARE LC_DEVCOMPRA            CHAR(1);
DECLARE LC_VENDA                CHAR(1);
DECLARE LC_VENDAPROM            CHAR(1);
DECLARE LC_DEVVENDA             CHAR(1);
DECLARE LC_TRANSFENTRADA        CHAR(1);
DECLARE LC_TRANSFSAIDA          CHAR(1);
DECLARE LC_BONIFICACAO          CHAR(1);
--

DECLARE CURSORLOTE CURSOR FOR
    SELECT
        QTDATUALESTOQUE,
        QTDSAIDAESTOQUE,
        QTDENTRAESTOQUE,
        QTDAJUSTEBALANCO,
        DTMOVIMENTO
    FROM
        DBA.ESTOQUE_SINTETICO_LOTE
    WHERE
            IDEMPRESA       = LI_IDEMPRESA AND
            IDLOTE          = LS_IDLOTE AND
            IDPRODUTO       = LI_IDPRODUTO AND
            IDSUBPRODUTO    = LI_IDSUBPRODUTO AND
            IDLOCALESTOQUE  = LI_IDLOCALESTOQUE AND
            DTMOVIMENTO    >= LD_DTMOVIMENTO
    ORDER BY
        DTMOVIMENTO ASC;
DECLARE CURSORSALDO CURSOR FOR
    SELECT
        QTDATUALESTOQUE,
        VALATUALESTOQUE,
        QTDSAIDAESTOQUE,
        QTDENTRAESTOQUE,
        VALSAIDAESTOQUE,
        VALENTRAESTOQUE,
        VALENTRAESTOQUEBRUTO,
        QTDAJUSTEBALANCO,
        VALAJUSTEBALANCO,
        DTMOVIMENTO
    FROM
        DBA.ESTOQUE_SINTETICO
    WHERE
            IDEMPRESA       = LI_IDEMPRESA AND
            IDPRODUTO       = LI_IDPRODUTO AND
            IDSUBPRODUTO    = LI_IDSUBPRODUTO AND
            IDLOCALESTOQUE  = LI_IDLOCALESTOQUE AND
            DTMOVIMENTO    >= LD_DTMOVIMENTO
    ORDER BY
        DTMOVIMENTO ASC;
DECLARE CONTINUE HANDLER FOR SQLSTATE '02000' SET LI_ATEND   = 1;
DECLARE CONTINUE HANDLER FOR SQLSTATE '23505' SET LI_RETCODE = 0;
/*#168616*/
IF LDE_VALGINTEGRAL < 0 THEN
    SET LDE_VALGINTEGRAL = LDE_VALGINTEGRAL * ABS(LDE_QTDPRODUTO);
ELSE
    SET LDE_VALGINTEGRAL = LDE_VALGINTEGRAL * LDE_QTDPRODUTO;
END IF;
/*#178674*/
IF LDE_VALBONIFICACAO < 0 THEN
    SET LDE_VALBONIFICACAO = LDE_VALBONIFICACAO * ABS(LDE_QTDPRODUTO);
ELSE
    SET LDE_VALBONIFICACAO = LDE_VALBONIFICACAO * LDE_QTDPRODUTO;
END IF;
SET LS_CUSTOMEDIOBONIFICACAO = 'F';
/*#100031*/
SET (LS_FLAGESTORNONFE,LS_FLAGCALCULACMV,LS_TIPOMOVIMENTO) = (SELECT FLAGESTORNONFE,FLAGCALCULACMV,TIPOMOVIMENTO
                                                              FROM   DBA.OPERACAO_INTERNA
                                                              WHERE  IDOPERACAO = LI_IDOPERACAO);

-- BUSCA TIPOS DO COI
SELECT
    FLAGCOMPRA,
    FLAGDEVOLUCAOCOMPRA,
    FLAGVENDA,
    FLAGDEVOLUCAOVENDA,
    FLAGTRANSFERENCIAENTRADA,
    FLAGTRANSFERENCIASAIDA,
    CASE WHEN ((FLAGBONIFICACAOENTRADA='T' OR FLAGBONIFICACAOSAIDA='T') AND LDE_VALBONIFICACAO > 0) THEN
        'T' ELSE 'F' END AS FLAGBONIFICACAO
INTO
    LC_COMPRA        ,
    LC_DEVCOMPRA     ,
    LC_VENDA         ,
    LC_DEVVENDA      ,
    LC_TRANSFENTRADA ,
    LC_TRANSFSAIDA   ,
    LC_BONIFICACAO
FROM
    DBA.OPERACAO_INTERNA_CLASSIFICACAO_VIEW AS V
WHERE
    IDOPERACAO = LI_IDOPERACAO
;

-- Necessario para v10.5 ou inferior. A partir da v11.1
-- eh possivel usar tipos BOOLEAN nativos no SELECT INTO.
SET LB_COMPRA = (LC_COMPRA='T');
SET LB_DEVCOMPRA = (LC_DEVCOMPRA='T');
SET LB_VENDA=(LC_VENDA='T');
SET LB_DEVVENDA=(LC_DEVVENDA='T');
SET LB_TRANSFENTRADA=(LC_TRANSFENTRADA='T');
SET LB_TRANSFSAIDA=(LC_TRANSFSAIDA='T');
SET LB_BONIFICACAO=(LC_BONIFICACAO='T');

-- Teste especifico de venda antecipada
-- Nao existe forma de configurar na tabela DBA.OPERACAO_INTERNA_CLASSIFICACAO pois eh um flag
-- 
IF ((LS_TIPOCATEGORIA = 'A' OR (LS_TIPOITEMCATEGORIA='B2' AND LS_FLAGVENDAANTECIPADA = 'F')) AND LI_IDOPERACAO NOT IN (1090,3001)) THEN
    SET LB_VENDA = TRUE;
END IF;

SET LB_VENDAPROM = (LS_FLAGPROMOCAO='T' AND LB_VENDA=TRUE);
--

-- BONIFICACOES
IF LS_TIPOITEMCATEGORIA = 'H3' THEN
    SELECT
        FLAGNAOGERARCUSTOMEDIOBONIF,
        FLAGATUALIZACUSTO
    INTO
        LS_NAOGERACUSTOMEDIOBONIF,
        LS_ATUALIZACUSTO
    FROM
        DBA.OPERACAO_INTERNA
    WHERE
            IDOPERACAO = LI_IDOPERACAO;

    IF COALESCE(LS_NAOGERACUSTOMEDIOBONIF,'F') = 'T' THEN
        IF COALESCE(LS_ATUALIZACUSTO, 'F') = 'F' THEN
            SET LS_CUSTOMEDIOBONIFICACAO = 'T';
        END IF;
    END IF;
END IF;

SET LS_NATUREZACOI = UF_GETNATUREZACOI(LI_IDOPERACAO, LS_TIPOCATEGORIA);
SET LS_FLAGVENDAANTECIPADA = (SELECT FLAGVENDAANTECIPADA FROM DBA.NOTAS WHERE IDEMPRESA = LI_IDEMPRESA AND IDPLANILHA = LI_IDPLANILHA);
IF COALESCE(LI_IDLOCALESTOQUE,0) > 0 THEN
    SET LD_LASTESTOQUE            = LD_DTMOVIMENTO;
    SET LDE_NEWQTDSALDOINICIAL    =0;
    SET LDE_QTDATUALESTOQUE       =0;
    SET LDE_NEWQTDATUALESTOQUE    =0;
    SET LDE_NEWVALSALDOINICIAL    =0;
    SET LDE_VALATUALESTOQUE       =0;
    SET LDE_NEWVALATUALESTOQUE    =0;
    SET LDE_QTDSAIDAESTOQUE       =0;
    SET LDE_QTDENTRAESTOQUE       =0;
    SET LDE_VALSAIDAESTOQUE       =0;
    SET LDE_VALENTRAESTOQUE       =0;
    SET LDE_VALCUSTOMEDIO         =0;
    SET LDE_VALCUSTOMEDIOANTERIOR =0;
    SET LD_DATA                   = LD_DTMOVIMENTO;
    SET LDE_QTDAJUSTEBALANCO      =0;
    SET LDE_QTDAJUSTEBALLOTE      =0;
    SET LDE_QTDENTRAESTOQUELOTE   =0;
    SET LDE_NEWQTDSALDOINILOTE    =0;
    SET LDE_QTDESTOQUEATUAL       =0;
    SET LDE_QTDSALDOINILOTE       =0;
    SET LDE_VALOLDCUSTOMEDIO      =0;
    SET LDE_VALOLDCUSTOMEDIOBRUTO =0;
    CALL DBA.SP_INSERE_ESTOQUE_SINTETICO(LI_IDEMPRESA, LI_IDPRODUTO, LI_IDSUBPRODUTO, LI_IDLOCALESTOQUE, LD_DTMOVIMENTO);
    SELECT
        QTDATUALESTOQUE,
        QTDENTRAESTOQUE,
        QTDAJUSTEBALANCO,
        VALATUALESTOQUE,
        VALENTRAESTOQUE,
        VALAJUSTEBALANCO,
        VALCUSTOMEDIO,
        CASE WHEN VALCUSTOMEDIOBRUTO <= 0 AND VALCUSTOMEDIO > 0 THEN
                 VALCUSTOMEDIO
             ELSE
                 VALCUSTOMEDIOBRUTO
            END AS VALCUSTOMEDIOBRUTO
    INTO
        LDE_NEWQTDSALDOINICIAL,
        LDE_QTDENTRAESTOQUE,
        LDE_QTDAJUSTEBALANCO,
        LDE_NEWVALSALDOINICIAL,
        LDE_VALENTRAESTOQUE,
        LDE_VALAJUSTEBALANCO,
        LDE_VALOLDCUSTOMEDIO,
        LDE_VALOLDCUSTOMEDIOBRUTO
    FROM
        DBA.ESTOQUE_SINTETICO EST_SIN
    WHERE
            EST_SIN.IDEMPRESA      = LI_IDEMPRESA      AND
            EST_SIN.IDPRODUTO      = LI_IDPRODUTO      AND
            EST_SIN.IDSUBPRODUTO   = LI_IDSUBPRODUTO   AND
            EST_SIN.IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
            EST_SIN.DTMOVIMENTO    = (
            SELECT
                MAX(EST.DTMOVIMENTO)
            FROM
                DBA.ESTOQUE_SINTETICO EST
            WHERE
                    EST.IDEMPRESA      = LI_IDEMPRESA      AND
                    EST.IDPRODUTO      = LI_IDPRODUTO      AND
                    EST.IDSUBPRODUTO   = LI_IDSUBPRODUTO   AND
                    EST.IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                    EST.DTMOVIMENTO    < LD_DTMOVIMENTO
        );
    IF(
              (
                  SELECT
                      COUNT(IDSUBPRODUTO)
                  FROM
                      DBA.ESTOQUE_SINTETICO_LOTE EST
                  WHERE
                          EST.IDEMPRESA      = LI_IDEMPRESA      AND
                          EST.IDPRODUTO      = LI_IDPRODUTO      AND
                          EST.IDSUBPRODUTO   = LI_IDSUBPRODUTO   AND
                          EST.IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                          EST.IDLOTE         = LS_IDLOTE         AND
                          EST.DTMOVIMENTO    = LD_DTMOVIMENTO
              ) = 0) AND COALESCE(LS_IDLOTE,'') <> '' THEN
        INSERT INTO DBA.ESTOQUE_SINTETICO_LOTE(
            IDLOTE,
            IDEMPRESA,
            IDPRODUTO,
            IDSUBPRODUTO,
            IDLOCALESTOQUE,
            DTMOVIMENTO,
            QTDENTRAESTOQUE,
            QTDSAIDAESTOQUE,
            QTDATUALESTOQUE,
            QTDSALDOINICIAL,
            QTDCOMPRA,
            QTDDEVCOMPRA,
            QTDVENDA,
            QTDDEVVENDA,
            QTDAJUSTEBALANCO
        ) VALUES (
                     LS_IDLOTE,
                     LI_IDEMPRESA,
                     LI_IDPRODUTO,
                     LI_IDSUBPRODUTO,
                     LI_IDLOCALESTOQUE,
                     LD_DTMOVIMENTO,
                     0,0,0,0,0,0,0,0,0
                 );
    END IF;
    /*#Della 126671 - Coi 3000*/
    if (COALESCE(LS_IDLOTE,'') <> '') then
        SELECT
            QTDATUALESTOQUE,
            QTDENTRAESTOQUE,
            QTDAJUSTEBALANCO,
            QTDSALDOINICIAL
        INTO
            LDE_NEWQTDSALDOINILOTE,
            LDE_QTDENTRAESTOQUELOTE,
            LDE_QTDAJUSTEBALLOTE,
            LDE_QTDSALDOINILOTE
        FROM
            DBA.ESTOQUE_SINTETICO_LOTE EST_LOTE
        WHERE
                EST_LOTE.IDEMPRESA      = LI_IDEMPRESA      AND
                EST_LOTE.IDPRODUTO      = LI_IDPRODUTO      AND
                EST_LOTE.IDSUBPRODUTO   = LI_IDSUBPRODUTO   AND
                EST_LOTE.IDLOTE         = LS_IDLOTE         AND
                EST_LOTE.IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                EST_LOTE.DTMOVIMENTO    = (
                SELECT
                    MAX(EST.DTMOVIMENTO)
                FROM
                    DBA.ESTOQUE_SINTETICO_LOTE EST
                WHERE
                        EST.IDEMPRESA      = LI_IDEMPRESA      AND
                        EST.IDPRODUTO      = LI_IDPRODUTO      AND
                        EST.IDSUBPRODUTO   = LI_IDSUBPRODUTO   AND
                        EST.IDLOTE         = LS_IDLOTE         AND
                        EST.IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                        EST.DTMOVIMENTO    < LD_DTMOVIMENTO
            );
    end if;
    IF LS_FLAGMOVSALDOPRO = 'F' THEN
        -- Somente COI's com tipo item categoria P1, D11, H8
        UPDATE
            DBA.ESTOQUE_SINTETICO
        SET
            QTDATUALESTOQUE = (CASE WHEN ((LI_IDOPERACAO = 3000 OR LS_TIPOITEMCATEGORIA IN ('D11', 'A5', 'A7')) AND QTDATUALESTOQUE = 0 AND QTDSALDOINICIAL = 0 AND QTDSAIDAESTOQUE = 0 AND QTDENTRAESTOQUE = 0) THEN
                                        COALESCE(LDE_NEWQTDSALDOINICIAL,0)
                                    ELSE
                                        QTDATUALESTOQUE
                END
                ),
            QTDSALDOINICIAL = (CASE WHEN ((LI_IDOPERACAO = 3000 OR LS_TIPOITEMCATEGORIA IN ('D11', 'A5', 'A7')) AND QTDATUALESTOQUE = 0 AND QTDSALDOINICIAL = 0 AND QTDSAIDAESTOQUE = 0 AND QTDENTRAESTOQUE = 0) THEN
                                        COALESCE(LDE_NEWQTDSALDOINICIAL,0)
                                    ELSE
                                        QTDSALDOINICIAL
                END
                ),
            VALSALDOINICIAL = (CASE WHEN ((LI_IDOPERACAO = 3000 OR LS_TIPOITEMCATEGORIA IN ('D11', 'A5', 'A7')) AND VALSALDOINICIAL = 0 AND VALATUALESTOQUE = 0 AND VALSAIDAESTOQUE = 0 AND VALENTRAESTOQUE = 0) THEN
                                        COALESCE(LDE_NEWVALSALDOINICIAL,0)
                                    ELSE
                                        VALSALDOINICIAL
                END
                ),
            VALATUALESTOQUE = (CASE WHEN ((LI_IDOPERACAO = 3000 OR LS_TIPOITEMCATEGORIA IN ('D11', 'A5', 'A7')) AND VALSALDOINICIAL = 0 AND VALATUALESTOQUE = 0 AND VALSAIDAESTOQUE = 0 AND VALENTRAESTOQUE = 0) THEN
                                        COALESCE(LDE_NEWVALSALDOINICIAL,0)
                                    ELSE
                                        VALATUALESTOQUE
                END
                ),
            VALCUSTOMEDIO   = (CASE WHEN ((LI_IDOPERACAO = 3000 OR LS_TIPOITEMCATEGORIA IN ('D11', 'A5', 'A7')) AND VALSALDOINICIAL = 0 AND VALATUALESTOQUE = 0 AND VALSAIDAESTOQUE = 0 AND VALENTRAESTOQUE = 0) THEN
                                        COALESCE(LDE_VALOLDCUSTOMEDIO,0)
                                    ELSE
                                        VALCUSTOMEDIO
                END
                ),
            VALCUSTOMEDIOBRUTO = (CASE WHEN ((LI_IDOPERACAO = 3000 OR LS_TIPOITEMCATEGORIA IN ('D11', 'A5', 'A7')) AND VALSALDOINICIAL = 0 AND VALATUALESTOQUE = 0 AND VALSAIDAESTOQUE = 0 AND VALENTRAESTOQUEBRUTO = 0) THEN
                                           COALESCE(LDE_VALOLDCUSTOMEDIOBRUTO,0)
                                       ELSE
                                           VALCUSTOMEDIOBRUTO
                END
                ),
            QTDVENDAPROM = (
                /*CASE WHEN LS_FLAGPROMOCAO = 'T' THEN*/
                CASE WHEN LB_VENDAPROM=TRUE THEN
                    QTDVENDAPROM + LDE_QTDPRODUTO
                ELSE
                    QTDVENDAPROM
                END
                ),
            QTDGIRO = (
                CASE WHEN LS_FLAGCALCULOGIRO = 'T' THEN
                         CASE WHEN LS_TIPOITEMCATEGORIA = 'D11' THEN
                                      QTDGIRO+(LDE_QTDPRODUTO*-1)
                              ELSE
                                      QTDGIRO+LDE_QTDPRODUTO
                             END
                     ELSE
                         QTDGIRO
                    END
                ),
            QTDVENDA = (
                /*CASE WHEN LS_TIPOITEMCATEGORIA NOT IN ('A11','A14','D11') THEN*/
                CASE WHEN LB_VENDA=TRUE THEN
                    COALESCE(QTDVENDA,0)+LDE_QTDPRODUTO
                ELSE
                    COALESCE(QTDVENDA,0)
                END
                ),
            QTDDEVVENDA = (
                /*CASE WHEN LS_TIPOITEMCATEGORIA = 'D11' THEN*/
                CASE WHEN LB_DEVVENDA=TRUE THEN
                    COALESCE(QTDDEVVENDA,0)+LDE_QTDPRODUTO
                ELSE
                    COALESCE(QTDDEVVENDA,0)
                END
                ),
            VALVENDA = (
                /*CASE WHEN LI_IDOPERACAO = 3000 OR LS_TIPOITEMCATEGORIA IN ('A5', 'A7') THEN*/
                CASE WHEN LB_VENDA=TRUE THEN
                    VALVENDA+LDE_VALTOTLIQUIDO
                ELSE
                    VALVENDA
                END
                ),
            VALDEVVENDA = (
                /* CASE WHEN LS_TIPOITEMCATEGORIA = 'D11' THEN */
                CASE WHEN LS_TIPOITEMCATEGORIA = 'D11' THEN
                    COALESCE(VALDEVVENDA,0)+LDE_VALTOTLIQUIDO
                ELSE
                    COALESCE(VALDEVVENDA,0)
                END
                )
        WHERE
                IDEMPRESA      = LI_IDEMPRESA AND
                IDPRODUTO      = LI_IDPRODUTO AND
                IDSUBPRODUTO   = LI_IDSUBPRODUTO AND
                IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                DTMOVIMENTO    = LD_DTMOVIMENTO;
                
        IF COALESCE(LS_IDLOTE,'') <> '' AND LS_TIPOITEMCATEGORIA IN ('A5', 'A7') THEN
            UPDATE
                DBA.ESTOQUE_SINTETICO_LOTE
            SET
                QTDVENDA = COALESCE(QTDVENDA,0)+LDE_QTDPRODUTO,
                QTDATUALESTOQUE =   (CASE WHEN (QTDATUALESTOQUE = 0 AND QTDSALDOINICIAL = 0 AND QTDSAIDAESTOQUE = 0 AND QTDENTRAESTOQUE = 0) THEN
                                              COALESCE(LDE_NEWQTDSALDOINILOTE, 0)
                                          ELSE
                                              QTDATUALESTOQUE
                    END
                    ),
                QTDSALDOINICIAL =   (CASE WHEN (QTDATUALESTOQUE = 0 AND QTDSALDOINICIAL = 0 AND QTDSAIDAESTOQUE = 0 AND QTDENTRAESTOQUE = 0) THEN
                                              COALESCE(LDE_NEWQTDSALDOINILOTE, 0)
                                          ELSE
                                              QTDSALDOINICIAL
                    END
                    )
            WHERE
                    ESTOQUE_SINTETICO_LOTE.IDEMPRESA      = LI_IDEMPRESA AND
                    ESTOQUE_SINTETICO_LOTE.IDPRODUTO      = LI_IDPRODUTO AND
                    ESTOQUE_SINTETICO_LOTE.IDSUBPRODUTO   = LI_IDSUBPRODUTO AND
                    ESTOQUE_SINTETICO_LOTE.IDLOTE         = LS_IDLOTE AND
                    ESTOQUE_SINTETICO_LOTE.IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                    ESTOQUE_SINTETICO_LOTE.DTMOVIMENTO    = LD_DTMOVIMENTO;
        END IF;
        IF LI_IDOPERACAO = 3000 OR LS_TIPOITEMCATEGORIA = 'D11' THEN
            /* #171219 */
            SELECT
                MAX(DTMOVIMENTO)
            INTO
                LD_DTMOVIMENTOOP3000
            FROM
                DBA.ESTOQUE_SINTETICO
            WHERE
                    IDEMPRESA      = LI_IDEMPRESA AND
                    IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                    IDPRODUTO      = LI_IDPRODUTO AND
                    IDSUBPRODUTO   = LI_IDSUBPRODUTO;
            /* #177971 */
            SELECT
                QTDULTIMACOMPRA,
                DTULTIMACOMPRA,
                DTULTIMAVENDA
            INTO
                LDE_QTDCOMPRA_ANT,
                LD_ULTCOMPRA_ANT,
                LD_ULTVENDA_ANT
            FROM
                DBA.ANALISE_COMPRA_DADOS_SUGESTAO_ATUAL
            WHERE
                    IDEMPRESA    = LI_IDEMPRESA AND
                    IDPRODUTO    = LI_IDPRODUTO AND
                    IDSUBPRODUTO = LI_IDSUBPRODUTO;
            SET LDE_QTDCOMPRA = COALESCE(LDE_QTDCOMPRA_ANT,0);
            SET LD_ULTCOMPRA  = LD_ULTCOMPRA_ANT;
            
            IF COALESCE( LD_ULTVENDA_ANT, '1900-01-01' ) <= LD_DTMOVIMENTO THEN
                --SET LD_ULTVENDA = LD_DTMOVIMENTO;
                SELECT
                    MAX(E.DTMOVIMENTO)
                INTO
                    LD_ULTVENDA
                FROM
                    DBA.ESTOQUE_SINTETICO AS E
                WHERE
                    IDEMPRESA      = LI_IDEMPRESA AND
                    IDPRODUTO      = LI_IDPRODUTO AND
                    IDSUBPRODUTO   = LI_IDSUBPRODUTO
                ;
            ELSE
                SET LD_ULTVENDA = LD_ULTVENDA_ANT;
            END IF;
            
            DELETE FROM
                DBA.ESTOQUE_SALDO_ATUAL
            WHERE
                IDEMPRESA      = LI_IDEMPRESA AND
                IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                IDPRODUTO      = LI_IDPRODUTO AND
                IDSUBPRODUTO   = LI_IDSUBPRODUTO;
            INSERT INTO
                DBA.ESTOQUE_SALDO_ATUAL (
                IDPRODUTO,
                IDSUBPRODUTO,
                IDLOCALESTOQUE,
                IDEMPRESA,
                DTMOVIMENTO,
                QTDATUALESTOQUE,
                QTDSALDOINICIAL,
                QTDSAIDAESTOQUE,
                QTDENTRAESTOQUE,
                QTDCOMPRA,
                QTDVENDA,
                QTDDEVCOMPRA,
                QTDDEVVENDA,
                VALATUALESTOQUE,
                QTDGIRO,
                VALSALDOINICIAL,
                VALSAIDAESTOQUE,
                VALENTRAESTOQUE,
                VALCOMPRA,
                VALVENDA,
                VALDEVCOMPRA,
                VALDEVVENDA,
                VALICMSDEVCOMPRA,
                QTDAJUSTEBALANCO,
                VALAJUSTEBALANCO,
                DTULTIMACOMPRA,
                DTULTIMAVENDA,
                VALCUSTOMEDIO,
                DTALTERACAO
            )
            SELECT
                IDPRODUTO,
                IDSUBPRODUTO,
                IDLOCALESTOQUE,
                IDEMPRESA,
                DTMOVIMENTO,
                QTDATUALESTOQUE,
                QTDSALDOINICIAL,
                QTDSAIDAESTOQUE,
                QTDENTRAESTOQUE,
                QTDCOMPRA,
                QTDVENDA,
                QTDDEVCOMPRA,
                QTDDEVVENDA,
                VALATUALESTOQUE,
                QTDGIRO,
                VALSALDOINICIAL,
                VALSAIDAESTOQUE,
                VALENTRAESTOQUE,
                VALCOMPRA,
                VALVENDA,
                VALDEVCOMPRA,
                VALDEVVENDA,
                VALICMSDEVCOMPRA,
                QTDAJUSTEBALANCO,
                VALAJUSTEBALANCO,
                LD_ULTCOMPRA,
                LD_ULTVENDA,
                VALCUSTOMEDIO,
                CURRENT TIMESTAMP
            FROM
                DBA.ESTOQUE_SINTETICO ES
            WHERE
                IDEMPRESA      = LI_IDEMPRESA AND
                IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                IDPRODUTO      = LI_IDPRODUTO AND
                IDSUBPRODUTO   = LI_IDSUBPRODUTO AND
                DTMOVIMENTO    = LD_DTMOVIMENTOOP3000;
                
            /* DEVE VIR APOS INSERIR O SALDO ACIMA */
            UPDATE
                DBA.ESTOQUE_SALDO_ATUAL
            SET
                DIASESTOQUE = UF_GETDIASESTOQUELOCAL( IDEMPRESA, IDPRODUTO, IDSUBPRODUTO, IDLOCALESTOQUE )
            WHERE
                    IDEMPRESA      = LI_IDEMPRESA AND
                    IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                    IDPRODUTO      = LI_IDPRODUTO AND
                    IDSUBPRODUTO   = LI_IDSUBPRODUTO AND
                    DTMOVIMENTO    = LD_DTMOVIMENTOOP3000;
            SELECT
                SUM(ESA.QTDATUALESTOQUE)
            INTO
                LDE_QTDESTOQUEATUAL
            FROM
                DBA.ESTOQUE_SALDO_ATUAL AS ESA
                    JOIN DBA.ESTOQUE_CADASTRO_LOCAL AS ECL ON (
                        ESA.IDLOCALESTOQUE = ECL.IDLOCALESTOQUE
                    )
            WHERE
                    ESA.IDEMPRESA       = LI_IDEMPRESA      AND
                    ESA.IDPRODUTO       = LI_IDPRODUTO      AND
                    ESA.IDSUBPRODUTO    = LI_IDSUBPRODUTO   AND
                    ECL.FLAGDISPONVENDA = 'T'               AND
                    ECL.FLAGTROCAPROD   = 'F';
            IF LDE_QTDESTOQUEATUAL IS NULL THEN
                SET LDE_QTDESTOQUEATUAL = 0;
            END IF;
            SET LDE_QTDGIROSUGESTCOMPRA = COALESCE(UF_GETGIROESTOQUESUGESTCOMPRAS( LI_IDEMPRESA, LI_IDPRODUTO, LI_IDSUBPRODUTO ),0);
            IF LDE_QTDGIROSUGESTCOMPRA = 0 OR LDE_QTDESTOQUEATUAL = 0 THEN
                SET LDE_DIASESTOQUE = 0;
            ELSE
                SET LDE_DIASESTOQUE = CAST( LDE_QTDESTOQUEATUAL AS NUMERIC(12,3)) / ( CAST( LDE_QTDGIROSUGESTCOMPRA AS NUMERIC(12,3) ) / CAST( UF_GETDIASCALCGIROCOMPRAS() AS NUMERIC(12,3) ) );
            END IF;
            IF LDE_QTDCOMPRA IS NULL THEN
                SET LDE_QTDCOMPRA = 0;
            END IF;
            /*#126671 ESTOQUE_SINTETICO_LOTE aqui rodrigo*/
            IF COALESCE(LS_IDLOTE,'') <> '' THEN
                UPDATE
                    DBA.ESTOQUE_SINTETICO_LOTE
                SET
                    QTDATUALESTOQUE = (CASE WHEN ((LI_IDOPERACAO = 3000 OR LS_TIPOITEMCATEGORIA = 'D11') AND QTDATUALESTOQUE = 0 AND QTDSALDOINICIAL = 0 AND QTDSAIDAESTOQUE = 0 AND QTDENTRAESTOQUE = 0) THEN
                                                COALESCE(LDE_NEWQTDSALDOINILOTE,0)
                                            ELSE
                                                QTDATUALESTOQUE
                        END
                        ),
                    QTDSALDOINICIAL = (CASE WHEN ((LI_IDOPERACAO = 3000 OR LS_TIPOITEMCATEGORIA = 'D11') AND QTDATUALESTOQUE = 0 AND QTDSALDOINICIAL = 0 AND QTDSAIDAESTOQUE = 0 AND QTDENTRAESTOQUE = 0) THEN
                                                COALESCE(LDE_NEWQTDSALDOINILOTE,0)
                                            ELSE
                                                QTDSALDOINICIAL
                        END
                        ),
                    QTDVENDA        = 
                        /*(CASE WHEN LS_TIPOITEMCATEGORIA NOT IN ('A11','A14','D11') THEN*/
                        (
                        CASE WHEN LB_VENDA=TRUE THEN
                            COALESCE(QTDVENDA,0)+LDE_QTDPRODUTO
                        ELSE
                            COALESCE(QTDVENDA,0)
                        END
                        ),
                    QTDDEVVENDA     = 
                        /*(CASE WHEN LS_TIPOITEMCATEGORIA = 'D11' THEN*/
                        (
                        CASE WHEN LB_VENDA=TRUE THEN
                            COALESCE(QTDDEVVENDA,0)+LDE_QTDPRODUTO
                        ELSE
                            COALESCE(QTDDEVVENDA,0)
                        END
                        )
                WHERE
                        ESTOQUE_SINTETICO_LOTE.IDEMPRESA      = LI_IDEMPRESA      AND
                        ESTOQUE_SINTETICO_LOTE.IDPRODUTO      = LI_IDPRODUTO      AND
                        ESTOQUE_SINTETICO_LOTE.IDSUBPRODUTO   = LI_IDSUBPRODUTO   AND
                        ESTOQUE_SINTETICO_LOTE.IDLOTE         = LS_IDLOTE         AND
                        ESTOQUE_SINTETICO_LOTE.IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                        ESTOQUE_SINTETICO_LOTE.DTMOVIMENTO    = LD_DTMOVIMENTO;
            END IF;
            IF NOT EXISTS( SELECT 1 FROM DBA.ANALISE_COMPRA_DADOS_SUGESTAO_ATUAL WHERE IDEMPRESA = LI_IDEMPRESA AND IDPRODUTO = LI_IDPRODUTO AND IDSUBPRODUTO = LI_IDSUBPRODUTO ) THEN
                INSERT INTO DBA.ANALISE_COMPRA_DADOS_SUGESTAO_ATUAL (
                    IDEMPRESA,
                    IDPRODUTO,
                    IDSUBPRODUTO,
                    QTDATUALESTOQUE,
                    QTDULTIMACOMPRA,
                    DTULTIMACOMPRA,
                    DTULTIMAVENDA,
                    DIASESTOQUE,
                    QTDGIROSUGESTCOMPRA
                ) VALUES (
                             LI_IDEMPRESA,
                             LI_IDPRODUTO,
                             LI_IDSUBPRODUTO,
                             LDE_QTDESTOQUEATUAL,
                             LDE_QTDCOMPRA,
                             LD_ULTCOMPRA,
                             LD_ULTVENDA,
                             LDE_DIASESTOQUE,
                             LDE_QTDGIROSUGESTCOMPRA
                         );
            ELSE
                UPDATE
                    DBA.ANALISE_COMPRA_DADOS_SUGESTAO_ATUAL
                SET
                    QTDATUALESTOQUE     = LDE_QTDESTOQUEATUAL,
                    QTDULTIMACOMPRA     = LDE_QTDCOMPRA,
                    DTULTIMACOMPRA      = LD_ULTCOMPRA,
                    DTULTIMAVENDA       = LD_ULTVENDA,
                    DIASESTOQUE         = LDE_DIASESTOQUE,
                    QTDGIROSUGESTCOMPRA = LDE_QTDGIROSUGESTCOMPRA
                WHERE
                        IDEMPRESA    = LI_IDEMPRESA AND
                        IDPRODUTO    = LI_IDPRODUTO AND
                        IDSUBPRODUTO = LI_IDSUBPRODUTO;
            END IF;
        END IF;
    ELSE
        IF LS_NATUREZACOI = 'E' THEN
            SET LS_FLAGGERARREENTREGA = 'F';
            IF LS_TIPOCATEGORIA = 'D' THEN
                /* Caso o COI da nota de origem da devolucao for 3001, verifica se gera reentrega */
                SET LS_FLAGGERARREENTREGA = COALESCE((
                                                         SELECT
                                                             DEVOLUCAO_LOGISTICA_MOVIMENTO.FLAGGERARREENTREGA
                                                         FROM
                                                             DEVOLUCAO_LOGISTICA_MOVIMENTO,
                                                             NOTAS_DEVOLUCAO,
                                                             NOTAS_ENTRADA_SAIDA
                                                         WHERE
                                                                 DEVOLUCAO_LOGISTICA_MOVIMENTO.IDEMPRESA         = NOTAS_DEVOLUCAO.IDEMPRESA             AND
                                                                 DEVOLUCAO_LOGISTICA_MOVIMENTO.IDPLANILHA        = NOTAS_DEVOLUCAO.IDPLANILHA            AND
                                                                 DEVOLUCAO_LOGISTICA_MOVIMENTO.NUMSEQUENCIADEV   = NOTAS_DEVOLUCAO.NUMSEQUENCIADEVOLUCAO AND
                                                                 DEVOLUCAO_LOGISTICA_MOVIMENTO.IDPRODUTO         = NOTAS_DEVOLUCAO.IDPRODUTO             AND
                                                                 DEVOLUCAO_LOGISTICA_MOVIMENTO.IDSUBPRODUTO      = NOTAS_DEVOLUCAO.IDSUBPRODUTO          AND
                                                                 NOTAS_ENTRADA_SAIDA.IDEMPRESA                   = NOTAS_DEVOLUCAO.IDEMPRESA             AND
                                                                 NOTAS_ENTRADA_SAIDA.IDPLANILHA                  = NOTAS_DEVOLUCAO.IDPLANILHADEVOLUCAO   AND
                                                                 NOTAS_ENTRADA_SAIDA.IDOPERACAO                  = 3001                                  AND
                                                                 DEVOLUCAO_LOGISTICA_MOVIMENTO.IDEMPRESA         = LI_IDEMPRESANOTA  AND
                                                                 DEVOLUCAO_LOGISTICA_MOVIMENTO.IDPLANILHA        = LI_IDPLANILHA     AND
                                                                 DEVOLUCAO_LOGISTICA_MOVIMENTO.NUMSEQUENCIADEV   = LI_NUMSEQUENCIA   AND
                                                                 DEVOLUCAO_LOGISTICA_MOVIMENTO.IDPRODUTO         = LI_IDPRODUTO      AND
                                                                 DEVOLUCAO_LOGISTICA_MOVIMENTO.IDSUBPRODUTO      = LI_IDSUBPRODUTO   AND
                                                                 DEVOLUCAO_LOGISTICA_MOVIMENTO.FLAGGERARREENTREGA= 'T'
                                                         GROUP BY
                                                             DEVOLUCAO_LOGISTICA_MOVIMENTO.FLAGGERARREENTREGA
                                                     ), 'F');
            END IF;
            -- #94548
            SET LDE_VALCUSTOMEDIOANTERIOR = DBA.UF_BUSCACUSTOMEDIO( LI_IDEMPRESA, LI_IDPRODUTO, LI_IDSUBPRODUTO, LI_IDLOCALESTOQUE, LD_DTMOVIMENTO );
            SET LDE_VALTAXASUFRAMA = 0;
            IF LDE_SUFRAMA <> 0 THEN
                SET LDE_VALTAXASUFRAMA = LDE_SUFRAMA;
            ELSE
                SET LDE_VALTAXASUFRAMA = (
                    SELECT
                        COALESCE(VALORTSA,0)
                    FROM
                        DBA.MOVIMENTO_CUSTO
                    WHERE
                            IDEMPRESA = LI_IDEMPRESA AND
                            IDPLANILHA = LI_IDPLANILHA AND
                            IDPRODUTO = LI_IDPRODUTO AND
                            IDSUBPRODUTO = LI_IDSUBPRODUTO AND
                            NUMSEQUENCIA = LI_NUMSEQUENCIA
                );
                IF LDE_VALTOTLIQUIDO < 0 THEN
                    SET LDE_VALTAXASUFRAMA = (LDE_VALTAXASUFRAMA * -1);
                END IF;
            END IF;
            
            IF LDE_VALTAXASUFRAMA <> 0 THEN
                SET LDE_VALTAXASUFRAMA = LDE_VALTAXASUFRAMA * ABS(LDE_QTDPRODUTO);
            END IF;
            
            UPDATE
                DBA.ESTOQUE_SINTETICO_LOTE
            SET
                QTDDEVVENDA = (
                    /*CASE WHEN LS_TIPOCATEGORIA = 'D' AND LS_TIPOITEMCATEGORIA NOT IN ('D5', 'D6') AND LS_FLAGGERARREENTREGA = 'F' AND LS_FLAGESTORNONFE = 'F' THEN*/
                    CASE WHEN LB_DEVVENDA=TRUE THEN
                        QTDDEVVENDA+LDE_QTDPRODUTO
                    ELSE
                        QTDDEVVENDA
                    END
                    ),
                QTDENTRAESTOQUE = QTDENTRAESTOQUE+LDE_QTDPRODUTO,
                QTDCOMPRA = (
                    /*CASE WHEN (LS_TIPOCATEGORIA = 'C') OR (LS_TIPOCATEGORIA = 'D' AND LS_FLAGESTORNONFE = 'T') THEN*/
                    CASE WHEN LB_COMPRA=TRUE THEN
                        QTDCOMPRA+LDE_QTDPRODUTO
                    ELSE
                        QTDCOMPRA
                    END
                    )
            WHERE
                    IDEMPRESA       = LI_IDEMPRESA AND
                    IDLOTE          = LS_IDLOTE AND
                    IDPRODUTO       = LI_IDPRODUTO AND
                    IDSUBPRODUTO    = LI_IDSUBPRODUTO AND
                    IDLOCALESTOQUE  = LI_IDLOCALESTOQUE AND
                    DTMOVIMENTO     = LD_DTMOVIMENTO;
            UPDATE
                DBA.ESTOQUE_SINTETICO
            SET
                QTDENTRAESTOQUE = QTDENTRAESTOQUE+LDE_QTDPRODUTO,
                VALENTRAESTOQUE = (
                    CASE WHEN (LS_TIPOCATEGORIA <> 'D') OR (LS_TIPOCATEGORIA = 'D' AND LS_FLAGESTORNONFE = 'T') THEN
                             CASE WHEN LS_CUSTOMEDIOBONIFICACAO = 'T' THEN
                                      -- # 94548 - TIAGO ADAMI - NECESSARIO BUSCAR CUSTO MEDIO ATUAL OU ANTERIOR PARA DEVOLUCAO DE BONIFICACOES
                                          COALESCE(VALENTRAESTOQUE,0) + ( LDE_VALCUSTOMEDIOANTERIOR * LDE_QTDPRODUTO )
                                  ELSE
                                      CASE WHEN MOD(LI_IDSITTRIB,100) = 60  OR
                                                COALESCE((SELECT V_VARCHAR
                                                          FROM   DBA.CONFIG_ATRIBUTO_VALORES
                                                          WHERE  IDATRIBUTO   = 91 AND
                                                                  NUMSEQUENCIA = 1  AND
                                                                  IDEMPRESA    = LI_IDEMPRESA), 'F') = 'T' THEN
                                                   COALESCE(VALENTRAESTOQUE,0) + (COALESCE(LDE_VALTOTLIQUIDO,0)+COALESCE(LDE_VALFRETECONHEC,0)-COALESCE(LDE_VALPIS,0)-      COALESCE(LDE_VALCOFINS,0)+COALESCE(LDE_VALGINTEGRAL,0)+COALESCE(LDE_VALSFRONTEIRA,0)+(COALESCE(LDE_VALTAXASDIVERSAS,0)*ABS(LDE_QTDPRODUTO))+COALESCE(LDE_VALDIFSUBSTAJUSTADO,0)-COALESCE(LDE_VALBONIFICACAO,0)+COALESCE(LDE_VALTAXASUFRAMA,0))
                                           ELSE
                                                   COALESCE(VALENTRAESTOQUE,0) + (COALESCE(LDE_VALTOTLIQUIDO,0)-COALESCE(LDE_VALICMS,0)+COALESCE(LDE_VALFRETECONHEC,0)-COALESCE(LDE_VALPIS,0)-COALESCE(LDE_VALCOFINS,0)+COALESCE(LDE_VALGINTEGRAL,0)+COALESCE(LDE_VALSFRONTEIRA,0)+(COALESCE(LDE_VALTAXASDIVERSAS,0)*ABS(LDE_QTDPRODUTO))+COALESCE(LDE_VALDIFSUBSTAJUSTADO,0)-COALESCE(LDE_VALBONIFICACAO,0))+COALESCE(LDE_VALTAXASUFRAMA,0)
                                          END
                                 END
                         ELSE
                             (
                                 CASE WHEN (QTDSALDOINICIAL+QTDENTRAESTOQUE+QTDAJUSTEBALANCO) > 0 THEN
                                          COALESCE(VALENTRAESTOQUE+((VALSALDOINICIAL+VALENTRAESTOQUE+VALAJUSTEBALANCO)/(QTDSALDOINICIAL+QTDENTRAESTOQUE+QTDAJUSTEBALANCO)*LDE_QTDPRODUTO),0)
                                      ELSE
                                          COALESCE(VALENTRAESTOQUE+(LDE_VALCUSTOMEDIOANTERIOR*LDE_QTDPRODUTO),0)
                                     END
                                 )
                        END
                    ),
                VALENTRAESTOQUEBRUTO = ( --//#130271
                    CASE WHEN (LS_TIPOCATEGORIA <> 'D') OR (LS_TIPOCATEGORIA = 'D' AND LS_FLAGESTORNONFE = 'T') THEN
                             CASE WHEN LS_CUSTOMEDIOBONIFICACAO = 'T' THEN
                                      -- # 94548 - TIAGO ADAMI - NECESSARIO BUSCAR CUSTO MEDIO ATUAL OU ANTERIOR PARA DEVOLUCAO DE BONIFICACOES
                                          COALESCE(VALENTRAESTOQUEBRUTO,0) + ( LDE_VALCUSTOMEDIOANTERIOR * LDE_QTDPRODUTO )
                                  ELSE
                                          COALESCE(VALENTRAESTOQUEBRUTO,0) + (COALESCE(LDE_VALTOTLIQUIDO,0)+COALESCE(LDE_VALFRETECONHEC,0)+COALESCE(LDE_VALGINTEGRAL,0)+COALESCE(LDE_VALSFRONTEIRA,0)+(COALESCE(LDE_VALTAXASDIVERSAS,0)*ABS(LDE_QTDPRODUTO))+COALESCE(LDE_VALDIFSUBSTAJUSTADO,0))
                                 END
                         ELSE
                             (
                                 CASE WHEN (QTDSALDOINICIAL+QTDENTRAESTOQUE+QTDAJUSTEBALANCO) > 0 THEN
                                          COALESCE(VALENTRAESTOQUEBRUTO+((VALSALDOINICIAL+VALENTRAESTOQUEBRUTO+VALAJUSTEBALANCO)/(QTDSALDOINICIAL+QTDENTRAESTOQUE+QTDAJUSTEBALANCO)*LDE_QTDPRODUTO),0)
                                      ELSE
                                          COALESCE(VALENTRAESTOQUEBRUTO+(LDE_VALCUSTOMEDIOANTERIOR*LDE_QTDPRODUTO),0)
                                     END
                                 )
                        END
                    ),
                QTDDEVVENDA = (
                    /*CASE WHEN LS_TIPOCATEGORIA = 'D' AND LS_TIPOITEMCATEGORIA NOT IN ('D5', 'D6') AND LS_FLAGGERARREENTREGA = 'F' AND LS_FLAGESTORNONFE = 'F' AND LS_TIPOITEMCATEGORIA <> 'D12' THEN*/
                    CASE WHEN LB_DEVVENDA=TRUE THEN
                        QTDDEVVENDA+LDE_QTDPRODUTO
                    ELSE
                        QTDDEVVENDA
                    END
                    ),
                VALDEVVENDA = (
                    /*CASE WHEN LS_TIPOCATEGORIA = 'D' AND LS_TIPOITEMCATEGORIA NOT IN ('D5', 'D6') AND LS_FLAGGERARREENTREGA = 'F' AND LS_FLAGESTORNONFE = 'F' AND LS_TIPOITEMCATEGORIA <> 'D12' THEN*/
                    CASE WHEN LB_DEVVENDA=TRUE THEN
                        VALDEVVENDA +
                        LDE_VALTOTLIQUIDO -
                        COALESCE(LDE_VALICMS,0)+
                        COALESCE(LDE_VALFRETECONHEC,0)-
                        COALESCE(LDE_VALPIS,0)-
                        COALESCE(LDE_VALCOFINS,0)+
                        COALESCE(LDE_VALGINTEGRAL,0)+
                        COALESCE(LDE_VALSFRONTEIRA,0)+
                        COALESCE(LDE_VALTAXASDIVERSAS,0)+
                        COALESCE(LDE_VALDIFSUBSTAJUSTADO,0)
                    ELSE
                        VALDEVVENDA
                    END
                    ),
                QTDCOMPRA = (
                    /*CASE WHEN (LS_TIPOCATEGORIA = 'C') OR (LS_TIPOCATEGORIA = 'D' AND LS_FLAGESTORNONFE = 'T') THEN*/
                    CASE WHEN LB_COMPRA=TRUE THEN
                        QTDCOMPRA+LDE_QTDPRODUTO
                    ELSE
                        QTDCOMPRA
                    END
                    ),
                VALCOMPRA = (
                    /*CASE WHEN (LS_TIPOCATEGORIA = 'C') OR (LS_TIPOCATEGORIA = 'D' AND LS_FLAGESTORNONFE = 'T') THEN*/
                    CASE WHEN LB_COMPRA=TRUE THEN
                        VALCOMPRA+LDE_VALTOTLIQUIDO
                    ELSE
                        VALCOMPRA
                    END
                    ),
                /*#Della Justina 126671 desconsiderar giro na devolucao*/
                QTDGIRO  = (
                    CASE WHEN LS_TIPOCATEGORIA      = 'D'  AND LS_FLAGCALCULOGIRO    = 'T' AND
                              LS_TIPOITEMCATEGORIA <> 'D6' AND LS_FLAGGERARREENTREGA = 'F' THEN
                                 QTDGIRO + LDE_QTDPRODUTO*-1
                         ELSE
                             QTDGIRO
                        END
                    ),
                QTDENTRADASCMV = (
                    CASE WHEN LS_TIPOMOVIMENTO = 'E' AND LS_TIPOCATEGORIA = 'D' THEN
                                 QTDENTRADASCMV + LDE_QTDPRODUTO
                         ELSE
                             QTDENTRADASCMV
                        END
                    ),
                VALENTRADATRANSFER = (
                    /*CASE WHEN LS_TIPOITEMCATEGORIA IN ('F1','F4','F5','F6','F7') OR (LS_TIPOCATEGORIA = 'D' AND LS_TIPOITEMCATEGORIA = 'D12') THEN*/
                    CASE WHEN LB_TRANSFENTRADA=TRUE THEN
                        VALENTRADATRANSFER+LDE_VALTOTLIQUIDO
                    ELSE
                        VALENTRADATRANSFER
                    END
                    ),
                QTDENTRADATRANSFER = (
                    /*CASE WHEN LS_TIPOITEMCATEGORIA IN ('F1','F4','F5','F6','F7') OR (LS_TIPOCATEGORIA = 'D' AND LS_TIPOITEMCATEGORIA = 'D12') THEN*/
                    CASE WHEN LB_TRANSFENTRADA=TRUE THEN
                        QTDENTRADATRANSFER+LDE_QTDPRODUTO
                    ELSE
                        QTDENTRADATRANSFER
                    END
                    ),
                QTDBONIFICACAO = (
                    /*CASE WHEN LS_TIPOITEMCATEGORIA  = 'H3'THEN*/
                    CASE WHEN LB_BONIFICACAO=TRUE THEN
                        QTDBONIFICACAO+LDE_QTDPRODUTO
                    ELSE
                        QTDBONIFICACAO
                    END
                    ),
                VALBONIFICACAO = (
                    /*CASE WHEN LS_TIPOITEMCATEGORIA  = 'H3'THEN*/
                    CASE WHEN LB_BONIFICACAO=TRUE THEN
                        VALBONIFICACAO+LDE_VALTOTLIQUIDO
                    ELSE
                        VALBONIFICACAO
                    END
                    )
            WHERE
                    IDEMPRESA      = LI_IDEMPRESA AND
                    IDPRODUTO      = LI_IDPRODUTO AND
                    IDSUBPRODUTO   = LI_IDSUBPRODUTO AND
                    IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                    DTMOVIMENTO    = LD_DTMOVIMENTO;
        ELSE -- IF LI_IDOPERACAO < 1000 THEN
            IF LI_IDOPERACAO = 2000 THEN
                UPDATE
                    DBA.ESTOQUE_SINTETICO_LOTE
                SET
                    QTDAJUSTEBALANCO = QTDAJUSTEBALANCO+LDE_QTDPRODUTO
                WHERE
                        IDEMPRESA      = LI_IDEMPRESA AND
                        IDPRODUTO      = LI_IDPRODUTO AND
                        IDLOTE         = LS_IDLOTE AND
                        IDSUBPRODUTO   = LI_IDSUBPRODUTO AND
                        IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                        DTMOVIMENTO    = LD_DTMOVIMENTO;
                UPDATE
                    DBA.ESTOQUE_SINTETICO
                SET
                    QTDAJUSTEBALANCO = QTDAJUSTEBALANCO+LDE_QTDPRODUTO,
                    VALAJUSTEBALANCO = VALAJUSTEBALANCO+LDE_VALTOTLIQUIDO
                WHERE
                        IDEMPRESA      = LI_IDEMPRESA AND
                        IDPRODUTO      = LI_IDPRODUTO AND
                        IDSUBPRODUTO   = LI_IDSUBPRODUTO AND
                        IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                        DTMOVIMENTO    = LD_DTMOVIMENTO;
            ELSE  --IF LI_IDOPERACAO = 2000 THEN
                UPDATE
                    DBA.ESTOQUE_SINTETICO_LOTE
                SET
                    QTDDEVCOMPRA = (
                        /*CASE WHEN LS_TIPOCATEGORIA = 'D' AND LS_FLAGESTORNONFE = 'F' AND LS_TIPOITEMCATEGORIA <> 'D12' THEN*/
                        CASE WHEN LB_DEVCOMPRA=TRUE THEN
                            QTDDEVCOMPRA+LDE_QTDPRODUTO
                        ELSE
                            QTDDEVCOMPRA
                        END
                        ),
                    QTDVENDA = (
                        /*CASE WHEN((((LS_TIPOCATEGORIA = 'A' OR (LS_TIPOITEMCATEGORIA='B2' AND LS_FLAGVENDAANTECIPADA = 'F')) AND LI_IDOPERACAO NOT IN (1090,3001)) OR
                                   (LI_IDOPERACAO = 1095)) AND LS_TIPOITEMCATEGORIA NOT IN ('A11','A14')) OR (LS_TIPOCATEGORIA = 'D' AND LS_FLAGESTORNONFE = 'T') THEN*/
                        CASE WHEN LB_VENDA=TRUE THEN
                            COALESCE(QTDVENDA,0)+LDE_QTDPRODUTO
                        ELSE
                            COALESCE(QTDVENDA,0)
                        END
                        ),
                    QTDSAIDAESTOQUE = QTDSAIDAESTOQUE+LDE_QTDPRODUTO
                WHERE
                        IDEMPRESA      = LI_IDEMPRESA      AND
                        IDLOTE         = LS_IDLOTE         AND
                        IDPRODUTO      = LI_IDPRODUTO      AND
                        IDSUBPRODUTO   = LI_IDSUBPRODUTO   AND
                        IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                        DTMOVIMENTO    = LD_DTMOVIMENTO;
                UPDATE
                    DBA.ESTOQUE_SINTETICO
                SET
                    QTDVENDAPROM = (
                        /*CASE WHEN LS_FLAGPROMOCAO = 'T' AND LI_IDOPERACAO <> 3001 THEN*/
                        CASE WHEN LB_VENDAPROM=TRUE THEN
                            QTDVENDAPROM + LDE_QTDPRODUTO
                        ELSE
                            QTDVENDAPROM
                        END
                        ),
                    QTDDEVCOMPRA = (
                        /*CASE WHEN LS_TIPOCATEGORIA = 'D' AND LS_FLAGESTORNONFE = 'F' AND LS_TIPOITEMCATEGORIA <> 'D12' THEN*/
                        CASE WHEN LB_DEVCOMPRA=TRUE THEN
                            QTDDEVCOMPRA+LDE_QTDPRODUTO
                        ELSE
                            QTDDEVCOMPRA
                        END
                        ),
                    VALDEVCOMPRA = (
                        /*CASE WHEN LS_TIPOCATEGORIA = 'D' AND LS_FLAGESTORNONFE = 'F' AND LS_TIPOITEMCATEGORIA <> 'D12' THEN*/
                        CASE WHEN LB_DEVCOMPRA=TRUE THEN
                            VALDEVCOMPRA+LDE_VALTOTLIQUIDO-COALESCE(LDE_VALICMS,0)+COALESCE(LDE_VALFRETECONHEC,0)-COALESCE(LDE_VALPIS,0)-COALESCE(LDE_VALCOFINS,0)+COALESCE(LDE_VALGINTEGRAL,0)+COALESCE(LDE_VALSFRONTEIRA,0)+COALESCE(LDE_VALTAXASDIVERSAS,0)+COALESCE(LDE_VALDIFSUBSTAJUSTADO,0)
                        ELSE
                            VALDEVCOMPRA
                        END
                        ),
                    VALICMSDEVCOMPRA = (
                        /*CASE WHEN LS_TIPOCATEGORIA = 'D' AND LS_FLAGESTORNONFE = 'F' THEN*/
                        CASE WHEN LB_DEVCOMPRA=TRUE THEN
                            VALICMSDEVCOMPRA+LDE_VALICMS
                        ELSE
                            VALICMSDEVCOMPRA
                        END
                        ),
                    QTDGIRO = (
                        CASE WHEN LS_FLAGCALCULOGIRO = 'T' THEN
                                     QTDGIRO+LDE_QTDPRODUTO
                             ELSE
                                 QTDGIRO
                            END
                        ),
                    QTDSAIDAESTOQUE = QTDSAIDAESTOQUE+LDE_QTDPRODUTO,
                    QTDVENDA = (
                        /*CASE WHEN((((LS_TIPOCATEGORIA = 'A' OR (LS_TIPOITEMCATEGORIA = 'B2' AND LS_FLAGVENDAANTECIPADA = 'F')) AND LI_IDOPERACAO NOT IN (1090,3001)) OR
                                   (LI_IDOPERACAO = 1095)) AND LS_TIPOITEMCATEGORIA NOT IN ('A11','A14')) OR (LS_TIPOCATEGORIA = 'D' AND LS_FLAGESTORNONFE = 'T') THEN*/
                        CASE WHEN LB_VENDA=TRUE THEN
                            COALESCE(QTDVENDA,0)+LDE_QTDPRODUTO
                        ELSE
                            COALESCE(QTDVENDA,0)
                        END
                        ),
                    VALVENDA = (
                        /*CASE WHEN((((LS_TIPOCATEGORIA = 'A' OR (LS_TIPOITEMCATEGORIA = 'B2' AND LS_FLAGVENDAANTECIPADA = 'F')) AND LI_IDOPERACAO NOT IN (1090,3001)) OR
                                   (LI_IDOPERACAO = 1095)) AND LS_TIPOITEMCATEGORIA NOT IN ('A11','A14')) OR (LS_TIPOCATEGORIA = 'D' AND LS_FLAGESTORNONFE = 'T') THEN*/
                        CASE WHEN LB_VENDA=TRUE THEN
                            VALVENDA+LDE_VALTOTLIQUIDO
                        ELSE
                            VALVENDA
                        END
                        ),
                    QTDSAIDASCMV = (
                        CASE WHEN LS_FLAGCALCULACMV = 'T' THEN
                                     COALESCE(QTDSAIDASCMV, 0)+lde_qtdproduto
                             ELSE
                                 COALESCE(QTDSAIDASCMV, 0)
                            END),
                    VALSAIDATRANSFER = (
                        /*CASE WHEN LS_TIPOITEMCATEGORIA IN ('F1','F4','F5','F6','F7') OR (LS_TIPOCATEGORIA = 'D' AND LS_TIPOITEMCATEGORIA = 'D12') THEN*/
                        CASE WHEN LB_TRANSFSAIDA=TRUE THEN
                            VALSAIDATRANSFER+LDE_VALTOTLIQUIDO
                        ELSE
                            VALSAIDATRANSFER
                        END
                        ),
                    QTDSAIDATRANSFER = (
                        /*CASE WHEN LS_TIPOITEMCATEGORIA IN ('F1','F4','F5','F6','F7') OR (LS_TIPOCATEGORIA = 'D' AND LS_TIPOITEMCATEGORIA = 'D12') THEN*/
                        CASE WHEN LB_TRANSFSAIDA=TRUE THEN
                            QTDSAIDATRANSFER+LDE_QTDPRODUTO
                        ELSE
                            QTDSAIDATRANSFER
                        END
                        )
                WHERE
                        IDEMPRESA      = LI_IDEMPRESA AND
                        IDPRODUTO      = LI_IDPRODUTO AND
                        IDSUBPRODUTO   = LI_IDSUBPRODUTO AND
                        IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
                        DTMOVIMENTO    = LD_DTMOVIMENTO;
            END IF;
        END IF;
        SET LI_ATEND = 0;
        OPEN CURSORSALDO;
        SALDOLOOP: LOOP
            FETCH
                CURSORSALDO
                INTO
                    LDE_QTDATUALESTOQUE,
                    LDE_VALATUALESTOQUE,
                    LDE_QTDSAIDAESTOQUE,
                    LDE_QTDENTRAESTOQUE,
                    LDE_VALSAIDAESTOQUE,
                    LDE_VALENTRAESTOQUE,
                    LDE_VALENTRAESTOQUEBRUTO,
                    LDE_QTDAJUSTEBALANCO,
                    LDE_VALAJUSTEBALANCO,
                    LD_DATA;
            IF LI_ATEND = 1 THEN
                LEAVE SALDOLOOP;
            END IF;
            SET LD_LASTESTOQUE = LD_DATA;
            SET LDE_NEWQTDATUALESTOQUE = ( LDE_NEWQTDSALDOINICIAL+LDE_QTDENTRAESTOQUE-LDE_QTDSAIDAESTOQUE+LDE_QTDAJUSTEBALANCO );
            IF (LDE_NEWQTDSALDOINICIAL+LDE_QTDENTRAESTOQUE+LDE_QTDAJUSTEBALANCO) > 0 THEN
                IF LDE_NEWVALSALDOINICIAL = 0 AND LDE_NEWQTDSALDOINICIAL < 0 THEN
                    SET LDE_VALCUSTOMEDIO=(LDE_VALENTRAESTOQUE+LDE_VALAJUSTEBALANCO)/(LDE_QTDENTRAESTOQUE+LDE_QTDAJUSTEBALANCO);
                    SET LDE_VALCUSTOMEDIOBRUTO=(LDE_VALENTRAESTOQUEBRUTO+LDE_VALAJUSTEBALANCO)/(LDE_QTDENTRAESTOQUE+LDE_QTDAJUSTEBALANCO);
                ELSE
                    SET LDE_VALCUSTOMEDIO=(LDE_NEWVALSALDOINICIAL+LDE_VALENTRAESTOQUE+LDE_VALAJUSTEBALANCO)/(LDE_NEWQTDSALDOINICIAL+LDE_QTDENTRAESTOQUE+LDE_QTDAJUSTEBALANCO);
                    SET LDE_VALCUSTOMEDIOBRUTO=(LDE_NEWVALSALDOINICIAL+LDE_VALENTRAESTOQUEBRUTO+LDE_VALAJUSTEBALANCO)/(LDE_NEWQTDSALDOINICIAL+LDE_QTDENTRAESTOQUE+LDE_QTDAJUSTEBALANCO);
                END IF;
            ELSE
                SET LDE_VALCUSTOMEDIO=0;
                SET LDE_VALCUSTOMEDIOBRUTO=0;
            END IF;
            IF LDE_NEWQTDATUALESTOQUE > 0 THEN
                IF LDE_NEWVALSALDOINICIAL = 0 AND LDE_NEWQTDSALDOINICIAL < 0 THEN
                    SET LDE_NEWVALATUALESTOQUE = (LDE_VALENTRAESTOQUE+LDE_VALAJUSTEBALANCO)/(LDE_QTDENTRAESTOQUE+LDE_QTDAJUSTEBALANCO)* LDE_NEWQTDATUALESTOQUE;
                ELSE
                    IF (LDE_NEWQTDSALDOINICIAL+LDE_QTDENTRAESTOQUE+LDE_QTDAJUSTEBALANCO) > 0 THEN
                        SET LDE_NEWVALATUALESTOQUE=(LDE_NEWVALSALDOINICIAL+LDE_VALENTRAESTOQUE+LDE_VALAJUSTEBALANCO)/(LDE_NEWQTDSALDOINICIAL+LDE_QTDENTRAESTOQUE+LDE_QTDAJUSTEBALANCO)* LDE_NEWQTDATUALESTOQUE;
                    ELSE
                        SET LDE_NEWVALATUALESTOQUE=LDE_NEWVALSALDOINICIAL-LDE_VALSAIDAESTOQUE+LDE_VALENTRAESTOQUE+LDE_VALAJUSTEBALANCO;
                    END IF;
                END IF;
            ELSE
                SET LDE_NEWVALATUALESTOQUE=0;
                IF LI_IDOPERACAO = 2000 THEN --//#132609
                    SET LDE_VALCUSTOMEDIO=0;
                    SET LDE_VALCUSTOMEDIOBRUTO=0;
                END IF;
            END IF;
            IF COALESCE(LDE_VALCUSTOMEDIO,0) <= 0 THEN
                IF COALESCE(LDE_VALOLDCUSTOMEDIO,0) <= 0 THEN
                    SET LDE_VALOLDCUSTOMEDIO = DBA.UF_BUSCACUSTOMEDIO (
                            LI_IDEMPRESA,
                            LI_IDPRODUTO,
                            LI_IDSUBPRODUTO,
                            LI_IDLOCALESTOQUE,
                            LD_DATA - 1 DAYS
                        );
                END IF;
                SET LDE_VALCUSTOMEDIO = LDE_VALOLDCUSTOMEDIO;
            END IF;
            SET LDE_VALSAIDAESTOQUE= LDE_VALCUSTOMEDIO * LDE_QTDSAIDAESTOQUE;
            IF COALESCE(LDE_VALCUSTOMEDIOBRUTO,0) <= 0 THEN
                IF COALESCE(LDE_VALOLDCUSTOMEDIOBRUTO,0) > 0 THEN
                    SET LDE_VALCUSTOMEDIOBRUTO = LDE_VALOLDCUSTOMEDIOBRUTO;
                ELSE
                    SET LDE_VALCUSTOMEDIOBRUTO = LDE_VALCUSTOMEDIO;
                END IF;
            END IF;
            UPDATE
                DBA.ESTOQUE_SINTETICO
            SET
                QTDSALDOINICIAL = LDE_NEWQTDSALDOINICIAL,
                QTDATUALESTOQUE = LDE_NEWQTDATUALESTOQUE,
                VALSALDOINICIAL = LDE_NEWVALSALDOINICIAL,
                VALATUALESTOQUE = LDE_NEWVALATUALESTOQUE,
                VALSAIDAESTOQUE = LDE_VALSAIDAESTOQUE,
                VALCUSTOMEDIO   = LDE_VALCUSTOMEDIO,
                VALCUSTOMEDIOBRUTO = LDE_VALCUSTOMEDIOBRUTO
            WHERE
                    IDEMPRESA      = LI_IDEMPRESA AND
                    IDPRODUTO      = LI_IDPRODUTO AND
                    DTMOVIMENTO    = LD_DATA AND
                    IDSUBPRODUTO   = LI_IDSUBPRODUTO AND
                    IDLOCALESTOQUE = LI_IDLOCALESTOQUE;
            SET LDE_NEWQTDSALDOINICIAL     = LDE_NEWQTDATUALESTOQUE;
            SET LDE_NEWVALSALDOINICIAL     = LDE_NEWVALATUALESTOQUE;
            SET LDE_VALOLDCUSTOMEDIO       = LDE_VALCUSTOMEDIO;
            SET LDE_VALOLDCUSTOMEDIOBRUTO  = LDE_VALCUSTOMEDIOBRUTO;
        END LOOP SALDOLOOP;
        SET LI_ATEND = 0;
        OPEN CURSORLOTE;
        LOTELOOP: LOOP
            FETCH
                CURSORLOTE
                INTO
                    LDE_QTDATUALESTOQUE,
                    LDE_QTDSAIDAESTOQUE,
                    LDE_QTDENTRAESTOQUE,
                    LDE_QTDAJUSTEBALANCO,
                    LD_DATA;
            IF LI_ATEND = 1 THEN
                LEAVE LOTELOOP;
            END IF;
            SET LDE_NEWQTDATUALESTLOTE=(COALESCE(LDE_NEWQTDSALDOINILOTE,0)+COALESCE(LDE_QTDENTRAESTOQUE,0)-COALESCE(LDE_QTDSAIDAESTOQUE,0)+COALESCE(LDE_QTDAJUSTEBALANCO,0));
            IF LDE_NEWQTDSALDOINILOTE IS NULL THEN
                SET LDE_NEWQTDSALDOINILOTE=0;
            END IF;
            UPDATE
                DBA.ESTOQUE_SINTETICO_LOTE
            SET
                QTDSALDOINICIAL = LDE_NEWQTDSALDOINILOTE,
                QTDATUALESTOQUE = LDE_NEWQTDATUALESTLOTE
            WHERE
                    IDEMPRESA      = LI_IDEMPRESA AND
                    IDPRODUTO      = LI_IDPRODUTO AND
                    IDLOTE         = LS_IDLOTE AND
                    DTMOVIMENTO    = LD_DATA AND
                    IDSUBPRODUTO   = LI_IDSUBPRODUTO AND
                    IDLOCALESTOQUE = LI_IDLOCALESTOQUE;
            SET LDE_NEWQTDSALDOINILOTE=LDE_NEWQTDATUALESTLOTE;
        END LOOP LOTELOOP;
        
        IF LB_COMPRA=TRUE OR LB_VENDA=TRUE THEN
            SELECT
                QTDULTIMACOMPRA,
                DTULTIMACOMPRA,
                DTULTIMAVENDA
            INTO
                LDE_QTDCOMPRA_ANT,
                LD_ULTCOMPRA_ANT,
                LD_ULTVENDA_ANT
            FROM
                DBA.ANALISE_COMPRA_DADOS_SUGESTAO_ATUAL
            WHERE
                IDEMPRESA    = LI_IDEMPRESA AND
                IDPRODUTO    = LI_IDPRODUTO AND
                IDSUBPRODUTO = LI_IDSUBPRODUTO;
        END IF;
        
        --
        -- adami@powerdba.com.br 04/05/2024
        -- Todo o bloco abaixo limitado pela tag 04052024 eh usado apenas para obter os valores corretos das
        -- variaveis a seguir para atualizar a tabela DBA.ANALISE_COMPRA_DADOS_SUGESTAO_ATUAL:
        -- - LD_ULTCOMPRA
        -- - LDE_QTDCOMPRA
        -- - LD_ULTVENDA
        --
        -- Porem, com a nova implementacao de tipos de COI da tabela DBA.OPERACAO_INTERNA_CLASSIFICACAO essa busca pode
        -- ser mais exata e mais simples, sem toda essa regra complexa e que ninguem entende. Por isso, ela foi
        -- totalmente substituida
        --
        /*
        <04052024>
        IF LS_NATUREZACOI = 'S' THEN
            SET LD_ULTCOMPRA  = LD_ULTCOMPRA_ANT;
            SET LDE_QTDCOMPRA = COALESCE(LDE_QTDCOMPRA_ANT,0);
            IF ((LS_TIPOCATEGORIA = 'A' OR LS_TIPOITEMCATEGORIA='B2') AND LI_IDOPERACAO NOT IN (1090,3001)) OR LI_IDOPERACAO = 1095 THEN
                IF COALESCE( LD_ULTVENDA_ANT, '1900-01-01' ) <= LD_DTMOVIMENTO THEN
                    SET LD_ULTVENDA    = LD_DTMOVIMENTO;
                ELSE
                    SET LD_ULTVENDA    = LD_ULTVENDA_ANT;
                END IF;
            ELSE
                SET LD_ULTVENDA = LD_ULTVENDA_ANT;
            END IF;
        ELSE
            -- 101756
            IF LS_TIPOITEMCATEGORIA = 'D4' THEN
                SET LD_ULTCOMPRA  = LD_ULTCOMPRA_ANT;
                SET LDE_QTDCOMPRA = COALESCE(LDE_QTDCOMPRA_ANT,0);
            END IF;
            -- 101756
            SET LD_ULTVENDA    = LD_ULTVENDA_ANT;
            IF LS_FLAGMOVCONTABIL = 'T' AND LS_TIPOCATEGORIA = 'C' THEN
                IF COALESCE( LD_ULTCOMPRA_ANT, '1900-01-01' ) <= LD_DTMOVIMENTO THEN
                    SET LDE_QTDCOMPRA = COALESCE((
                                                     SELECT
                                                         SUM(E.QTDPRODUTO)
                                                     FROM
                                                         DBA.ESTOQUE_ANALITICO E
                                                     WHERE
                                                             E.IDPLANILHA = (
                                                             SELECT
                                                                 MAX(IDPLANILHA)
                                                             FROM
                                                                 DBA.ESTOQUE_ANALITICO E2
                                                             WHERE
                                                                     FLAGMOVCONTABIL  = 'T' AND
                                                                     TIPOCATEGORIA    = 'C' AND
                                                                     E2.IDEMPRESA     = LI_IDEMPRESA AND
                                                                     E2.IDPRODUTO     = LI_IDPRODUTO AND
                                                                     E2.IDSUBPRODUTO  = LI_IDSUBPRODUTO AND
                                                                     E2.DTMOVIMENTO  >= LD_DTMOVIMENTO AND
                                                                     E2.IDOPERACAO    < 1000
                                                         ) AND
                                                             E.IDEMPRESA    = LI_IDEMPRESA AND
                                                             E.IDPRODUTO    = LI_IDPRODUTO AND
                                                             E.IDSUBPRODUTO = LI_IDSUBPRODUTO
                                                 ),0);
                    SET LD_ULTCOMPRA  = LD_DTMOVIMENTO;
                ELSE
                    SET LD_ULTCOMPRA  = LD_ULTCOMPRA_ANT;
                    SET LDE_QTDCOMPRA = COALESCE(LDE_QTDCOMPRA_ANT,0);
                END IF;
            ELSE
                SET LD_ULTCOMPRA  = LD_ULTCOMPRA_ANT;
                SET LDE_QTDCOMPRA = COALESCE(LDE_QTDCOMPRA_ANT,0);
            END IF;
        END IF;
        </04052024>
        */
        
        -- Inicializa os valores. Excecoes tratadas abaixo
        SET LD_ULTVENDA     = COALESCE(LD_ULTVENDA_ANT,'1900-01-01');
        SET LD_ULTCOMPRA    = COALESCE(LD_ULTCOMPRA_ANT,'1900-01-01');
        SET LDE_QTDCOMPRA   = COALESCE(LDE_QTDCOMPRA_ANT,0);
                
        IF LB_COMPRA=TRUE THEN
            -- Se a data da compra sendo processada for igual ou maior, aí entao
            -- precisa buscar os valores atualizados
            IF LD_DTMOVIMENTO >= COALESCE( LD_ULTCOMPRA_ANT, '1900-01-01' ) THEN
                SET LD_ULTCOMPRA  = LD_DTMOVIMENTO;
                SET LDE_QTDCOMPRA = COALESCE(
                    (
                        SELECT
                            SUM(E.QTDPRODUTO)
                        FROM
                            DBA.ESTOQUE_ANALITICO E
                        WHERE
                            E.IDPLANILHA = (
                                SELECT
                                        MAX(IDPLANILHA)
                                FROM
                                    DBA.ESTOQUE_ANALITICO E2
                                WHERE
                                    FLAGMOVCONTABIL  = 'T' AND
                                    TIPOCATEGORIA    = 'C' AND
                                    E2.IDEMPRESA     = LI_IDEMPRESA AND
                                    E2.IDPRODUTO     = LI_IDPRODUTO AND
                                    E2.IDSUBPRODUTO  = LI_IDSUBPRODUTO AND
                                    E2.DTMOVIMENTO  >= LD_DTMOVIMENTO AND
                                    E2.IDOPERACAO    < 1000
                                ) AND
                            E.IDEMPRESA    = LI_IDEMPRESA AND
                            E.IDPRODUTO    = LI_IDPRODUTO AND
                            E.IDSUBPRODUTO = LI_IDSUBPRODUTO
                    ),0
                );
                
            END IF;
        END IF;
        
        IF LB_VENDA=TRUE THEN
            -- Se a data da VENDA sendo processada for igual ou maior, aí entao
            -- precisa definir o valor atualizdo
            IF LD_DTMOVIMENTO >= COALESCE(LD_ULTVENDA_ANT, '1900-01-01' ) THEN
                SET LD_ULTVENDA = LD_DTMOVIMENTO;
            END IF;
        END IF;
        
        DELETE FROM
            DBA.ESTOQUE_SALDO_ATUAL
        WHERE
            IDEMPRESA      = LI_IDEMPRESA AND
            IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
            IDPRODUTO      = LI_IDPRODUTO AND
            IDSUBPRODUTO   = LI_IDSUBPRODUTO;
            
        INSERT INTO
            DBA.ESTOQUE_SALDO_ATUAL (
            IDPRODUTO,
            IDSUBPRODUTO,
            IDLOCALESTOQUE,
            IDEMPRESA,
            DTMOVIMENTO,
            QTDATUALESTOQUE,
            QTDSALDOINICIAL,
            QTDSAIDAESTOQUE,
            QTDENTRAESTOQUE,
            QTDCOMPRA,
            QTDVENDA,
            QTDDEVCOMPRA,
            QTDDEVVENDA,
            VALATUALESTOQUE,
            QTDGIRO,
            VALSALDOINICIAL,
            VALSAIDAESTOQUE,
            VALENTRAESTOQUE,
            VALCOMPRA,
            VALVENDA,
            VALDEVCOMPRA,
            VALDEVVENDA,
            VALICMSDEVCOMPRA,
            QTDAJUSTEBALANCO,
            VALAJUSTEBALANCO,
            DTULTIMACOMPRA,
            DTULTIMAVENDA,
            VALCUSTOMEDIO,
            DTALTERACAO
        )
        SELECT
            IDPRODUTO,
            IDSUBPRODUTO,
            IDLOCALESTOQUE,
            IDEMPRESA,
            DTMOVIMENTO,
            QTDATUALESTOQUE,
            QTDSALDOINICIAL,
            QTDSAIDAESTOQUE,
            QTDENTRAESTOQUE,
            QTDCOMPRA,
            QTDVENDA,
            QTDDEVCOMPRA,
            QTDDEVVENDA,
            VALATUALESTOQUE,
            QTDGIRO,
            VALSALDOINICIAL,
            VALSAIDAESTOQUE,
            VALENTRAESTOQUE,
            VALCOMPRA,
            VALVENDA,
            VALDEVCOMPRA,
            VALDEVVENDA,
            VALICMSDEVCOMPRA,
            QTDAJUSTEBALANCO,
            VALAJUSTEBALANCO,
            LD_ULTCOMPRA,
            LD_ULTVENDA,
            VALCUSTOMEDIO,
            CURRENT_TIMESTAMP
        FROM
            DBA.ESTOQUE_SINTETICO ES
        WHERE
            IDEMPRESA      = LI_IDEMPRESA AND
            IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
            IDPRODUTO      = LI_IDPRODUTO AND
            IDSUBPRODUTO   = LI_IDSUBPRODUTO AND
            DTMOVIMENTO    = LD_LASTESTOQUE;
                
        /* DEVE VIR APOS INSERIR O SALDO ACIMA */
        UPDATE
            DBA.ESTOQUE_SALDO_ATUAL
        SET
            DIASESTOQUE = DBA.UF_GETDIASESTOQUELOCAL( IDEMPRESA, IDPRODUTO, IDSUBPRODUTO, IDLOCALESTOQUE )
        WHERE
            IDEMPRESA      = LI_IDEMPRESA AND
            IDLOCALESTOQUE = LI_IDLOCALESTOQUE AND
            IDPRODUTO      = LI_IDPRODUTO AND
            IDSUBPRODUTO   = LI_IDSUBPRODUTO AND
            DTMOVIMENTO    = LD_LASTESTOQUE;
            
        SELECT
            SUM(ESA.QTDATUALESTOQUE)
        INTO
            LDE_QTDESTOQUEATUAL
        FROM
            DBA.ESTOQUE_SALDO_ATUAL AS ESA
                JOIN DBA.ESTOQUE_CADASTRO_LOCAL AS ECL ON (
                    ESA.IDLOCALESTOQUE = ECL.IDLOCALESTOQUE
                )
        WHERE
                ESA.IDEMPRESA       = LI_IDEMPRESA      AND
                ESA.IDPRODUTO       = LI_IDPRODUTO      AND
                ESA.IDSUBPRODUTO    = LI_IDSUBPRODUTO   AND
                ECL.FLAGDISPONVENDA = 'T'               AND
                ECL.FLAGTROCAPROD   = 'F';
        IF LDE_QTDESTOQUEATUAL IS NULL THEN
            SET LDE_QTDESTOQUEATUAL = 0;
        END IF;
        SET LDE_QTDGIROSUGESTCOMPRA = COALESCE(UF_GETGIROESTOQUESUGESTCOMPRAS( LI_IDEMPRESA, LI_IDPRODUTO, LI_IDSUBPRODUTO ),0);
        IF LDE_QTDGIROSUGESTCOMPRA = 0 OR LDE_QTDESTOQUEATUAL = 0 THEN
            SET LDE_DIASESTOQUE = 0;
        ELSE
            SET LDE_DIASESTOQUE = CAST( LDE_QTDESTOQUEATUAL AS NUMERIC(12,3)) / ( CAST( LDE_QTDGIROSUGESTCOMPRA AS NUMERIC(12,3) ) / CAST( UF_GETDIASCALCGIROCOMPRAS() AS NUMERIC(12,3) ) );
        END IF;
        
        IF LDE_QTDCOMPRA IS NULL THEN
            SET LDE_QTDCOMPRA = 0;
        END IF;
        
        IF NOT EXISTS( SELECT 1 FROM DBA.ANALISE_COMPRA_DADOS_SUGESTAO_ATUAL WHERE IDEMPRESA = LI_IDEMPRESA AND IDPRODUTO = LI_IDPRODUTO AND IDSUBPRODUTO = LI_IDSUBPRODUTO ) THEN
            INSERT INTO DBA.ANALISE_COMPRA_DADOS_SUGESTAO_ATUAL (
                IDEMPRESA,
                IDPRODUTO,
                IDSUBPRODUTO,
                QTDATUALESTOQUE,
                QTDULTIMACOMPRA,
                DTULTIMACOMPRA,
                DTULTIMAVENDA,
                DIASESTOQUE,
                QTDGIROSUGESTCOMPRA
            ) VALUES (
                LI_IDEMPRESA,
                LI_IDPRODUTO,
                LI_IDSUBPRODUTO,
                LDE_QTDESTOQUEATUAL,
                LDE_QTDCOMPRA,
                LD_ULTCOMPRA,
                LD_ULTVENDA,
                LDE_DIASESTOQUE,
                LDE_QTDGIROSUGESTCOMPRA
            );
        ELSE
            -- Update dividido em 3 partes, pois nem sempre vai atualizar tudo.
            -- Isso reduzirá o custo de atualizacao e necessidade de REORG
            
            -- 1 - Atualiza saldo, dias de estoque e giro, que sao independentes que podem ser
            --     atualizados por outras operacoes, nao somente compra e venda
            UPDATE
                DBA.ANALISE_COMPRA_DADOS_SUGESTAO_ATUAL
            SET
                QTDATUALESTOQUE     = LDE_QTDESTOQUEATUAL,
                DIASESTOQUE         = LDE_DIASESTOQUE,
                QTDGIROSUGESTCOMPRA = LDE_QTDGIROSUGESTCOMPRA
            WHERE
                IDEMPRESA    = LI_IDEMPRESA 
            AND IDPRODUTO    = LI_IDPRODUTO 
            AND IDSUBPRODUTO = LI_IDSUBPRODUTO
            /* Alterar somente se necessario */
            AND (
                    COALESCE(QTDATUALESTOQUE    ,0) <> COALESCE(LDE_QTDESTOQUEATUAL    ,0)
                OR  COALESCE(DIASESTOQUE        ,0) <> COALESCE(LDE_DIASESTOQUE        ,0)
                OR  COALESCE(QTDGIROSUGESTCOMPRA,0) <> COALESCE(LDE_QTDGIROSUGESTCOMPRA,0)
            )
            ;
            
            -- 2 - Atualiza data da ultima venda... se for uma venda.
            IF LB_VENDA=TRUE THEN
                UPDATE
                    DBA.ANALISE_COMPRA_DADOS_SUGESTAO_ATUAL
                SET
                    DTULTIMAVENDA = LD_ULTVENDA
                WHERE
                    IDEMPRESA    = LI_IDEMPRESA
                AND IDPRODUTO    = LI_IDPRODUTO 
                AND IDSUBPRODUTO = LI_IDSUBPRODUTO
                AND (
                    COALESCE(DTULTIMAVENDA,'1900-01-01') <> COALESCE(LD_ULTVENDA,'1900-01-01')
                )
                ;
            END IF;
            
            -- 3 - Atualiza data da ultima compra... se for uma COMPRA
            IF LB_COMPRA=TRUE THEN
                UPDATE
                    DBA.ANALISE_COMPRA_DADOS_SUGESTAO_ATUAL
                SET
                    QTDULTIMACOMPRA = LDE_QTDCOMPRA,
                    DTULTIMAVENDA   = LD_ULTVENDA
                WHERE
                    IDEMPRESA    = LI_IDEMPRESA
                AND IDPRODUTO    = LI_IDPRODUTO 
                AND IDSUBPRODUTO = LI_IDSUBPRODUTO
                AND (
                    COALESCE(DTULTIMAVENDA,'1900-01-01') <> COALESCE(LD_ULTCOMPRA,'1900-01-01')
                    OR  COALESCE(QTDULTIMACOMPRA,0) <> COALESCE(LDE_QTDCOMPRA,0)
                );
            END IF;
        END IF;
    END IF;
END IF;
END
~

COMMIT
~

--
-- Script de INSERT com as regras atuais
--
INSERT INTO DBA.OPERACAO_INTERNA_CLASSIFICACAO (
    IDOPERACAO,
    TIPOENTRADASAIDA,
    TIPOCOI
)
SELECT
    O.IDOPERACAO,
    CASE
    WHEN
        (
            O.IDOPERACAO < 1000
            OR
            O.IDOPERACAO = 2000
        ) THEN
        'E'
    WHEN
        O.IDOPERACAO > 1000
    THEN
        'S'
    END AS TIPOENTRADASAIDA,
    
    CASE
        
    --
    -- BALANCO
    --
    WHEN
        O.IDOPERACAO = 2000
    THEN
        'BALANCO'
    
    --
    -- AVULSO
    --
    WHEN
        O.IDOPERACAO IN (80,1080)
    THEN
        'AVULSO'
        
    --
    -- COMPRA
    --
    WHEN
        O.IDOPERACAO < 1000
        AND
        (       
            O.TIPOCATEGORIA = 'C'
            OR
            (   
                O.TIPOCATEGORIA = 'D'
                AND
                O.FLAGESTORNONFE = 'T'
            )
        )
        OR
        -- Condicao do Gerencial
        O.TIPOMOVIMENTO = 'C'
    THEN
        'COMPRA'
    
    --
    -- DEVOLUCAO_COMPRA
    --
    WHEN
        (
            O.IDOPERACAO > 1000
            AND
            (
                O.TIPOCATEGORIA = 'D'
                AND
                O.FLAGESTORNONFE = 'F' 
                AND
                O.TIPOITEMCATEGORIA <> 'D12'
            )
        )
        OR
        -- Condicao do Gerencial
        (
            O.TIPOCATEGORIA='D'
            AND
            O.IDOPERACAO > 1000
        )
        
    THEN
        'DEVOLUCAO'
    
    --
    -- VENDA
    --
    WHEN
        O.IDOPERACAO > 1000
        AND
        (
            O.TIPOITEMCATEGORIA IN ('P1', 'D11', 'H8')
            OR
            (   (   (   (   
                            O.TIPOCATEGORIA = 'A'
                            OR 
                            O.TIPOITEMCATEGORIA='B2'
                        )
                        AND 
                        O.IDOPERACAO NOT IN (1090,3001)
                    )
                    OR
                    O.IDOPERACAO = 1095
                )
                AND
                O.TIPOITEMCATEGORIA NOT IN ('A11','A14')
            )
            OR
            (
                O.TIPOCATEGORIA = 'D' 
                AND
                O.FLAGESTORNONFE = 'T'
            )
            OR
            O.IDOPERACAO IN (1001,1300)
            OR
            -- Condicao do Gerencial
            O.TIPOMOVIMENTO = 'V'
        )
        
    THEN
        'VENDA'
    
    --
    -- DEVOLUCAO_VENDA
    --
    WHEN
        O.IDOPERACAO < 1000
        AND
        (
            O.TIPOITEMCATEGORIA = 'D11'
            OR
            (
                O.TIPOCATEGORIA = 'D'
                AND
                O.TIPOITEMCATEGORIA NOT IN ('D5', 'D6')
                AND
                O.FLAGESTORNONFE = 'F'
            )
            OR
            -- Condicao do Gerencial
            (
                O.TIPOMOVIMENTO = 'E'
                AND
                O.IDOPERACAO < 1000
                AND
                O.TIPOCATEGORIA='D'
            )
        )
    THEN
        'DEVOLUCAO'
        
    --
    -- BONIFICACAO
    --
    WHEN
        O.TIPOCATEGORIA = 'H'
        AND
        O.TIPOITEMCATEGORIA = 'H3'
    THEN
        'BONIFICACAO'
    
    --
    -- TRANSFERENCIA
    --
    WHEN
        O.TIPOITEMCATEGORIA IN ('F1','F4','F5','F6','F7')
        OR
        (
            O.TIPOCATEGORIA = 'D' 
            AND 
            O.TIPOITEMCATEGORIA = 'D12'
        )
    THEN
        'TRANSFERENCIA'
        
    ELSE
        'OUTROS'
        
    END AS TIPOCOI
FROM
    DBA.OPERACAO_INTERNA AS O
WHERE
    NOT EXISTS(
        SELECT
            OO.IDOPERACAO
        FROM
            DBA.OPERACAO_INTERNA_CLASSIFICACAO AS OO
        WHERE
            OO.IDOPERACAO = O.IDOPERACAO
    )
~
COMMIT
~