# Análise da proposta de auditoria de preços

**Data:** 24/11/2026  
**Base da análise:** SQL Liquibase fornecido, changeset `Leandro:17`.

## 1. Visão geral e escopo

A proposta cria a estrutura de uma **auditoria de preços por filial**, com duas formas de entrada: listas vinculadas a uma execução agendada e apontamentos avulsos feitos pelo aplicativo.

O desenho é coerente como ponto de partida: separa o controle da lista dos itens auditados, preserva alguns dados históricos e mantém uma marca de processamento para localizar alterações de preço. Porém, **o SQL ainda deixa regras importantes dependentes da aplicação**, especialmente a consistência entre lista e itens, a prevenção de duplicidades e a confiabilidade dos indicadores do painel.

Esta análise considera o SQL e os comentários do arquivo. As tabelas existentes, o código do motor e as regras completas do aplicativo não foram fornecidos. Por isso, são diferenciados problemas demonstráveis no DDL e riscos que precisam ser confirmados na implementação.

## 2. O que a proposta pretende resolver

O fluxo de negócio descrito é:

1. O motor identifica alterações de preço de uma filial.
2. Gera uma lista de produtos para uma execução de tarefa.
3. O responsável confere as etiquetas pelo aplicativo.
4. Cada item recebe um resultado: correto, substituído, divergente ou não localizado.
5. A lista é finalizada como concluída ou concluída parcialmente.
6. Fora das listas, o aplicativo registra divergências encontradas em consultas avulsas.
7. Um painel consolida os resultados e a quantidade de etiquetas geradas.

| Responsabilidade | Tabela nova |
|---|---|
| Controlar o ciclo de vida da lista | `AGENDAMENTO_EXECUCAO_AUDITORIA_PRECO` |
| Armazenar os itens e seus resultados | `AUDITORIA_PRECO_ITEM` |
| Controlar até onde o motor processou alterações | `AUDITORIA_PRECO_VARREDURA` |

## 3. Explicação das tabelas

### 3.1. AGENDAMENTO_EXECUCAO_AUDITORIA_PRECO

É uma extensão especializada de `TAREFA.AGENDAMENTO_EXECUCAO`. A tabela existente representa uma ocorrência de execução. A tabela nova acrescenta o status específico da auditoria e as datas de início e finalização.

| Código | Status | Interpretação |
|---|---|---|
| 1 | Pendente | A auditoria ainda não começou |
| 2 | Em andamento | Houve o primeiro bip |
| 3 | Concluída | A lista foi finalizada sem itens abertos |
| 4 | Concluída parcial | A lista foi finalizada com itens pendentes ou divergentes |

A restrição `UNIQUE(IDAGENDAMENTOEXECUCAO)` impede duas linhas de auditoria para a mesma execução.

**A cardinalidade implementada é 1 para zero ou 1**, embora o comentário a descreva como 1:1. Cada linha de auditoria exige uma execução existente, mas uma execução pode existir sem a linha especializada. Isso pode ser intencional, porque nem toda execução precisa ser de auditoria de preços.

### 3.2. AUDITORIA_PRECO_ITEM

É o centro do modelo. A mesma tabela armazena dois tipos de registro.

**Item de lista — `TPORIGEM = 1`:**

- Exige uma execução e uma chave de deduplicação.
- Nasce, por padrão, como pendente.
- Recebe dados do produto e preços na geração da lista.
- Pode terminar como correto, substituído ou não localizado.
- Pode ficar divergente, aguardando substituição.

“Agendada” inclui tanto a lista gerada pelo motor quanto a criada pelo gestor. O modelo não distingue essas duas formas.

**Item avulso — `TPORIGEM = 2`:**

- Não pode ter execução nem chave agendada.
- Exige data e hora do bip.
- Só admite status substituído ou divergente.

**A consulta avulsa correta não é registrada nessa tabela.** Apenas a consulta que encontrou divergência gera um item.

