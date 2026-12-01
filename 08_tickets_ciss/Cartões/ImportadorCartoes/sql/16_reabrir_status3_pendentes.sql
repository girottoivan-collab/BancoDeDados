-- Reabrir TODOS os registros com STATUS=3 para nova comparacao pela SP V8.
-- Executar MANUALMENTE no ambiente desejado, em conexao dedicada sem trabalho pendente.
-- Parar o agendamento da SP e da importacao antes de executar. Terminador: @.
-- Nenhum CALL da SP e feito por este arquivo; instalar a V8 antes de reprocessar.
-- ID e GENERATED ALWAYS: sao gerados NOVOS IDs na entrada, sem ALTER TABLE.
-- Preserva dados da venda, valor bruto, data de importacao, arquivo, aba e linha.
-- Nao apaga CARTOES_IMPORTACAO e nao modifica CLW_RETORNO_CONTAS_RECEBER.
-- Conflitos de origem/locks/gravacao cancelam a operacao inteira; nao ha movimento parcial.
-- #SET TERMINATOR @

-- Conferencia inicial.
SELECT COUNT(*) AS QUANTIDADE_STATUS3
FROM TMP.CARTOES_MOVIMENTO_PROCESSADOS
WHERE STATUS = 3
WITH UR
@

BEGIN
    DECLARE V_TIMEOUT INTEGER;
    DECLARE V_CONTROLE INTEGER DEFAULT 0;
    DECLARE V_TOTAL BIGINT DEFAULT 0;
    DECLARE V_INSERIDOS BIGINT DEFAULT 0;
    DECLARE V_REMOVIDOS BIGINT DEFAULT 0;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET CURRENT LOCK TIMEOUT = V_TIMEOUT;
        RESIGNAL;
    END;

    SET V_TIMEOUT = CURRENT LOCK TIMEOUT;
    SET CURRENT LOCK TIMEOUT = 0;

    -- Reservar a linha de controle ate o COMMIT, sem mudar seu estado/historico.
    -- Uma chamada da SP concorrente nao consegue reservar a rotina e sai sem esperar.
    UPDATE TMP.CARTOES_PROCESSAMENTO_CONTROLE
       SET EM_EXECUCAO = EM_EXECUCAO
     WHERE ROTINA = 'SP_PROCESSAR_CARTOES_MOVIMENTO' AND EM_EXECUCAO = 'N';
    GET DIAGNOSTICS V_CONTROLE = ROW_COUNT;
    IF V_CONTROLE <> 1 THEN
        SIGNAL SQLSTATE '75020' SET MESSAGE_TEXT = 'SP em execucao ou checkpoint indisponivel; nao reabrir agora.';
    END IF;

    SELECT COUNT(*) INTO V_TOTAL
      FROM TMP.CARTOES_MOVIMENTO_PROCESSADOS
     WHERE STATUS = 3
      WITH RR;

    -- Nao sobrescrever uma origem que ja esteja pendente; exigir revisao do conflito.
    IF EXISTS (
        SELECT 1
          FROM TMP.CARTOES_MOVIMENTO_PROCESSADOS AS P
          JOIN TMP.CARTOES_MOVIMENTO AS M
            ON M.ARQUIVO_HASH = P.ARQUIVO_HASH AND M.ABA = P.ABA AND M.LINHA = P.LINHA
         WHERE P.STATUS = 3
    ) THEN
        SIGNAL SQLSTATE '75021' SET MESSAGE_TEXT = 'Ha status 3 com mesma origem ja pendente; nada foi movido.';
    END IF;

    INSERT INTO TMP.CARTOES_MOVIMENTO (
        ESTABELECIMENTO, CNPJ, AUTORIZACAO, NSU, NUMERO_MAQUINA,
        DTMOVIMENTO, VALOR_BRUTO, ARQUIVO_HASH, ABA, LINHA, IMPORTADO_EM
    )
    SELECT ESTABELECIMENTO, CNPJ, AUTORIZACAO, NSU, NUMERO_MAQUINA,
           DTMOVIMENTO, VALOR_BRUTO, ARQUIVO_HASH, ABA, LINHA, IMPORTADO_EM
      FROM TMP.CARTOES_MOVIMENTO_PROCESSADOS
     WHERE STATUS = 3;
    GET DIAGNOSTICS V_INSERIDOS = ROW_COUNT;
    IF V_INSERIDOS <> V_TOTAL THEN
        SIGNAL SQLSTATE '75022' SET MESSAGE_TEXT = 'Quantidade inserida diferente da selecionada; operacao desfeita.';
    END IF;

    DELETE FROM TMP.CARTOES_MOVIMENTO_PROCESSADOS WHERE STATUS = 3;
    GET DIAGNOSTICS V_REMOVIDOS = ROW_COUNT;
    IF V_REMOVIDOS <> V_INSERIDOS THEN
        SIGNAL SQLSTATE '75023' SET MESSAGE_TEXT = 'Quantidade removida diferente da inserida; operacao desfeita.';
    END IF;

    COMMIT;
    SET CURRENT LOCK TIMEOUT = V_TIMEOUT;
END
@

-- Conferencia final: status 3 deve ficar zerado; os demais status permanecem.
SELECT STATUS, COUNT(*) AS QUANTIDADE
FROM TMP.CARTOES_MOVIMENTO_PROCESSADOS
GROUP BY STATUS
ORDER BY STATUS
WITH UR
@
SELECT COUNT(*) AS TOTAL_PENDENTES FROM TMP.CARTOES_MOVIMENTO WITH UR
@
