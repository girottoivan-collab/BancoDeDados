--
-- CISS-193153 - Ajustes sobre o script de INSERT da Proposta Operacoes.sql
--  1) D3 passa a ser desconsiderada como DEVOLUCAO de venda (a SP vigente em producao exclui D3 em QTDDEVVENDA/VALDEVVENDA)
--  2) D12 (transferencia) e testada ANTES das regras de DEVOLUCAO. Sem isso o D12 cai em DEVOLUCAO (clausulas
--     'Condicao do Gerencial'), diferente da SP vigente, que exclui D12 de devolucao e a trata como transferencia.
--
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
    -- TRANSFERENCIA D12 (antes das devolucoes)
    --
    WHEN
        O.TIPOCATEGORIA = 'D'
        AND
        O.TIPOITEMCATEGORIA = 'D12'
    THEN
        'TRANSFERENCIA'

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
                O.TIPOITEMCATEGORIA NOT IN ('D3', 'D5', 'D6')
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