| Código | Status | Situação segundo os comentários |
|---|---|---|
| 1 | Pendente | Aberto |
| 2 | Correto | Terminal |
| 3 | Substituído | Terminal |
| 4 | Divergente | Aberto |
| 5 | Não localizado | Terminal |

As transições documentadas são:

```text
Pendente ──→ Correto
         ├─→ Substituído
         ├─→ Divergente ──→ Substituído
         └─→ Não localizado
```

O `CHECK` garante os códigos permitidos, mas não essas transições.

A tabela também preserva descrição, código de barras, preços anteriores e vigentes de varejo e atacado, data de vigência, filial, usuário e quantidade de impressões. Preservar valores históricos ajuda a interpretar auditorias antigas sem depender do cadastro atual.

### 3.3. AUDITORIA_PRECO_VARREDURA

Armazena um ponto de controle do motor, por tarefa e filial. A restrição `UNIQUE(IDTAREFA, IDEMPRESA)` garante uma marca por combinação.

Exemplo:

```text
Tarefa: 15
Filial: 3
Última janela processada com sucesso: 24/11/2026 às 09:00
```

Na próxima execução, o motor procura alterações posteriores a esse ponto e anteriores ou iguais ao limite definido para a nova janela.

A finalidade é evitar que alterações entre duas execuções sejam esquecidas ou reprocessadas desnecessariamente. Entretanto, **a tabela apenas guarda o marcador; a garantia de processamento depende de como o motor o utiliza**.

## 4. DER das tabelas propostas

O diagrama representa **as chaves estrangeiras efetivamente declaradas no SQL**. Os nomes estão sem o prefixo do schema para facilitar a leitura. As tabelas existentes aparecem apenas com as chaves referenciadas, pois seus DDLs não foram fornecidos.

```mermaid
erDiagram
    AGENDAMENTO_EXECUCAO ||--o| AGENDAMENTO_EXECUCAO_AUDITORIA_PRECO : possui
    AGENDAMENTO_EXECUCAO o|--o{ AUDITORIA_PRECO_ITEM : vincula
    USUARIO ||--o{ AUDITORIA_PRECO_ITEM : responde
    TAREFA ||--o{ AUDITORIA_PRECO_VARREDURA : controla

    AGENDAMENTO_EXECUCAO {
        INTEGER IDAGENDAMENTOEXECUCAO PK
    }

    AGENDAMENTO_EXECUCAO_AUDITORIA_PRECO {
        BIGINT IDAGENDAMENTOEXECUCAOAUDITORIAPRECO PK
        INTEGER IDAGENDAMENTOEXECUCAO FK,UK
        SMALLINT TPSTATUS
        TIMESTAMP DHINICIO
        TIMESTAMP DHFINALIZACAO
    }

    AUDITORIA_PRECO_ITEM {
        BIGINT IDAUDITORIAPRECOITEM PK
        INTEGER IDAGENDAMENTOEXECUCAO FK
        SMALLINT TPORIGEM
        VARCHAR DSCHAVEAGENDADA UK
        INTEGER IDEMPRESA
        INTEGER IDPRODUTO
        INTEGER IDSUBPRODUTO
        VARCHAR DSPRODUTO
        VARCHAR DSCODBAR
        DECIMAL VALPRECOANTERIORVAR
        DECIMAL VALPRECOVIGENTEVAR
        DECIMAL VALPRECOANTERIORATAC
        DECIMAL VALPRECOVIGENTEATAC
        TIMESTAMP DTVIGENCIA
        SMALLINT TPSTATUSAUDITORIA
        INTEGER IDUSUARIO FK
        TIMESTAMP DHBIP
        SMALLINT QTDIMPRESSAO
        TIMESTAMP DHINCLUSAO
    }

    USUARIO {
        INTEGER IDUSUARIO PK
    }

    TAREFA {
        INTEGER IDTAREFA PK
    }

    AUDITORIA_PRECO_VARREDURA {
        INTEGER IDAUDITORIAPRECOVARREDURA PK
        INTEGER IDTAREFA FK
        INTEGER IDEMPRESA
        TIMESTAMP DHULTIMAVARREDURA
    }
```

