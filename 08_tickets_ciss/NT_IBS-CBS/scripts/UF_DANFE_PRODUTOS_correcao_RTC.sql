-- =====================================================================================
-- Script : UF_DANFE_PRODUTOS_correcao_RTC.sql
-- Objeto : DBA.UF_DANFE_PRODUTOS (função de tabela, SQL)
-- Banco  : DB2 11.5 (validado em NOPONTO, 30/11/2026)
-- Origem : NT 2026.010 v1.00 (DANFE Reforma Tributária); fichas P01, P02, P03, P11 e P17
--          de revisao_problemas_danfe_rtc.md
-- Execução: pelo Humano/DBA. Terminador de comando: cerquilha (ver comando abaixo)
--          db2 connect to <BANCO> user <USUARIO>
--          db2 -td<cerquilha> -vf UF_DANFE_PRODUTOS_correcao_RTC.sql
-- Rollback: UF_DANFE_PRODUTOS_rollback.sql (fonte original, extraído do catálogo em 30/11/2026)
-- -------------------------------------------------------------------------------------
-- Alterações
--   P01  IBSCBS_VIBSMUN lia o caminho de pIBSMun (alíquota) e passa a ler vIBSMun (valor).
--   P02  IBSCBS_PIBSUF, IBSCBS_PIBSMUN e IBSCBS_PCBS: DECIMAL(13,2) -> DECIMAL(13,4).
--        O DB2 truncava (0.1250 -> 0,12; 0.0050 -> 0,00).
--   P03  Novas colunas IBSCBS_PALIQEFETUF, IBSCBS_PALIQEFETMUN, IBSCBS_PALIQEFETCBS
--        (gRed/pAliqEfet por tributo). Ficam NULL quando o grupo gRed não existe, e
--        0,0000 é preservado. Para o DANFE: COALESCE(PALIQEFETxx, Pxx).
--   P11  Novas colunas IS_VBCIS, IS_PIS e IS_VIS (grupo imposto/IS do item).
--   P17  Nova coluna IBSCBS_CST (imposto/IBSCBS/CST), mantida como texto (preserva zeros).
-- Compatibilidade
--   * Colunas novas só no FIM do RETURNS TABLE; nomes e ordem das existentes mantidos.
--   * Muda só a escala das 3 alíquotas (2 -> 4 casas). DataWindows que formatam com
--     '990.00' continuam funcionando e exibindo 2 casas até o SRD ser ajustado (P02).
--   * Nenhuma view, rotina ou pacote do banco depende desta função (SYSCAT.*DEP em
--     NOPONTO). Os consumidores são os DataWindows do PowerBuilder (d_danfe_*).
--   * CREATE OR REPLACE preserva os privilégios EXECUTE existentes.
-- Pendências
--   * Os caminhos de gRed e IS foram montados conforme o leiaute RTC e testados só com
--     XML sintético, porque a base não tem nota com esses grupos. Conferir no MOC vigente.
-- =====================================================================================

-- [ANTES] Conferência opcional: anote o retorno atual de uma nota RTC.
-- SELECT PROD_NITEM, IBSCBS_PIBSUF, IBSCBS_VIBSUF, IBSCBS_PIBSMUN, IBSCBS_VIBSMUN, IBSCBS_PCBS, IBSCBS_VCBS
--   FROM TABLE(DBA.UF_DANFE_PRODUTOS(<IDEMPRESA>, <IDPLANILHA>)) T

