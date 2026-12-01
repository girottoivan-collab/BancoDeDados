# CISS-192088 — Revalidação da arquitetura e DER

Revisão: 04/11/2026. Fontes: [escopo e SQL atualizados](CISS-192088.sql), [visão GP-6439](GP-6439%20-%20Integra%C3%A7%C3%A3o%20TagSell%20V2.pdf), versão 1.0 de 15/09/2026. [DER independente](CISS-192088_DER.mmd).

## 1. Parecer de arquitetura

**A separação entre metadados no DB2 e JSON no Oracle Storage está coerente com o novo escopo. A modelagem é uma base adequada, mas o fluxo de recuperação e limpeza ainda precisa de ajustes antes da aprovação para implantação.**

O arquivo foi alterado para remover o BLOB, identificar o objeto por namespace/bucket/chave, registrar seu ciclo de exclusão e apresentar uma rotina de retenção. Isso resolve a principal mudança de arquitetura. O ponto crítico passa a ser a consistência entre dois sistemas: uma transação DB2 não confirma nem desfaz automaticamente uma operação no Storage.

Os bloqueios principais são: recuperação de arquivos presos em `PENDENTE_EXCLUSAO`; recuperação durável quando o upload não ganha metadado e a compensação também falha; persistência de sucesso por objeto antes da exclusão do agregado; proteção contra concorrência e novas gravações durante a limpeza; e separação da migration executável do texto explicativo e da rotina operacional.

Validação estática, sem executar DDL, Liquibase, scheduler ou chamadas ao Storage. A versão/edição do DB2, configuração do bucket e implementação Java não foram fornecidas. Nesta revisão, o escopo atualizado no arquivo tem precedência sobre a análise anterior; a visão continua como contexto funcional do projeto. As referências de página ao PDF usam a posição física, não a numeração impressa.

## 2. Objetivo e mudança de escopo

O GP-6439 adequa a integração à TagSell V2 por middleware Java, preservando o fluxo V1. O CISSPoder seleciona os produtos e o middleware consulta a configuração V2 da empresa, envia produtos, envia cartazes somente após sucesso dos produtos e retorna o resultado. O log técnico serve ao suporte, sem exigir uma nova tela de monitoramento no CISSPoder.

O CISS-192088 agora se concentra na auditoria dessa exportação: guardar empresa, usuário, tipo de preço, quantidades e resultados no schema `TAGSELL`, mantendo o JSON sanitizado exclusivamente no Oracle Storage. O banco guarda referências suficientes para localizar o objeto e coordenar sua remoção.

| Aspecto | Proposta anterior | Proposta atual | Revalidação |
|---|---|---|---|
| Conteúdo JSON | `ARQUIVO BLOB(10M)` no DB2 | Objeto externo; sem BLOB/CLOB nas três tabelas | Aderente ao novo escopo. O limite antigo de 10M deixa de existir no DDL. |
| Localização do arquivo | Identificador do registro | Namespace, bucket e chave do objeto | Identidade lógica explícita; endpoint/região e eventual versão precisam do contrato operacional. |
| Metadados | Data e vínculo | MIME, tamanho, hash opcional, status, data e erro de exclusão | Evolução positiva. |
| Falha após upload | Sem protocolo explícito | Exclusão compensatória do objeto | Intenção correta, recuperação incompleta em caso de falha da compensação ou interrupção do processo. |
| Retenção | Mínimo de 30 dias na visão | Vencimento após 30 dias desde `REQUISICAO.DTREGISTRO` | Regra local agora explícita; confirmar compatibilidade com comunicações/arquivos produzidos tardiamente. |
| Limpeza | Não detalhada | Storage primeiro, DB2 depois; erro conserva referência | Ordem correta; faltam estados recuperáveis e confirmação persistida por objeto. |
| Implantação | DDL isolado | Bloco Liquibase dentro de documento misto | Necessita extração para arquivo de migration antes de execução. |

## 3. DER atual

Todas as entidades pertencem ao schema `TAGSELL`. O Oracle Storage é um sistema externo e não participa das FKs do banco; o diagrama físico inclui somente as tabelas declaradas.