Observações:

- Um item agendado possui exatamente uma execução; um avulso não possui execução.
- Não existe FK entre `AUDITORIA_PRECO_ITEM` e o cabeçalho especializado de auditoria.
- `(IDTAREFA, IDEMPRESA)` é uma chave única composta na varredura.
- `DSCHAVEAGENDADA` possui índice único com exclusão de chaves nulas.
- Os comentários citam `DBA.PRODUTO`, `DBA.PRODUTO_GRADE` e `DBA.POLITICA_PRECO_PRODUTO`, mas não há FKs para essas tabelas no script.
- Também não há FK declarada para a filial.
- Não é possível reconstruir o relacionamento entre tarefa e execução apenas com esse arquivo.

## 5. Aspectos positivos

- **Separação entre execução e item:** distingue o andamento da lista do resultado de cada produto.
- **Preservação de dados históricos:** descrição e preços congelados ajudam a interpretar auditorias antigas.
- **Restrições explícitas por origem:** o banco impede um avulso ligado a uma execução ou sem bip.
- **Unicidade por tarefa e filial na varredura:** evita múltiplos marcadores para a mesma combinação.
- **Índices iniciais alinhados a acessos previsíveis:** suportam buscas por execução e por filial/data do bip.
- **Tabela comum para itens semelhantes:** pode simplificar o painel. Evitar `UNION`, porém, não deve ser o único fundamento dessa decisão.

## 6. Possíveis problemas na arquitetura

### 6.1. Item ligado a uma execução que não seja de auditoria de preços

**Problema verificável no DDL.** A FK do item aponta para `TAREFA.AGENDAMENTO_EXECUCAO` e não exige a existência de `TAREFA.AGENDAMENTO_EXECUCAO_AUDITORIA_PRECO`.

O banco aceita um item agendado ligado a uma execução genérica, sem o controle específico de auditoria.

**Recomendação:** considerar que a FK do item aponte para a coluna única `IDAGENDAMENTOEXECUCAO` da tabela especializada ou diretamente para sua chave primária. O vínculo continua nulo para avulsos. Ainda será necessário garantir que o cabeçalho especializado só seja criado para o tipo correto de tarefa.

### 6.2. Chave concatenada não garante a unicidade real

**Problema verificável no DDL.** A regra aparente é não repetir execução, produto e subproduto, mas o índice só impede a repetição de `DSCHAVEAGENDADA`. O banco não verifica se o texto corresponde aos identificadores da linha.

Duas linhas com a mesma execução, produto e subproduto podem ser aceitas se receberem chaves textuais diferentes. Há riscos de concatenação ambígua, formatações distintas e chave desatualizada após alteração dos identificadores.

**Recomendação:** fazer a unicidade depender dos campos estruturados, preservando múltiplos avulsos e validando a solução na edição e versão do Db2 utilizadas. Se o texto for mantido, deve ser derivado deterministicamente pelo banco, quando suportado.