CREATE OR REPLACE FUNCTION DBA.UF_DANFE_PRODUTOS (
    AI_IDEMPRESA        INTEGER,
    AI_IDPLANILHA       INTEGER
) RETURNS TABLE (
    IDEMPRESA           INTEGER,
    IDPLANILHA          INTEGER,
    PROD_NITEM          INTEGER,
    PROD_CPROD          VARCHAR(60),
    PROD_CEAN           VARCHAR(60),
    PROD_XPROD          VARCHAR(120),
    PROD_NCM            VARCHAR(8),
    PROD_NVE            VARCHAR(120),
    PROD_CEST           VARCHAR(8),
    PROD_EXTIPI         INTEGER,
    PROD_CFOP           INTEGER,
    PROD_UCOM           VARCHAR(6),
    PROD_QCOM           DECIMAL(11,4),
    PROD_VUNCOM         DECIMAL(19,10),
    PROD_VPROD          DECIMAL(13,2),
    PROD_CEANTRIB       VARCHAR(14),
    PROD_UTRIB          VARCHAR(6),
    PROD_QTRIB          DECIMAL(11,4),
    PROD_VUNTRIB        DECIMAL(19,10),
    PROD_VFRETE         DECIMAL(13,2),
    PROD_VSEG           DECIMAL(13,2),
    PROD_VDESC          DECIMAL(13,2),
    PROD_VOUTRO         DECIMAL(13,2),
    PROD_INDTOT         INTEGER,
    PROD_INFADPROD      VARCHAR(500),
    ICMS_ORIG           INTEGER,
    ICMS_CST            INTEGER,
    ICMS_CSOSN          INTEGER,
    ICMS_XCST           VARCHAR(8),
    ICMS_MODBC          INTEGER,
    ICMS_VBC            DECIMAL(13,2),
    ICMS_PICMS          DECIMAL(13,2),
    ICMS_VICMS          DECIMAL(13,2),
    ICMS_PREDBC         DECIMAL(13,2),
    ICMS_MODBCST        INTEGER,
    ICMS_PMVAST         DECIMAL(13,2),
    ICMS_PREDBCST       DECIMAL(13,2),
    ICMS_VBCST          DECIMAL(13,2),
    ICMS_PICMSST        DECIMAL(13,2),
    ICMS_VICMSST        DECIMAL(13,2),
    ICMS_PCREDSN        DECIMAL(13,2),
    ICMS_VCREDICMSSN    DECIMAL(13,2),
    IPI_CST             INTEGER,
    IPI_VBC             DECIMAL(13,2),
    IPI_PIPI            DECIMAL(13,2),
    IPI_QUNID           DECIMAL(13,2),
    IPI_VUNID           DECIMAL(13,2),
    IPI_VIPI            DECIMAL(13,2),
    PIS_CST             INTEGER,
    PIS_VBC             DECIMAL(13,2),
    PIS_PPIS            DECIMAL(13,2),
    PIS_QBCPROD         DECIMAL(13,2),
    PIS_VALIQPROD       DECIMAL(13,2),
    PIS_VPIS            DECIMAL(13,2),
    COFINS_CST          INTEGER,
    COFINS_VBC          DECIMAL(13,2),
    COFINS_QBCPROD      DECIMAL(13,2),
    COFINS_VALIQPROD    DECIMAL(13,2),
    COFINS_PCOFINS      DECIMAL(13,2),
    COFINS_VCOFINS      DECIMAL(13,2),
    OBSCONT_XTEXTO      VARCHAR(60),
    OBSFISCO_XTEXTO     VARCHAR(60),
    IBSCBS_cClassTrib   VARCHAR(8),
    IBSCBS_VBC          DECIMAL(13,2),
    IBSCBS_PIBSUF       DECIMAL(13,4),
    IBSCBS_VIBSUF       DECIMAL(13,2),
    IBSCBS_PIBSMUN      DECIMAL(13,4),
    IBSCBS_VIBSMUN      DECIMAL(13,2),
    IBSCBS_PCBS         DECIMAL(13,4),
    IBSCBS_VCBS         DECIMAL(13,2),
    IBSCBS_CST          VARCHAR(3),
    IBSCBS_PALIQEFETUF  DECIMAL(13,4),
    IBSCBS_PALIQEFETMUN DECIMAL(13,4),
    IBSCBS_PALIQEFETCBS DECIMAL(13,4),
    IS_VBCIS            DECIMAL(13,2),
    IS_PIS              DECIMAL(13,4),
    IS_VIS              DECIMAL(13,2)

)RETURN
    (SELECT
        NOTA_FISCAL_ELETRONICA_XML.IDEMPRESA,
        NOTA_FISCAL_ELETRONICA_XML.IDPLANILHA,
        PRODUTO.PROD_NITEM,
        PRODUTO.PROD_CPROD,
        PRODUTO.PROD_CEAN,
        PRODUTO.PROD_XPROD,
        PRODUTO.PROD_NCM,
        NVE.PROD_NVE AS PROD_NVE,
        PRODUTO.PROD_CEST,
        PRODUTO.PROD_EXTIPI,
        PRODUTO.PROD_CFOP,
        PRODUTO.PROD_UCOM,
        PRODUTO.PROD_QCOM,
        PRODUTO.PROD_VUNCOM,
        PRODUTO.PROD_VPROD,
        PRODUTO.PROD_CEANTRIB,
        PRODUTO.PROD_UTRIB,
        PRODUTO.PROD_QTRIB,
        PRODUTO.PROD_VUNTRIB,
        PRODUTO.PROD_VFRETE,
        PRODUTO.PROD_VSEG,
        PRODUTO.PROD_VDESC,
        PRODUTO.PROD_VOUTRO,
        PRODUTO.PROD_INDTOT,
        PRODUTO.PROD_INFADPROD,
        PRODUTO.ICMS_ORIG,
        PRODUTO.ICMS_CST,
        PRODUTO.ICMS_CSOSN,
        (
            COALESCE(TRIM(CAST(PRODUTO.ICMS_ORIG AS CHAR(2)) ), '') ||
            CASE
                WHEN ( NOT COALESCE(PRODUTO.ICMS_CSOSN, -1) = -1 ) THEN
                    RPAD(COALESCE( TRIM( CAST(PRODUTO.ICMS_CSOSN AS CHAR(3)) ), ''), 3, '0')
                WHEN ( NOT COALESCE(PRODUTO.ICMS_CST, -1) = -1 ) THEN
                    RPAD(COALESCE( TRIM( CAST(PRODUTO.ICMS_CST   AS CHAR(3)) ), ''), 2, '0')
            END
        ) AS ICMS_XCST,
        PRODUTO.ICMS_MODBC,
        PRODUTO.ICMS_VBC,
        PRODUTO.ICMS_PICMS,
        PRODUTO.ICMS_VICMS,
        PRODUTO.ICMS_PREDBC,
        PRODUTO.ICMS_MODBCST,
        PRODUTO.ICMS_PMVAST,
        PRODUTO.ICMS_PREDBCST,
        PRODUTO.ICMS_VBCST,
        PRODUTO.ICMS_PICMSST,
        PRODUTO.ICMS_VICMSST,
        PRODUTO.ICMS_PCREDSN,
        PRODUTO.ICMS_VCREDICMSSN,
        PRODUTO.IPI_CST,
        PRODUTO.IPI_VBC,
        PRODUTO.IPI_PIPI,
        PRODUTO.IPI_QUNID,
        PRODUTO.IPI_VUNID,
        PRODUTO.IPI_VIPI,
        PRODUTO.PIS_CST,
        PRODUTO.PIS_VBC,
        PRODUTO.PIS_PPIS,
        PRODUTO.PIS_QBCPROD,
        PRODUTO.PIS_VALIQPROD,
        PRODUTO.PIS_VPIS,
        PRODUTO.COFINS_CST,
        PRODUTO.COFINS_VBC,
        PRODUTO.COFINS_QBCPROD,
        PRODUTO.COFINS_VALIQPROD,
        PRODUTO.COFINS_PCOFINS,
        PRODUTO.COFINS_VCOFINS,
        PRODUTO.OBSCONT_XTEXTO,
        PRODUTO.OBSFISCO_XTEXTO,
		PRODUTO.IBSCBS_cClassTrib,
		PRODUTO.IBSCBS_VBC,
		PRODUTO.IBSCBS_PIBSUF,
		PRODUTO.IBSCBS_VIBSUF,
		PRODUTO.IBSCBS_PIBSMUN,
		PRODUTO.IBSCBS_VIBSMUN,
		PRODUTO.IBSCBS_PCBS,
		PRODUTO.IBSCBS_VCBS,
		PRODUTO.IBSCBS_CST,
		PRODUTO.IBSCBS_PALIQEFETUF,
		PRODUTO.IBSCBS_PALIQEFETMUN,
		PRODUTO.IBSCBS_PALIQEFETCBS,
		PRODUTO.IS_VBCIS,
		PRODUTO.IS_PIS,
		PRODUTO.IS_VIS
    FROM
        DBA.NOTA_FISCAL_ELETRONICA_XML AS NOTA_FISCAL_ELETRONICA_XML,
        XMLTABLE (XMLNAMESPACES(DEFAULT 'http://www.portalfiscal.inf.br/nfe'), '$dados//(NFe/infNFe/det)' PASSING DADOSXML AS "dados"
        COLUMNS
            PROD_NITEM          INTEGER         PATH '@nItem',
            PROD_CPROD          VARCHAR(60)     PATH 'prod/cProd',
            PROD_CEAN           VARCHAR(60)     PATH 'prod/cEAN',
            PROD_XPROD          VARCHAR(120)    PATH 'prod/xProd',
            PROD_NCM            VARCHAR(8)      PATH 'prod/NCM',
            PROD_CEST           VARCHAR(8)      PATH 'prod/CEST',
            PROD_EXTIPI         INTEGER         PATH 'prod/EXTIPI',
            PROD_CFOP           INTEGER         PATH 'prod/CFOP',
            PROD_UCOM           VARCHAR(6)      PATH 'prod/uCom',
            PROD_QCOM           DECIMAL(11,4)   PATH 'prod/qCom',
            PROD_VUNCOM         DECIMAL(19,10)   PATH 'prod/vUnCom',
            PROD_VPROD          DECIMAL(13,2)   PATH 'prod/vProd',
            PROD_CEANTRIB       VARCHAR(14)     PATH 'prod/cEANTrib',
            PROD_UTRIB          VARCHAR(6)      PATH 'prod/uTrib',
            PROD_QTRIB          DECIMAL(11,4)   PATH 'prod/qTrib',
            PROD_VUNTRIB        DECIMAL(19,10)   PATH 'prod/vUnTrib',
            PROD_VFRETE         DECIMAL(13,2)   PATH 'prod/vFrete',
            PROD_VSEG           DECIMAL(13,2)   PATH 'prod/vSeg',
            PROD_VDESC          DECIMAL(13,2)   PATH 'prod/vDesc',
            PROD_VOUTRO         DECIMAL(13,2)   PATH 'prod/vOutro',
            PROD_INDTOT         INTEGER         PATH 'prod/indTot',
            PROD_INFADPROD      VARCHAR(500)    PATH 'infAdProd',
            ICMS_ORIG           INTEGER         PATH 'imposto/ICMS//orig',
            ICMS_CST            INTEGER         PATH 'imposto/ICMS//CST',
            ICMS_CSOSN          INTEGER         PATH 'imposto/ICMS//CSOSN',
            ICMS_MODBC          INTEGER         PATH 'imposto/ICMS//modBC',
            ICMS_VBC            DECIMAL(13,2)   PATH 'imposto/ICMS//vBC',
            ICMS_PICMS          DECIMAL(13,2)   PATH 'imposto/ICMS//pICMS',
            ICMS_VICMS          DECIMAL(13,2)   PATH 'imposto/ICMS//vICMS',
            ICMS_PREDBC         DECIMAL(13,2)   PATH 'imposto/ICMS//pRedBC',
            ICMS_MODBCST        INTEGER         PATH 'imposto/ICMS//modBCST',
            ICMS_PMVAST         DECIMAL(13,2)   PATH 'imposto/ICMS//pMVAST',
            ICMS_PREDBCST       DECIMAL(13,2)   PATH 'imposto/ICMS//pRedBCST',
            ICMS_VBCST          DECIMAL(13,2)   PATH 'imposto/ICMS//vBCST',
            ICMS_PICMSST        DECIMAL(13,2)   PATH 'imposto/ICMS//pICMSST',
            ICMS_VICMSST        DECIMAL(13,2)   PATH 'imposto/ICMS//vICMSST',
            ICMS_PCREDSN        DECIMAL(13,2)   PATH 'imposto/ICMS//pCredSN',
            ICMS_VCREDICMSSN    DECIMAL(13,2)   PATH 'imposto/ICMS//vCredICMSSN',
            IPI_CST             INTEGER         PATH 'imposto/IPI//CST',
            IPI_VBC             DECIMAL(13,2)   PATH 'imposto/IPI//vBC',
            IPI_PIPI            DECIMAL(13,2)   PATH 'imposto/IPI//pIPI',
            IPI_QUNID           DECIMAL(13,2)   PATH 'imposto/IPI//qUnid',
            IPI_VUNID           DECIMAL(13,2)   PATH 'imposto/IPI//vUnid',
            IPI_VIPI            DECIMAL(13,2)   PATH 'imposto/IPI//vIPI',
            PIS_CST             INTEGER         PATH 'imposto/PIS//CST',
            PIS_VBC             DECIMAL(13,2)   PATH 'imposto/PIS//vBC',
            PIS_PPIS            DECIMAL(13,2)   PATH 'imposto/PIS//pPIS',
            PIS_QBCPROD         DECIMAL(13,2)   PATH 'imposto/PIS//qBCProd',
            PIS_VALIQPROD       DECIMAL(13,2)   PATH 'imposto/PIS//vAliqProd',
            PIS_VPIS            DECIMAL(13,2)   PATH 'imposto/PIS//vPIS',
            COFINS_CST          INTEGER         PATH 'imposto/COFINS//CST',
            COFINS_VBC          DECIMAL(13,2)   PATH 'imposto/COFINS//vBC',
            COFINS_QBCPROD      DECIMAL(13,2)   PATH 'imposto/COFINS//qBCProd',
            COFINS_VALIQPROD    DECIMAL(13,2)   PATH 'imposto/COFINS//vAliqProd',
            COFINS_PCOFINS      DECIMAL(13,2)   PATH 'imposto/COFINS//pCOFINS',
            COFINS_VCOFINS      DECIMAL(13,2)   PATH 'imposto/COFINS//vCOFINS',
            OBSCONT_XTEXTO      VARCHAR(60)     PATH 'obsItem/obsCont//xTexto',
            OBSFISCO_XTEXTO     VARCHAR(60)     PATH 'obsItem/obsFisco//xTexto',
            IBSCBS_CCLASSTRIB   VARCHAR(8)      PATH 'imposto/IBSCBS/cClassTrib',
            IBSCBS_VBC          DECIMAL(13,2)   PATH 'imposto/IBSCBS//vBC',
            IBSCBS_PIBSUF       DECIMAL(13,4)   PATH 'imposto/IBSCBS//pIBSUF',
            IBSCBS_VIBSUF       DECIMAL(13,2)   PATH 'imposto/IBSCBS//vIBSUF',
            IBSCBS_PIBSMUN      DECIMAL(13,4)   PATH 'imposto/IBSCBS//pIBSMun',
            IBSCBS_VIBSMUN      DECIMAL(13,2)   PATH 'imposto/IBSCBS//vIBSMun',
            IBSCBS_PCBS         DECIMAL(13,4)   PATH 'imposto/IBSCBS//pCBS',
            IBSCBS_VCBS         DECIMAL(13,2)   PATH 'imposto/IBSCBS//vCBS',
            IBSCBS_CST          VARCHAR(3)      PATH 'imposto/IBSCBS/CST',
            IBSCBS_PALIQEFETUF  DECIMAL(13,4)   PATH 'imposto/IBSCBS/gIBSCBS/gIBSUF/gRed/pAliqEfet',
            IBSCBS_PALIQEFETMUN DECIMAL(13,4)   PATH 'imposto/IBSCBS/gIBSCBS/gIBSMun/gRed/pAliqEfet',
            IBSCBS_PALIQEFETCBS DECIMAL(13,4)   PATH 'imposto/IBSCBS/gIBSCBS/gCBS/gRed/pAliqEfet',
            IS_VBCIS            DECIMAL(13,2)   PATH 'imposto/IS/vBCIS',
            IS_PIS              DECIMAL(13,4)   PATH 'imposto/IS/pIS',
            IS_VIS              DECIMAL(13,2)   PATH 'imposto/IS/vIS'

    ) AS PRODUTO
            LEFT JOIN
                    (SELECT
                            PRODUTO.PROD_CPROD,
                            LISTAGG(NVE.PROD_NVE, ', ') as PROD_NVE
					FROM DBA.NOTA_FISCAL_ELETRONICA_XML AS NOTA_FISCAL_ELETRONICA_XML,
					                             XMLTABLE (XMLNAMESPACES(DEFAULT 'http://www.portalfiscal.inf.br/nfe'), '$dados//(NFe/infNFe/det)' PASSING DADOSXML AS "dados"
					                             COLUMNS
					                                            PROD_CPROD          VARCHAR(60)     PATH 'prod/cProd') AS PRODUTO
					                             LEFT JOIN XMLTABLE (XMLNAMESPACES(DEFAULT 'http://www.portalfiscal.inf.br/nfe'), '$dados//(NFe/infNFe/det/prod/NVE)' PASSING DADOSXML AS "dados"
					                             COLUMNS
					                                            PROD_NVE          VARCHAR(120)     PATH 'text()',
					                                            PROD_CPROD          VARCHAR(60)     PATH '../cProd') AS NVE
					                             ON(PRODUTO.PROD_CPROD = NVE.PROD_CPROD)
                    WHERE
                            NOTA_FISCAL_ELETRONICA_XML.IDEMPRESA  = AI_IDEMPRESA AND
                             NOTA_FISCAL_ELETRONICA_XML.IDPLANILHA = AI_IDPLANILHA
                    GROUP BY PRODUTO.PROD_CPROD) AS NVE
            ON(NVE.PROD_CPROD= PRODUTO.PROD_CPROD)
WHERE
    NOTA_FISCAL_ELETRONICA_XML.IDEMPRESA  = AI_IDEMPRESA AND
    NOTA_FISCAL_ELETRONICA_XML.IDPLANILHA = AI_IDPLANILHA)#

-- [DEPOIS] Validação (só SELECT)
-- 1) Função recriada e com as colunas novas (esperado: 77 colunas de retorno; antes eram 70):
SELECT COUNT(*) AS QTD_COLUNAS_RETORNO
  FROM SYSCAT.ROUTINEPARMS
 WHERE ROUTINESCHEMA = 'DBA'
   AND SPECIFICNAME = (SELECT SPECIFICNAME FROM SYSCAT.ROUTINES
                        WHERE ROUTINESCHEMA = 'DBA' AND ROUTINENAME = 'UF_DANFE_PRODUTOS')
   AND ROWTYPE = 'R'#

-- 2) Privilégios mantidos:
SELECT GRANTEE, EXECUTEAUTH
  FROM SYSCAT.ROUTINEAUTH
 WHERE SCHEMA = 'DBA'
   AND SPECIFICNAME = (SELECT SPECIFICNAME FROM SYSCAT.ROUTINES
                        WHERE ROUTINESCHEMA = 'DBA' AND ROUTINENAME = 'UF_DANFE_PRODUTOS')#