```mermaid
erDiagram
    REQUISICAO ||--o{ REQUISICAO_LOTE : possui
    REQUISICAO ||--o{ REQUISICAO_ARQUIVO : referencia

    REQUISICAO {
        BIGINT IDREQUISICAO PK "NOT NULL; IDENTITY"
        INTEGER IDEMPRESA "NOT NULL; sem FK declarada"
        INTEGER IDUSUARIO "NOT NULL; sem FK declarada"
        VARCHAR(30) TPPRECO "NOT NULL"
        INTEGER QTPRODUTO "NOT NULL; maior que zero"
        VARCHAR(20) STATUS "NOT NULL; dominio livre"
        TIMESTAMP DTREGISTRO "NOT NULL; DEFAULT CURRENT TIMESTAMP"
    }
    REQUISICAO_LOTE {
        BIGINT IDREQUISICAOLOTE PK "NOT NULL; IDENTITY"
        BIGINT IDREQUISICAO FK,UK "NOT NULL; UK composta com NRLOTE"
        INTEGER NRLOTE UK "NOT NULL; maior que zero"
        INTEGER QTOFERTA "NOT NULL"
        VARCHAR(20) STATUS "NOT NULL; dominio livre"
        TIMESTAMP DTENVIO "NULL permitido"
        SMALLINT CDHTTP "NULL permitido"
        VARCHAR(2000) DSMOTIVO_ERRO "NULL permitido"
    }
    REQUISICAO_ARQUIVO {
        BIGINT IDREQUISICAOARQUIVO PK "NOT NULL; IDENTITY"
        BIGINT IDREQUISICAO FK "NOT NULL; sem UNIQUE"
        VARCHAR(255) DSNAMESPACE UK "NOT NULL; UK composta do objeto"
        VARCHAR(255) DSBUCKET UK "NOT NULL; UK composta do objeto"
        VARCHAR(1024) DSCHAVEOBJETO UK "NOT NULL; UK composta do objeto"
        VARCHAR(100) DSMIMETYPE "NOT NULL"
        BIGINT QTTAMANHOARQUIVO "NOT NULL; maior ou igual a zero"
        VARCHAR(128) DSHASHARQUIVO "NULL permitido"
        VARCHAR(30) STATUS "NOT NULL; dominio livre"
        TIMESTAMP DTREGISTRO "NOT NULL; DEFAULT CURRENT TIMESTAMP"
        TIMESTAMP DTEXCLUSAO "NULL permitido"
        VARCHAR(2000) DSMOTIVO_ERRO "NULL permitido"
    }
```

PK: chave primária; FK: chave estrangeira; UK: chave única. No lote, a UK é o par `(IDREQUISICAO, NRLOTE)`. No arquivo, a UK é a tripla `(DSNAMESPACE, DSBUCKET, DSCHAVEOBJETO)`. Nenhuma dessas colunas é única isoladamente.

| Relação | Cardinalidade garantida | Observação |
|---|---|---|
| Requisição → lote | 1 : 0..N | Cada lote exige uma requisição; o cabeçalho pode existir sem lote. |
| Requisição → arquivo | 1 : 0..N | Cada metadado exige uma requisição; vários objetos diferentes podem pertencer ao mesmo cabeçalho. |
| Metadado → objeto externo | Vínculo lógico, sem integridade referencial física | A UK evita registrar a mesma tripla duas vezes, mas não comprova existência, conteúdo ou exclusão do objeto. |
| Lote → arquivo | Sem relação direta | Não há identificação do conteúdo de cada lote ou tentativa. |
| Empresa/usuário → requisição | Sem FK declarada | Existência e escopo desses identificadores dependem de outros componentes. |

A referência a múltiplos objetos na rotina é compatível com 0..N arquivos. Se houver apenas um JSON por requisição, é necessário decidir se essa cardinalidade deve ser limitada por uma UK na FK.

## 4. Avaliação das entidades

### REQUISICAO

Cabeçalho de auditoria, com identidade técnica, origem, tipo de preço, quantidade, status e data inicial. `QTPRODUTO > 0` é validado. `DTREGISTRO` passa a ser a âncora explícita de retenção.

Continua sem motivo de erro no cabeçalho. Uma falha de configuração, geração do JSON ou upload pode ocorrer sem lote ou arquivo; apenas mudar o status não preserva o motivo. Registrar o motivo no cabeçalho, em evento associado ou em log externo durável e correlacionado. Se a auditoria abranger listas vazias rejeitadas, o `CHECK` atual não permite registrá-las aqui.

### REQUISICAO_LOTE

A PK, FK e UK por requisição/número são coerentes. `NRLOTE > 0` não exige sequência sem lacunas. `QTOFERTA` ainda aceita zero e valores negativos; incluir validação conforme o contrato de negócio.