O uso de `EXCLUDE NULL KEYS` é coerente para deixar avulsos fora do índice atual de uma única coluna. A documentação do Db2 informa que essas chaves nulas não participam da verificação de unicidade. Isso não valida o conteúdo da concatenação. [Documentação IBM — CREATE INDEX](https://www.ibm.com/docs/en/db2/11.1.0?topic=statements-create-index).

### 6.3. Marca temporal pode perder alterações

**Risco dependente da implementação do motor.** Exemplo:

1. Uma transação altera um preço e atribui `DTALTERACAO = 09:59`.
2. O motor consulta a janela até `10:00`.
3. A alteração ainda não está confirmada e não aparece na consulta.
4. O motor avança a marca para `10:00`.
5. A transação confirma depois.
6. A próxima janela procura apenas alterações posteriores a `10:00`.

A alteração pode ficar fora das duas leituras, conforme o isolamento e a atribuição do timestamp.

Outros riscos são trabalhadores concorrentes, avanço do marcador antes da persistência dos itens, gravação parcial, paginação sem desempate para timestamps iguais e sobrescrita de alterações intermediárias na origem.

**Recomendação:**

- Definir os limites da janela, por exemplo `(anterior, limite]`.
- Fixar o limite antes da leitura.
- Coordenar trabalhadores por tarefa/filial.
- Confirmar itens e avanço do marcador atomicamente, quando viável.
- Garantir reprocessamento idempotente.
- Considerar sobreposição de janelas com deduplicação.
- Usar histórico ou fonte de eventos adequada se cada alteração precisar ser preservada.

Uma tabela com apenas o preço atual e sua última alteração não representa necessariamente todos os eventos ocorridos.

### 6.4. Status não são protegidos como máquina de estados

**Problema verificável no DDL.** O banco aceita qualquer código listado no `CHECK`, independentemente do estado anterior. Assim, aceita transições como `Correto → Pendente`, `Substituído → Divergente` e `Não localizado → Correto`.

Também não existem regras que obriguem lista finalizada a ter `DHFINALIZACAO`, lista em andamento a ter `DHINICIO`, finalização posterior ao início ou item pendente com `DHBIP` nulo.

Há uma ambiguidade funcional: o comentário de `DHINICIO` menciona o primeiro bip, mas também fala em lista aberta. Abrir a tela e bipar um produto são eventos diferentes.

**Recomendação:** definir eventos e transições; usar constraints para consistência da própria linha e atualizações condicionais, procedures ou mecanismo central para as transições.

Exemplo de atualização concorrente mais segura:

```sql
UPDATE TAREFA.AUDITORIA_PRECO_ITEM
   SET TPSTATUSAUDITORIA = 3
 WHERE IDAUDITORIAPRECOITEM = ?
   AND TPSTATUSAUDITORIA = 4;
```

A aplicação deve verificar se uma linha foi alterada.

### 6.5. Status da lista pode divergir dos itens

**Risco estrutural sem regra de manutenção apresentada.** “Concluída parcial” é descrita como derivada, mas armazenada no cabeçalho. Pode haver lista concluída com item divergente, lista parcial após resolução de todos os itens, inclusão após conclusão ou finalização concorrente com atualização de item.

É necessário definir se o status representa a situação atual dos itens ou o resultado registrado no momento da finalização.

**Recomendação:** definir a semântica, finalizar em operação transacional e decidir se listas finalizadas aceitam alterações ou exigem reabertura.

### 6.6. Não localizado pode gerar conclusão enganosa

Apenas pendentes e divergentes tornam a lista parcial. Logo, uma lista com todos os produtos não localizados pode ser concluída.

Isso pode significar trabalho encerrado, mas não preços conferidos e conformes.

**Recomendação:** apresentar separadamente encerramento operacional, cobertura da auditoria, produtos não localizados e conformidade dos preços efetivamente conferidos.

### 6.7. Preço anterior e preço observado têm significados diferentes

**Problema semântico relevante.** `VALPRECOANTERIORVAR` representa o preço anterior do cadastro no agendado e o preço lido na etiqueta no avulso. O preço anterior do cadastro não prova qual etiqueta estava exposta.

```text
Preço anterior cadastrado: R$ 10,00
Preço vigente:            R$ 12,00
Etiqueta encontrada:     R$  9,00
```

No agendado, não há campo específico para os R$ 9,00 observados.

**Recomendação:** separar preço anterior cadastrado, preço vigente esperado, preço observado e momento/responsável pela observação. O mesmo vale para atacado.

### 6.8. Preço pode mudar entre geração e conferência

```text
08:00 — Lista gerada com preço de R$ 12,00.
10:00 — Preço muda para R$ 11,00.
11:00 — Funcionário confere a etiqueta.
```

É necessário decidir qual valor será comparado e impresso. Sem regra, o sistema pode classificar a etiqueta incorretamente ou solicitar impressão de preço desatualizado.

**Recomendação:** distinguir o preço que motivou a lista do preço válido na conferência e impressão. Se houver revalidação, preservar ambos.

### 6.9. Histórico insuficiente para trilha de auditoria

A tabela guarda estado atual e uma data de bip. Não permite reconstruir, por si só, quem declarou a divergência, quem substituiu a etiqueta, quando ocorreram as transições, quantas tentativas existiram ou qual alteração foi corrigida.

`IDUSUARIO` mistura responsável atribuído com executor real.

**Recomendação:** manter o estado atual para consulta e acrescentar histórico de eventos com item, evento, usuário, data/hora, estados anterior e posterior e identificação da requisição. Isso não exige uma arquitetura completa de eventos.

### 6.10. Avulsos sujeitos a duplicação por reenvio

**Risco dependente do aplicativo e backend.** Avulsos ficam fora do índice único. Isso permite observações legítimas repetidas, mas também duplicações por timeout, nova tentativa automática, sincronização repetida ou duplo envio.

**Recomendação:** identificador único da operação gerado no aplicativo e protegido por unicidade no backend. Deduplicar apenas por produto e horário pode eliminar observações legítimas.

### 6.11. QTDIMPRESSAO não comprova impressão física

O comentário fala em etiqueta gerada pelo CISSTag e em indicador de etiquetas reimpressas. Os eventos são distintos:

```text
Solicitação → Geração → Envio → Impressão → Aplicação na gôndola
```

Um contador isolado não distingue falha, repetição, quantidade de cópias ou confirmação. Pode haver perda de incrementos concorrentes se a aplicação ler e depois gravar o valor acrescido.

**Recomendação:** registrar solicitações e resultados de impressão com identificador idempotente, quantidade e vínculo ao item. Se o contador for mantido, definir sua semântica e atualizá-lo atomicamente. O painel deve nomear o que mede: etiquetas solicitadas, geradas ou confirmadas.

### 6.12. Indicadores podem misturar populações diferentes

Agendados incluem itens corretos e não localizados. Avulsos só existem quando houve divergência. Somá-los é válido para alguns totais, mas não para qualquer taxa.

Não é possível calcular a taxa geral de divergência das consultas avulsas sem conhecer quantas consultas corretas ocorreram.

Também existem datas diferentes:

| Campo | Significado |
|---|---|
| `DHINCLUSAO` | Criação do item |
| `DHBIP` | Conferência |
| `DTVIGENCIA` | Início da vigência do preço |
| `DHFINALIZACAO` | Encerramento da lista |

Filtrar tudo por `DHBIP` exclui pendentes sem bip.

**Recomendação:** especificar para cada indicador população, data de referência, granularidade e tratamento de reenvios e múltiplas observações.

### 6.13. Cálculo de prejuízo exige outros dados

`DTVIGENCIA` é descrita como início do intervalo para calcular prejuízo em vendas. Data de vigência e dois preços não demonstram, sozinhos, prejuízo realizado.

É necessário definir quando a etiqueta incorreta passou a estar exposta, quando foi corrigida, quantidades vendidas, preços praticados, promoções, descontos e condições de varejo e atacado.

**Recomendação:** classificar o resultado como estimativa de impacto enquanto não houver evidência suficiente para cálculo realizado e reproduzível.

### 6.14. Filial e usuário duplicados exigem política de consistência

Copiar filial e responsável pode melhorar consultas e preservar contexto histórico. Mas é necessário decidir se a filial pode divergir da execução, se mudanças de responsável propagam e se `IDUSUARIO` representa responsável na criação ou executor da conferência.

**Recomendação:** documentar cada cópia como dado histórico ou sincronizado. Separar atribuição de responsabilidade dos autores das ações.

### 6.15. Regras de conteúdo existem apenas em comentários

O DDL não exige código de barras preenchido nos agendados, aplicação do filtro de código, preço vigente preenchido, coerência dos preços de atacado, vigência quando necessária ao cálculo ou valores dentro do domínio permitido.

A regra de “EAN válido” descrita usa comprimento e prefixo. Esses critérios isolados não demonstram uma validação completa; podem representar um filtro comercial de elegibilidade.

**Recomendação:** separar regras cadastrais, filtros de seleção e obrigatoriedades de auditoria. Aplicar no banco invariantes estáveis e na camada de negócio validações dependentes do contexto.

### 6.16. Arredondamento e condições comerciais precisam ser preservados

Três casas decimais podem ser adequadas à função de origem. Porém, a etiqueta usa configuração de arredondamento. Comparar valores brutos pode produzir divergência inexistente no valor exibido.

**Recomendação:** comparar o valor efetivamente exibido e preservar a configuração necessária para reproduzi-lo. Confirmar se quantidade mínima, unidade ou outra condição comercial influencia o atacado.

### 6.17. Justificativa para separar o cabeçalho

Um estado adicional, isoladamente, é uma justificativa fraca para criar outra entidade. A especialização se justifica melhor se a auditoria possuir ciclo de vida, regras e dados próprios.

**Recomendação:** manter a especialização se ela representar esse domínio específico e definir quais status pertencem à execução genérica e quais pertencem à auditoria.

## 7. Ajustes recomendados por prioridade

| Prioridade | Ajuste | Objetivo |
|---|---|---|
| Alta | Vincular itens ao cabeçalho especializado | Impedir itens em execuções inadequadas |
| Alta | Proteger unicidade dos identificadores reais | Evitar duplicidade mascarada por chaves textuais |
| Alta | Definir processamento transacional e idempotente da varredura | Evitar perda e duplicação de alterações |
| Alta | Definir transições e finalização concorrente | Manter lista e itens consistentes |
| Alta | Separar preço cadastrado de observado | Evitar conclusões incorretas sobre a etiqueta |
| Alta | Definir revalidação na conferência e impressão | Evitar uso operacional de preço vencido |
| Média | Registrar eventos e autores | Permitir rastreabilidade |
| Média | Adicionar idempotência a avulsos e impressões | Tratar reenvios com segurança |
| Média | Formalizar indicadores e datas de referência | Evitar taxas e totais enganosos |
| Média | Validar integridade cadastral e campos obrigatórios | Reduzir registros incompletos |
| Conforme volume | Revisar índices com consultas e planos reais | Sustentar o painel sem excesso de índices |

Os índices apresentados são um início razoável. Não é possível concluir que atendem ao painel sem conhecer consultas, volume e distribuição dos dados. Um índice por filial e data de inclusão, por exemplo, só deve ser acrescentado se corresponder aos filtros reais.

## 8. Parecer

**A recomendação é manter a estrutura geral de cabeçalho, itens e controle de varredura, revisando as garantias antes da implementação.**

As duas origens podem compartilhar a tabela de itens, desde que suas diferenças sejam respeitadas nas regras e nos indicadores. As desnormalizações podem ser mantidas quando sua finalidade histórica ou de desempenho estiver explícita.

Os pontos que mais precisam de definição são:

1. O que constitui uma observação de preço e quais evidências ela preserva.
2. Como o motor garante que nenhuma alteração seja perdida.
3. Como uma lista é finalizada diante de atualizações concorrentes.
4. Como o sistema distingue preço esperado, observado e impresso.
5. Quais resultados o painel consegue efetivamente comprovar.

**O DDL sustenta um controle operacional inicial, mas ainda não oferece, sozinho, uma trilha completa de auditoria nem evidência suficiente para todos os indicadores descritos.**