Há um único resultado de envio por lote, sem operação `PRODUTOS`/`CARTAZES` ou número da tentativa. Permanece a lacuna de rastreabilidade entre as duas chamadas obrigatórias da visão. Resolver por tipo de comunicação e resultados separados ou comprovar que os logs externos já fornecem essa correlação. Retentativas de exportação são recomendação técnica condicionada à arquitetura; a nova regra de retentativa de **exclusão do Storage**, por outro lado, é requisito explícito.

### REQUISICAO_ARQUIVO

O conteúdo saiu do banco. A tabela agora representa o objeto externo e seu ciclo de vida. A tripla única impede que dois registros apontem para a mesma identidade lógica, inclusive em requisições diferentes. MIME e tamanho são obrigatórios; o tamanho aceita zero. O hash é opcional e não identifica algoritmo, codificação ou versão do conteúdo.

`DTEXCLUSAO` existe, mas não é preenchida por nenhum comando da rotina fornecida. O roteiro apaga todos os metadados após confirmação apenas mencionada em comentário. Isso impede recuperar, pelo banco, quais objetos já foram removidos em uma limpeza parcialmente concluída.

Os campos de localização são suficientes se região/endpoint e credenciais forem conhecidos pela configuração do ambiente e não houver necessidade de endereçar uma versão específica. Confirmar o produto efetivo chamado de Oracle Storage. Se for OCI Object Storage com versionamento, excluir sem indicar versão cria um marcador e preserva versões anteriores; isso pode não atender à remoção física esperada. Definir política do bucket e eventual identificador de versão. [Documentação Oracle — Object Storage Versioning](https://docs.oracle.com/en-us/iaas/Content/Object/Tasks/usingversioning.htm).

## 5. Revalidação dos critérios de aceite atualizados

| Regra | Situação | Evidência e pendência |
|---|---|---|
| 1 — JSON no Oracle Storage | Aderente no modelo | As três tabelas estão sem coluna JSON, BLOB ou CLOB; sanitização e upload dependem do Java. |
| 2 — Metadado após upload | Parcial | Colunas e FK presentes. Confirmar que só se persiste `ARMAZENADO` após upload confirmado e que a configuração permite localizar o objeto. |
| 3 — Sem órfão após falha do metadado | Não garantido | Compensação descrita, mas sem recuperação durável caso a exclusão compensatória falhe ou o processo caia entre upload e persistência. |
| 4 — Limpeza após 30 dias, Storage antes do DB2 | Parcial | Filtro e ordem corretos no roteiro; sucesso por objeto e validação antes dos DELETEs não estão implementados no SQL. |
| 5 — Erro de limpeza conserva referência e tenta novamente | Parcial | `ERRO_EXCLUSAO` volta à seleção, mas `PENDENTE_EXCLUSAO` abandonado fica excluído. Não há controle de posse/prazo. |
| 6 — Migration Liquibase somente TAGSELL, sem LOB | Parcial | DDL qualifica os objetos em TAGSELL e remove LOB. O arquivo inteiro mistura prosa, migration e comandos de scheduler; não é um changelog pronto para execução. |

O nome `V1__cria_auditoria_tagsell.sql` refere-se à versão da migration; não significa habilitar a integração TagSell V1.

## 6. Problemas prioritários e correções propostas

### P1 — Estado pendente pode nunca ser recuperado

A seleção só inclui `ARMAZENADO` e `ERRO_EXCLUSAO`. Se o processo confirmar `PENDENTE_EXCLUSAO` e cair, o registro não será selecionado novamente. Se a transação ficar aberta durante a chamada externa, surgem outros riscos de bloqueio e resultado externo não refletido no commit.

Adicionar horário de apropriação/atualização, dono da execução ou versão de concorrência. Recuperar pendências com prazo vencido; não recolocar todas em execução imediatamente, pois uma chamada ainda pode estar ativa. Registrar tentativas e próxima execução se houver necessidade de limitar frequência. O UPDATE de apropriação deve ser condicional e o trabalhador deve verificar se alterou exatamente uma linha.

### P1 — Compensação isolada não garante ausência de órfãos

Após upload confirmado, o INSERT do metadado pode falhar; a exclusão compensatória também pode falhar. Uma queda antes de tentar compensar produz o mesmo problema. Como não há metadado, a rotina atual não encontra o objeto.

Preservar duravelmente a intenção de upload e sua chave determinística antes da chamada, em mecanismo de recuperação separado do metadado final. Isso mantém a regra de criar `REQUISICAO_ARQUIVO` apenas após sucesso. Uma alternativa é inventário reconciliável do prefixo dedicado no Storage, com correlação à requisição e janela segura para não remover uploads em curso. Definir como recuperar quando o DB2 estiver indisponível. Tratar a compensação como operação repetível, não como uma única tentativa em memória. Essa intenção não precisa armazenar o JSON no banco.

### P1 — Sucesso parcial da exclusão não é persistido

Considere dois objetos: A é removido e B falha. Não existe UPDATE de A para estado final, nem preenchimento de `DTEXCLUSAO`. Uma reinicialização perde essa informação e pode deixar A pendente para sempre.

Após confirmar a remoção de cada objeto, persistir `EXCLUIDO` e `DTEXCLUSAO`. Manter esses metadados enquanto houver outro objeto não confirmado. Somente depois remover o agregado em uma transação curta no DB2. Se a exclusão externa ocorreu mas esse UPDATE falhou, a próxima execução deve reconciliar a ausência do objeto e concluir a confirmação com segurança.

### P1 — DELETEs não têm proteção suficiente

Os comandos finais recebem apenas `IDREQUISICAO`; não revalidam expiração, término do processamento nem sucesso de todos os objetos. O comentário não impõe uma condição ao banco. Uma chamada incorreta do scheduler pode apagar referências de objetos ainda existentes.

Antes da chamada externa, tornar a requisição elegível para limpeza e impedir novos lotes/uploads. Antes da remoção no DB2, revalidar elegibilidade e ausência de arquivos sem confirmação. Executar exclusão de arquivos, lotes e cabeçalho na mesma transação. Coordenar essa decisão com o fluxo de gravação, para evitar que um upload novo termine depois da lista de arquivos ter sido obtida. Não manter transações de banco abertas durante chamadas ao Storage.

### P1 — Arquivo atual não é uma migration executável

`CISS-192088.sql` começa com texto livre como `Objetivo`, antes do cabeçalho Liquibase, e contém posteriormente títulos e comandos operacionais com parâmetros `?`. Não deve ser enviado integralmente ao executor SQL ou ao Liquibase.

Separar documentação, changelog DDL e comandos do scheduler. O changelog deve começar pelo cabeçalho formatted SQL e conter somente a mudança de estrutura, comentários válidos e diretivas. A documentação oficial descreve o formato e exemplos: [Liquibase — SQL changelog example](https://docs.liquibase.com/community/user-guide-5-0-4/sql-changelog-example). Não foi gerada uma migration final nesta revisão: o critério 6 a condiciona à aprovação da modelagem, e o fluxo ainda tem pendências.

Verificar schema previamente criado, permissões, versão suportada, tamanho das chaves/índices, tablespaces e estratégia de falha parcial. Se a migration anterior já tiver sido aplicada em algum ambiente, a troca BLOB → metadados exige novo changeset de evolução e plano para conteúdo existente; não substituir silenciosamente um changeset já executado.

### P2 — Retenção por cabeçalho pode abreviar a disponibilidade de eventos tardios

O novo requisito usa estritamente `REQUISICAO.DTREGISTRO < CURRENT TIMESTAMP - 30 DAYS`. Esse filtro está aderente à regra local e exclui a igualdade exata de 30 dias. Porém, um arquivo gravado no dia 29 pode ser removido no dia 31, após apenas dois dias de existência. A visão exige disponibilidade dos registros por no mínimo 30 dias, sem detalhar a âncora temporal.

Documentar o entendimento aprovado entre os documentos. Se a âncora do cabeçalho prevalecer para todo o agregado, fechar o processamento antes da expiração e impedir gravações tardias. Se cada comunicação precisar de 30 dias próprios, será necessário mudar a elegibilidade de limpeza; não aplicar essa mudança silenciosamente. Em ambos os casos, não remover requisições em andamento.

### P2 — Identidade externa deve ser estável

Usar chaves de objeto exclusivas e imutáveis por requisição/arquivo; não sobrescrever nem reutilizar uma chave durante a recuperação. Caso contrário, um trabalhador atrasado pode excluir um conteúdo mais novo. Definir como comprovar a identidade, versão e integridade do objeto; hash opcional e existência da chave não bastam para todos os cenários.

### P2 — Domínios e informações de falha

Definir os estados aceitos nas três tabelas e transições no middleware. Atualmente `VARCHAR NOT NULL` permite estados arbitrários e vazios. Para arquivos, os estados sugeridos são `ARMAZENADO`, `PENDENTE_EXCLUSAO`, `ERRO_EXCLUSAO` e `EXCLUIDO`; apenas os três primeiros aparecem no roteiro atual.

Definir `QTOFERTA > 0` se aplicável, faixa de `CDHTTP` quando preenchido, MIME esperado, política para arquivo vazio, algoritmo do hash e mensagens maiores que 2.000 caracteres. `DTEXCLUSAO` deve ser coerente com a confirmação externa. Sanitizar JSON e erros antes da gravação; manter tokens fora do conteúdo auditado.

## 7. Fluxo recomendado para implementação

O fluxo abaixo é uma proposta de correção, não uma funcionalidade já implementada pelo script.

```mermaid
flowchart TD
    A[Registrar requisicao e correlacao duravel do upload] --> B[Gerar JSON sanitizado e enviar ao Storage]
    B -->|Upload confirmado| C[Persistir metadado ARMAZENADO no DB2]
    B -->|Falha ou resultado incerto| D[Registrar falha e reconciliar chave do objeto]
    C -->|Persistencia falhou| E[Excluir objeto em compensacao]
    E -->|Falha ou interrupcao| D
    C -->|Persistencia confirmada| F[Aguardar elegibilidade de retencao]
    F --> G[Fechar agregado para novas gravacoes e assumir limpeza]
    G --> H[Excluir cada objeto e confirmar identidade e ausencia]
    H -->|Falha| I[Manter referencia e programar nova tentativa]
    I --> H
    H -->|Confirmado| J[Persistir EXCLUIDO e DTEXCLUSAO por objeto]
    J --> K{Todos confirmados?}
    K -->|Nao| H
    K -->|Sim| L[Revalidar e remover arquivos lotes e requisicao em transacao DB2]
```

Expiração não implica exclusão instantânea: falhas podem prolongar a permanência até recuperação. O scheduler deve localizar também requisições vencidas sem arquivos; o SELECT atual parte de um INNER JOIN com arquivos e, sozinho, nunca as encontra. Exemplo: falha de upload deixou cabeçalho/lotes, sem metadado. A remoção só deve ocorrer após resolver eventual upload incerto ou compensação pendente.

Resultado de objeto ausente em uma retentativa deve ser interpretado conforme o contrato do serviço, identidade correta e autorização comprovada; não tratar indiscriminadamente erros de acesso como confirmação de remoção. Com versionamento, confirmar o que significa excluir: versão corrente, versão específica ou todas as versões do conteúdo.

## 8. Índices e acessos

| Estrutura | Avaliação |
|---|---|
| PKs nas três tabelas e FKs para requisição | Coerentes. Não há cascata explícita; a limpeza deve controlar filhos antes do pai. |
| UK do lote `(IDREQUISICAO, NRLOTE)` | Impede número duplicado no cabeçalho. Comparar plano antes de manter/remover índice simples da FK por possível sobreposição. |
| UK do objeto `(DSNAMESPACE, DSBUCKET, DSCHAVEOBJETO)` | Coerente para identidade lógica sem versão. Validar comprimento indexável, codificação e semântica de comparação no DB2 alvo; normalização não pode confundir chaves distintas no Storage. |
| `IX_REQUISICAO_DTREGISTRO` | Alinhado à âncora de retenção atual. |
| `IX_REQARQ_IDREQUISICAO` | Apoia busca dos objetos do agregado e limpeza. |
| `IX_REQARQ_STATUS_REGISTRO` | Pode apoiar recuperação por estado/data de arquivo, mas o SELECT atual filtra a data do cabeçalho. Medir plano antes de concluir que atende ao scheduler. |

Não há volumetria para recomendar índices adicionais de forma definitiva. Processar a limpeza em lotes limitados e medir o plano com dados representativos, incluindo erros antigos e requisições sem arquivos. Região/endpoint podem ficar em configuração, desde que a referência continue resolvível durante toda a retenção.

## 9. Relação com a visão GP-6439

| Regra da visão | Aderência no novo escopo |
|---|---|
| RN2.1.5–RN2.1.6: produtos antes dos cartazes | Não alterada pelo Storage. O modelo ainda não identifica as duas comunicações separadamente. |
| RN2.1.7: retorno de falhas identificável | Erro por lote/arquivo ajuda, mas falhas gerais e de upload precisam de motivo correlacionado. |
| RN2.1.8: registro da solicitação, resultado e erro | Cabeçalho/lotes/metadados dão suporte; referência externa precisa permanecer utilizável. |
| RN2.1.8: mínimo de 30 dias | Regra agora detalhada por cabeçalho; resolver a interpretação para eventos tardios e preservar logs durante recuperação. |
| RN1.1.4–RN1.1.7 e RN2.1.3: configuração independente por versão, auditoria e consulta no CISS | Não implementadas neste DDL; verificar componentes próprios, sem exigir sua inclusão em TAGSELL como condição automática. |
| Escopo negativo: V1 preservada, token manual, sem novas telas | Continua válido. Não propor renovação automática ou painel como obrigação desta modelagem. |

Idempotência da exportação, histórico de tentativas de envio e resultados por item continuam recomendações de robustez. A recuperação da exclusão e a compensação do Storage passam a ser parte explícita dos critérios de aceite atuais.

## 10. Cenários necessários para aprovação

| Cenário | Resultado esperado |
|---|---|
| Upload e INSERT bem-sucedidos | JSON somente no Storage; metadado com chave correta, tamanho e estado armazenado. |
| Upload falha | Falha correlacionada; nenhum metadado final aponta para conteúdo não confirmado. |
| Upload incerto após timeout | Reconciliação pela identidade determinística antes de repetir ou descartar. |
| Upload funciona, INSERT falha | Compensação; se ela falhar ou o processo cair, recuperação posterior encontra o objeto. |
| Processo cai em `PENDENTE_EXCLUSAO` | Prazo/posse permite retomada sem duplicar um trabalhador ainda ativo. |
| Exclusão externa funciona, UPDATE do sucesso falha | Retentativa reconhece a ausência correta e conclui o estado no DB2. |
| Dois objetos: primeiro removido, segundo falha | Primeiro permanece confirmado no banco; referência do segundo é mantida; agregado não é apagado. |
| Dois schedulers concorrentes | Somente um assume a execução por vez; nenhum remove referência antes da confirmação. |
| Upload novo concorre com limpeza | Política de fechamento impede objeto novo fora da lista e sem recuperação. |
| Requisição vencida sem arquivo | Limpeza considera o cabeçalho sem INNER JOIN obrigatório e resolve compensações pendentes antes de remover. |
| Exatamente 30 dias; mais de 30 dias | Elegibilidade respeita o operador `<` e o fuso/relógio definidos. |
| Arquivo recente em requisição antiga | Comportamento conforme decisão documentada sobre âncora temporal. |
| Bucket versionado ou objeto bloqueado | Confirmação segue política real de versões; bloqueio/falha conserva a referência. |
| Falha no segundo DELETE do DB2 | Rollback local preserva o agregado para recuperação, sem commit parcial dos DELETEs. |
| Migration isolada | Validar formato Liquibase, SQL gerado e aplicação em banco descartável; conferir catálogo, restrições e índices. |
| Ambiente já possui BLOB ou changeset antigo | Nova migration e tratamento do legado, sem reaplicar silenciosamente o CREATE anterior. |

Também validar ausência de LOB no catálogo das três tabelas, FK órfã rejeitada, UK do objeto/lote, domínio de estados aprovado, sanitização e ordem produtos → cartazes.

## 11. Decisões para fechar a modelagem

1. Confirmar produto/endpoint/região do Oracle Storage, versionamento, política de exclusão e imutabilidade das chaves.
2. Definir recuperação durável de upload/compensação sem metadado final.
3. Definir posse, prazo de recuperação e confirmação persistida por objeto; estabelecer estados terminais do cabeçalho.
4. Confirmar retenção por criação do cabeçalho e tratamento de comunicações tardias frente ao mínimo da visão.
5. Confirmar se há um ou vários arquivos e se é necessário identificar finalidade, etapa ou versão.
6. Separar migration, documentação e rotina operacional; verificar se algum DDL anterior já foi implantado.

O SQL fornecido foi preservado como proposta do solicitante. O DER e este parecer foram atualizados para refletir a versão atual. A aprovação depende de demonstrar os cenários críticos de recuperação; a existência das colunas, isoladamente, não garante a consistência entre DB2 e Storage.
