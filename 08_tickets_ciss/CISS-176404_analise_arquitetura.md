# CISS-176404 — ECONF: Análise da Proposta de Estrutura de Banco de Dados

**Papel:** Arquiteto de Banco de Dados
**Alvo:** DB2 LUW (schema `DBA`)
**Artefatos analisados** (pasta `CISS-176404 - Econf`):
- `Proposta Estrutura Banco de dados.sql`
- `Descrição Épico.txt`
- `Descrição História.txt`
- Documento de Visão GP-8482 (HU001 geração do XML, HU002 transmissão/retorno, RN01–RN09, requisitos não funcionais)

> Premissa: não tive acesso ao DDL das tabelas existentes (`NOTA_FISCAL_ELETRONICA_EVENTO`, `_XML`, `FORMA_PAGREC`, `CADASTRO_EVENTO`, baixas de título, etc.). Os itens que dependem delas estão marcados como **[VALIDAR]** e precisam ser confirmados no catálogo antes do aceite.

---

## 1. Resumo executivo

A proposta cria 4 tabelas (`ECONF_FILA_CAPTURA`, `ECONF_EVENTO_PAGAMENTO`, `ECONF_EVENTO_BAIXA`, `ECONF_CADASTRO_MEIOS_PAGAMENTO`) e cadastra os eventos 110750/110751. A modelagem é coerente com a ideia de "fila de captura + guarda definitiva", mas **não está pronta para produção**. Os pontos que mais preocupam:

| # | Severidade | Tema |
|---|-----------|------|
| 1 | 🔴 Crítico | Script não é idempotente e é destrutivo (`DROP` antes do `CREATE`, sem `IF EXISTS`) |
| 2 | 🔴 Crítico | `ON DELETE CASCADE` nas tabelas de guarda fiscal contradiz RN09 ("não apagar o XML autorizado") e é arriscado com o `MERGE` do sincronizador |
| 3 | 🔴 Crítico | Janela de captura de 7 dias (`DTPAGAMENTO >= CURRENT DATE - 7 DAYS`) perde baixas retroativas/atrasadas e conflita com a premissa de 120 meses |
| 4 | 🔴 Crítico | Cadastro de meios de pagamento não distingue TEF de POS (mesmo `tPag` 03/04), mas o modelo usa `TIPOENVIO` A/M por `tPag` — a regra é inexecutável como desenhada |
| 5 | 🔴 Crítico | Fila sem mecanismo de *claim*/lock e sem estado "em processamento": risco de duplo processamento e linhas "presas" com mais de uma instância dos schedulers |
| 6 | 🟠 Alto | Chave do `nSeqEvento` (1–99 por tipo de evento por NF-e) não está garantida na PK reaproveitada de `NOTA_FISCAL_ELETRONICA_EVENTO` **[VALIDAR]** |
| 7 | 🟠 Alto | Rastreabilidade baixa → detPag incompleta (`ECONF_EVENTO_BAIXA` não aponta o `NUMITEM`); cancelamento 110751 não referencia o evento original |
| 8 | 🟠 Alto | Fila não guarda os dados necessários para decidir/montar o evento (NF/chave, meio de pagamento, valor, data de pagamento, cAut, bandeira) |
| 9 | 🟠 Alto | `IDFILA` como `IDENTITY BY DEFAULT` + `SP_PREP_TAB_COM` (replicação/comunicação?) pode gerar colisão de chave entre bases **[VALIDAR]** |
| 10 | 🟠 Alto | Seed marca como automático ('A') meios que não são TEF e omite boleto/duplicata, usado no exemplo do próprio Documento de Visão |

---

## 2. Achados detalhados

### 2.1 Script de migration (deploy)

**P-01 🔴 Não idempotente / destrutivo**
- Padrão `ALTER TABLE ... DROP CONSTRAINT ...; DROP PRIMARY KEY; CREATE TABLE ...`.
  - Primeira execução (tabela inexistente): os `ALTER ... DROP` falham com `SQL0204N`. Se o runner abortar no primeiro erro, a migration nem chega no `CREATE`.
  - Reexecução (tabela já existe): os `DROP` funcionam, mas o `CREATE TABLE` falha com `SQL0601N` (objeto já existe), deixando a tabela **sem PK e sem constraints**.
- O padrão parece copiado de scripts de *alteração* de tabelas existentes; para tabela nova ele só adiciona risco.
- **Recomendação:** remover todos os `DROP` e proteger a criação. Opções:
  - Bloco `BEGIN ... IF NOT EXISTS (SELECT 1 FROM SYSCAT.TABLES WHERE TABSCHEMA='DBA' AND TABNAME='...') THEN EXECUTE IMMEDIATE '...'; END IF; END`.
  - Ou, se o runner do projeto já ignora `SQL0601N`/`SQL0204N` (verificar o padrão dos demais `CISS-*.sql` da pasta), documentar isso explicitamente no cabeçalho.

**P-02 🟠 Sem script de rollback**
- Outros tickets do repositório têm `*_ROLLBACK.sql` (ex.: `CISS-183652_ROLLBACK.sql`). Aqui não há. Incluir `DROP TABLE` na ordem inversa das FKs e `DELETE` dos eventos 110750/110751 (somente se não referenciados).

**P-03 🟡 Falta de COMMIT/atomicidade e ordem de execução**
- Os `INSERT` de seed (`CADASTRO_EVENTO` e `ECONF_CADASTRO_MEIOS_PAGAMENTO`) rodam fora de qualquer controle transacional explícito. Se o seed falhar na metade, o ambiente fica parcial.
- `CALL DBA.SP_PREP_TAB_COM` é chamado logo após cada `CREATE`; se a procedure falhar, as tabelas existem mas não estão preparadas. **[VALIDAR]** o que a procedure faz (triggers de replicação? sincronização com PDV?) e se ela é reentrante.

**P-04 🟡 Itens operacionais ausentes**
- `GRANT`s (usuário da aplicação/EJB, usuário de relatório).
- Tablespace de dados/índices (`IN ... INDEX IN ...`) e `COMPRESS YES` para as tabelas que crescerão (`ECONF_EVENTO_PAGAMENTO`).
- `RUNSTATS` inicial e política de `REORG` (principalmente após as limpezas da fila).
- `VOLATILE` na `ECONF_FILA_CAPTURA` (tabela de fila: poucas linhas ativas, muitas históricas), para o otimizador preferir índice mesmo com estatística defasada.

**P-05 🟡 `INSERT` em `CADASTRO_EVENTO` com 2 colunas**
- Se a tabela tiver outras colunas `NOT NULL` sem *default* (ex.: tipo, ativo, versão de leiaute), o `INSERT` falha. **[VALIDAR]** o DDL da `CADASTRO_EVENTO` e a sua chave (tipo de `TPEVENTO`).

---

### 2.2 `ECONF_FILA_CAPTURA`

**P-06 🔴 Sem estado "em processamento" e sem controle de concorrência**
- Status: `A` (aguardando), `F` (consumido), `E` (erro), `I` (ignorado), `P` (pendente cAut). Não existe "em processamento".
- Com dois nós/threads do `EconfEnvioScheduler`, ambos podem ler a mesma linha `A` e gerar dois eventos (a Nota Técnica rejeita duplicidade, mas o `nSeqEvento` é consumido e gera ruído/rejeição).
- Se o processo cair após marcar como consumido ou antes de gravar o resultado, a linha fica inconsistente. Sem `DTINICIOPROC`/`IDWORKER`, não há como detectar linhas "presas".
- **Recomendação:**
  - Adicionar status `R` (em processamento) + colunas `DTINICIOPROC TIMESTAMP`, `IDWORKER VARCHAR(60)`.
  - Reivindicar linhas com `SELECT ... FROM ... WHERE TIPOSTATUS='A' ... FOR UPDATE SKIP LOCKED DATA` (DB2 LUW 10.5+/11.x) ou `UPDATE ... WHERE TIPOSTATUS='A' AND IDFILA = ?` com verificação de linhas afetadas.
  - Job de recuperação: `R` com `DTINICIOPROC` mais antigo que N minutos volta para `A`.

**P-07 🟠 Fila não carrega o contexto necessário**
- Tem `IDEMPRESA, IDCLIFOR, IDTITULO, DIGITOTITULO, SERIENOTA, IDPLANILHA` — que identificam o título/baixa, mas **não** guarda:
  - NF-e/NFC-e de origem (planilha da nota, modelo 55/65, chave de acesso) — RN01 exige a chave antes de gerar;
  - meio de pagamento (`MEIOPGTO`) — necessário para aplicar `ECONF_CADASTRO_MEIOS_PAGAMENTO` e para o `tPag`;
  - valor da baixa e data efetiva do pagamento (RN03: priorizar data do retorno bancário);
  - dados de cartão exigidos pelo detPag (`tBand`, `cAut`, `CNPJIF`) — para POS ficam "pendentes de auditoria do cAut", mas **não há onde essa auditoria é gravada**.
- Consequência: cada ciclo do scheduler precisa refazer *joins* pesados (título → baixa → forma → NF) e há risco de o dado mudar entre a captura e o consumo.
- **Recomendação:** ou denormalizar na fila (`DTPAGAMENTO DATE`, `VLBAIXA DECIMAL(15,2)`, `MEIOPGTO VARCHAR(2)`, `IDPLANILHANOTA`, `MODELO`), ou documentar explicitamente o caminho de *join* e garantir índices nele.

**P-08 🟠 Ambiguidade de nomes: `IDPLANILHA` significa coisas diferentes**
- Na fila, `IDPLANILHA` parece ser a planilha da **baixa** (faz parte da chave única de dedupe junto com título).
- Em `ECONF_EVENTO_PAGAMENTO` / `ECONF_EVENTO_BAIXA`, `IDPLANILHA` é a planilha da **NF-e** (FK com `NOTA_FISCAL_ELETRONICA_EVENTO`), e a baixa é `IDPLANILHABAIXA`.
- Renomear na fila para `IDPLANILHABAIXA` (e `IDEMPRESABAIXA`) evita bugs de *mapping* no código Java.

**P-09 🟠 Qual é o `IDEMPRESA` da fila? (empresa da NF ou da baixa?)**
- O Documento de Visão cita recebimento por "estabelecimentos correlatos" (`CNPJReceb`/`UFReceb` na `EVENTO_PAGAMENTO`) e `ECONF_EVENTO_BAIXA` separa `IDEMPRESA` (nota) de `IDEMPRESABAIXA`. A fila tem só um `IDEMPRESA`.
- O parâmetro Liga/Desliga e a janela de 7 dias são por empresa: qual das duas? Definir e documentar; provavelmente a empresa **emitente da nota** (que é quem assina o evento).

**P-10 🟠 Índice único inclui `ORIGEM` (mesma baixa pode entrar 2 vezes)**
- `ECONFFILA_BAIXA (IDEMPRESA, IDCLIFOR, IDTITULO, DIGITOTITULO, SERIENOTA, IDPLANILHA, OPERACAO, ORIGEM)`.
- Como `ORIGEM` faz parte da unicidade, a mesma baixa pode ser enfileirada por origem `C` (consulta automática) **e** `M` (manual) → dois itens para o mesmo fato gerador → dois eventos.
- Também: com `OPERACAO='E'` única por baixa, **estornar, rebaixar e estornar de novo** a mesma `IDPLANILHA` (se a baixa reaproveita o ID) é bloqueado. **[VALIDAR]** se cada baixa recebe um novo `IDPLANILHA`.
- **Recomendação:** unicidade em `(…, IDPLANILHABAIXA, OPERACAO)` sem `ORIGEM`; `ORIGEM` vira apenas informativa. Avaliar se um índice único de 8 colunas (~25 bytes+) justifica o custo de inserção; alternativa: coluna `CHAVEDEDUPE` hash (`CHAR(32)`).

**P-11 🟠 Detecção de estorno depende da fonte**
- `OPERACAO='E'` pressupõe que o estorno da baixa seja *detectável* pela captura. Se o estorno **exclui fisicamente** a linha de baixa, uma captura por polling (`DTPAGAMENTO >= CURRENT DATE - 7 DAYS`) **nunca verá** o estorno.
- **[VALIDAR]** como o ERP estorna (marca ou apaga). Se apaga, é necessário trigger/hook que insira o `E` na fila no momento do estorno.
- Estorno de baixa feito **depois** da janela de 7 dias não será capturado (e o `110751` não será gerado, violando RN09).

**P-12 🔴 Janela de 7 dias vs. prazo de 120 meses**
- Épico: "Atender ao prazo máximo de envio — 120 meses (10 anos)". História: "capturar apenas baixas dos últimos 7 dias (`DTPAGAMENTO >= CURRENT DATE - 7 DAYS`)".
- Cenários de perda silenciosa:
  - Baixa retroativa (usuário informa `DTPAGAMENTO` de 10 dias atrás hoje): nunca entra.
  - Serviço/scheduler parado por mais de 7 dias (indisponibilidade da SEFAZ, certificado vencido, deploy): baixas desse período são perdidas — e a NT não prevê contingência (HU002).
  - Empresa ligada depois (sem "data de ativação"): baixas anteriores à ativação ficam fora; a visão diz que ficam "somente de forma manual", mas a tela/rotina manual precisa de fonte — que hoje seria a fila, que não terá essas linhas.
  - Baixa feita em D+1 com `DTPAGAMENTO` = D–7.
- **Recomendação:** filtrar a captura por **data/hora de inclusão da baixa** (campo de auditoria) ou por `ID` incremental/*watermark* (`ULTIMOIDCAPTURADO` por empresa), e não pela data do pagamento. Manter a janela só como limite de *backfill* no habilitar. Criar rotina de reconciliação (baixas elegíveis sem linha na fila e sem evento).

**P-13 🟡 `DTCAPTURA`/`DTCONSUMO`/`DTULTIMATENTATIVA`**
- Sem retentativa programada (`DTPROXIMATENTATIVA`/*backoff*). Erro `E` vs. erro transitório (SEFAZ 108/109) não é separado de erro permanente (rejeição de negócio) — o mesmo status `E` serve para ambos e o scheduler vai re-tentar infinitamente ou nunca.
- `DESCRERRO VARCHAR(250)` sem código estruturado (`CSTAT`/`CODERRO`): dificulta dashboard e alertas (a visão prevê tela de notificações/dashboard).
- **Recomendação:** `CODERRO VARCHAR(10)`, `DTPROXIMATENTATIVA`, e limite `TENTATIVAS` parametrizável que leva a status terminal.

**P-14 🟡 Semântica dos status**
- `F` = "Consumido" (letra inicial de *Finalizado*?), `I` ignorado e `P` pendente cAut misturam fila técnica e estado de negócio. Considerar tabela de domínio ou ao menos nomes consistentes. Cada nova letra exige `DROP/ADD` da `CHECK` (operação com *table scan* e lock).
- `I` (ignorado) não registra o **motivo** (meio `N`, empresa desligada, fora da janela…). Para auditoria fiscal vale um `CODMOTIVO`.

**P-15 🟡 Retenção (30 dias) e expurgo**
- Regra: remover consumidos há 30 dias, **preservando `OPERACAO='B'` cujo evento ainda seja passível de cancelamento**. A condição "ainda passível de estorno" não é expressável só com a fila — depende do status do evento em `NOTA_FISCAL_ELETRONICA_EVENTO`/Mongo. O `DELETE` terá que fazer *join* com a tabela de eventos (cara) ou será implementado em duas fases na aplicação.
- Falta índice que suporte o expurgo: `(TIPOSTATUS, DTCONSUMO)`. O índice atual `(TIPOSTATUS, IDEMPRESA, IDFILA)` não ajuda.
- Após o expurgo, a **proteção contra duplicidade some** (o índice único perde a linha). Se a captura voltar a enxergar a baixa (janela, reprocesso manual), cria-se evento duplicado. A deduplicação definitiva precisa estar em `ECONF_EVENTO_BAIXA` (que hoje não tem unicidade por baixa) ou o expurgo precisa respeitar o mesmo prazo da janela de captura.
- Operacional: `DELETE` em lote com `COMMIT` a cada N linhas para não estourar log transacional; `REORG` posterior.

**P-16 🟡 `GENERATED BY DEFAULT AS IDENTITY` + `SP_PREP_TAB_COM`**
- `BY DEFAULT` permite inserir `IDFILA` manualmente (e colidir com o gerador). Preferir `ALWAYS` ou `SEQUENCE`.
- Se `SP_PREP_TAB_COM` prepara a tabela para **comunicação/replicação com PDV/filiais** **[VALIDAR]**, IDs sequenciais gerados em bases diferentes colidem. O padrão do ERP para chaves em tabelas comunicadas costuma ser outro (chave composta com `IDEMPRESA`, ou sequence por empresa). Confirmar se a fila (dado transitório, central) realmente precisa ser comunicada.
- `CACHE` da identity: definir (padrão 20) — em falha de instância gera "buracos"; irrelevante funcionalmente, mas não usar `IDFILA` como sequencial contínuo.

---

### 2.3 `ECONF_EVENTO_PAGAMENTO` (itens `detPag`)

**P-17 🔴 `ON DELETE CASCADE` em guarda fiscal**
- `FK_ECONFEVTPAG_NFEEVT … ON DELETE CASCADE` (idem em `ECONF_EVENTO_BAIXA`). A visão (RN09) diz: *"O sistema não deverá simplesmente excluir o registro financeiro ou apagar o XML anteriormente autorizado"*.
- Qualquer `DELETE` (limpeza, correção manual, rotina de expurgo de `NOTA_FISCAL_ELETRONICA_EVENTO`) apaga silenciosamente os pagamentos e baixas do evento.
- Pior: se o sincronizador `SynchronizerTaskEconf` implementar o *upsert* do evento como `DELETE + INSERT` (ou `MERGE` com `WHEN NOT MATCHED` após *delete*), os filhos são apagados e **só são regravados se o código lembrar de regravá-los** — risco real no cenário de "re-sincronização de cancelamento" (zera `synchronizationDate` e faz MERGE do evento original).
- **Recomendação:** `ON DELETE NO ACTION` (ou `RESTRICT`). Se a limpeza exigir exclusão, fazê-la explícita e auditada.

**P-18 🟠 `nSeqEvento` e a PK reaproveitada [VALIDAR]**
- RN08: `nSeqEvento` de 1 a 99 **por tipo de evento por NF-e**; deve ser persistido e consistente sob concorrência (requisito não funcional).
- A FK é `(IDEMPRESA, IDPLANILHA, NUMSEQUENCIA)`. Se `NUMSEQUENCIA` for só o `nSeqEvento` e a PK de `NOTA_FISCAL_ELETRONICA_EVENTO` **não** incluir `TPEVENTO`, então `110750 nSeq=1` e `110751 nSeq=1` colidem. Se `NUMSEQUENCIA` for um sequencial global da NF, não é o `nSeqEvento` do XML e é preciso uma coluna própria.
- Também: o limite de 99 eventos por tipo/NF. Uma NF a prazo com 120 parcelas (crediário/boleto) que recebe parcela a parcela estoura esse limite. A regra de negócio precisa **agrupar** pagamentos no mesmo evento (até 100 `detPag`) e o modelo precisa suportar "evento aberto/em montagem". Há decisão de agrupamento? (Fila tem `ORIGEM='A'` agrupamento, mas sem coluna de grupo.)
- **Recomendação:** controle de sequencial dedicado, ex.: tabela `ECONF_SEQUENCIAL (IDEMPRESA, IDPLANILHA, TPEVENTO, ULTIMOSEQ SMALLINT, CHECK(ULTIMOSEQ BETWEEN 0 AND 99))` atualizada com `SELECT … FOR UPDATE`/`UPDATE … SET ULTIMOSEQ = ULTIMOSEQ+1` na mesma transação da gravação do evento — ou `UNIQUE (IDEMPRESA, IDPLANILHA, TPEVENTO, NSEQEVENTO)` na tabela de eventos para que a concorrência vire erro de constraint em vez de dado inconsistente.

**P-19 🟠 Domínios e *constraints* ausentes**
- `INDPAG`, `TPAG`, `TBAND`, `UFPAG`, `UFRECEB`, CNPJs: sem `CHECK`/FK.
  - `TPAG` deveria ser validado contra a tabela oficial da NT (01–05, 10–24, 90, 91, 99). Sugestão: tabela de domínio `ECONF_TPAG` ou `CHECK (TPAG IN (...))`; a lista oficial é curta e estável.
  - `INDPAG IN ('0','1')`; `TBAND` 2 dígitos (01–99).
  - `VPAG > 0`. No XSD, `vPag` é `TDec_1302` (13 inteiros + 2 decimais); `DECIMAL(15,2)` aceita valor que a SEFAZ rejeita → `CHECK (VPAG <= 9999999999999.99)` ou `DECIMAL(15,2)` com validação na camada de aplicação.
  - `XPAG` é obrigatório quando `TPAG='99'` — `CHECK (TPAG <> '99' OR XPAG IS NOT NULL)`.
  - `cAut` / `tBand` / `CNPJIF` condicionais para cartões (03/04) — considerar `CHECK` condicional ou validação na aplicação documentada.
  - CNPJ: `CHARACTER(14)` + `CHECK` numérico (hoje `VARCHAR(14)` aceita lixo e tamanhos errados). **Atenção:** em 2026 o CNPJ passa a ser alfanumérico (IN RFB 2.229/2024); `CHECK` apenas numérico quebraria. Usar `CHECK (LENGTH(CNPJPAG)=14)` e não restringir a dígitos.
- `IDRECEBIMENTO INTEGER` sem comentário, sem FK, sem índice. Se referencia o recebimento do Contas a Receber, é o elo de rastreabilidade pedido no requisito não funcional — documentar e criar FK/índice.
- `DPAG DATE`: RN03 exige `dPag <= data de processamento`; a verificação é de aplicação — ok, mas não há registro de **qual fonte** definiu a data (retorno bancário vs. baixa do ERP), exigido pela regra de prioridade.

**P-20 🟡 Comentários / documentação**
- Só tabela e algumas colunas têm `COMMENT`. Documentar todas (mapa tag XML ↔ coluna, ex.: `TPAG = tPag`, `TBAND = tBand`, `CAUT = cAut`).

---

### 2.4 `ECONF_EVENTO_BAIXA` (vínculo evento ↔ baixa)

**P-21 🟠 Vínculo baixa → `detPag` não é rastreável**
- A tabela liga **evento** a **baixa** com um `VALEVENTO`, mas não indica **qual item** de `ECONF_EVENTO_PAGAMENTO` (`NUMITEM`) corresponde. Quando uma baixa gera vários `detPag` (RN06: R$ 300 dinheiro + R$ 700 PIX) ou um `detPag` agrega várias baixas (RN05, pagamento agrupado), a relação N:N fica ambígua.
- **Recomendação:** adicionar `NUMITEM SMALLINT` e, preferencialmente, FK composta para `ECONF_EVENTO_PAGAMENTO (IDEMPRESA, IDPLANILHA, NUMSEQUENCIA, NUMITEM)`; e reavaliar a PK (incluir `NUMITEM`).

**P-22 🟠 Contradição "rateio"**
- Comentário/coluna: "Baixas de títulos **(e valor rateado)**"; RN05 diz *"sem realizar cálculo de rateios"* — cada NF recebe seu valor próprio. Alinhar conceito: `VALEVENTO` é o valor alocado àquela NF (não rateio calculado)? Se houver arredondamento em agrupamento (centavos), a soma dos `VALEVENTO` pode diferir de `VPAG` — falta invariante (`SUM(VALEVENTO) = SUM(VPAG)` por evento) que poderia ser verificada em *job* de consistência.

**P-23 🟠 Sem unicidade "uma baixa → um evento ativo"**
- A PK é `(evento + baixa)`. Nada impede a **mesma baixa** em dois eventos autorizados diferentes (duplicidade fiscal). O índice `ECONFEVTBAI_BAIXA` é **não único**. Por RN07 e requisito de reprocessamento sem duplicar, é necessária unicidade lógica — mas ela precisa considerar o *status* do evento (rejeitado/cancelado permite reemissão). DB2 não tem índice parcial; alternativas: coluna `INDATIVO CHAR(1)` + `UNIQUE (baixa…, INDATIVO)` com NULL para inativos (índice único com `EXCLUDE NULL KEYS`), ou controle no sincronizador.

**P-24 🟠 Cancelamento (110751) sem vínculo estruturado com o original**
- O 110751 deve referenciar o protocolo do 110750 (RN09). Não há coluna/tabela que ligue o evento de cancelamento ao evento original (e seu `nProt`). Sem isso, o estorno (`OPERACAO='E'`) precisa deduzir "qual evento cancelar" via `ECONF_EVENTO_BAIXA` por baixa, e uma baixa pode estar em evento rejeitado + autorizado + cancelado. A busca "evento ativo da baixa" ficará ambígua. Incluir `IDEMPRESAORIG/IDPLANILHAORIG/NUMSEQUENCIAORIG` (ou `NPROTORIG`) no registro do evento de cancelamento, ou tabela específica `ECONF_EVENTO_CANCELAMENTO`.
- Cancelamento **parcial**: um evento com 100 `detPag` com origem em N baixas. Estornar 1 baixa implica cancelar o evento inteiro e reemitir os outros pagamentos? Regra não documentada e o modelo não suporta "reemissão" (novo evento com os pagamentos remanescentes).

**P-25 🟡 FK de `IDFILA` ausente e PK larga**
- `IDFILA BIGINT` sem FK; a fila é expurgada em 30 dias, então a FK real não é viável (ou exigiria `ON DELETE SET NULL`). Então o campo é apenas informativo — documentar ou remover.
- PK de 9 colunas (~ 40+ bytes) replicada em índices; aceitável pelo volume, mas inclua o `NUMITEM` apenas se necessário. O índice `ECONFEVTBAI_BAIXA` é útil para busca por baixa; avaliar `INCLUDE (IDEMPRESA, IDPLANILHA, NUMSEQUENCIA)` (índice único não-PK) para evitar *lookup* — só vale se houver unicidade (P-23).

---

### 2.5 `ECONF_CADASTRO_MEIOS_PAGAMENTO`

**P-26 🔴 Chave `(IDEMPRESA, MEIOPGTO)` não distingue TEF de POS**
- `TIPOENVIO`: `A` automático (TEF) | `M` manual após auditoria do cAut (POS) | `N` nunca. Mas `TPAG` 03/04 (crédito/débito) é o mesmo código para TEF e POS; a diferenciação aparece em `ECONF_FILA_CAPTURA.ORIGEM` (`C` vs `P`). O cadastro por `tPag` só permite **um** comportamento por empresa+meio: ou todo cartão é automático, ou todo cartão é manual.
- O seed marca 03 e 04 como `A`; logo cartão via POS (o foco do Épico: "formas de pagamento Cartão POS onde não houve integração") nunca será `M`, e `P` na fila ficará ocioso — ou, pior, será enviado automaticamente sem auditoria do cAut.
- **Recomendação:** ou a chave passa a ser a **forma de pagamento do ERP** (`IDFORMA`/código da `FORMA_PAGREC`, que sabe se é TEF/POS) → `tPag` derivado, ou adicionar dimensão (`TIPOCAPTURA`) na chave.

**P-27 🟠 Seed incoerente com o escopo**
- Todos marcados `A` para todas as empresas: 03, 04, 10, 11, 12, 13, 17, 18, 20, 22.
  - Vales (10–13) e TED (18) não têm `cAut`/bandeira de TEF — "automático" para eles é questionável.
  - Boleto (15), duplicata (14), depósito (16), PIX dinâmico/automático (17/23), crédito em loja (21), `99` outros: **não** estão no seed. O próprio Documento de Visão usa **boleto (15)** como exemplo prático e o HU001 trata "recebimentos a prazo". Com o seed atual, o exemplo oficial **nunca** geraria evento ("meio sem cadastro nunca envia").
  - 23 (PIX automático) e 24 (Book Transfer) ausentes; **[VALIDAR]** com o consultor fiscal quais meios entram no ECONF.
- Habilitar `A` por default para **todas as empresas** vai contra o conceito do Liga/Desliga: a empresa só deve gerar se o parâmetro de habilitação (CompanyConfiguration/Painel NFC-e) estiver ligado. O seed em si não é perigoso se o switch estiver desligado por default, mas é uma segunda fonte de verdade.

**P-28 🟠 Duas fontes de verdade para "quais meios"**
- A História exige `:MEIOS_ELETRONICOS` configurável na **CompanyConfiguration** (provavelmente Mongo) e o DB2 traz `ECONF_CADASTRO_MEIOS_PAGAMENTO`. Qual prevalece? Risco de divergência entre Painel NFC-e e ERP. Definir dono do dado (idealmente DB2, já que o ERP e o PDV precisam dele) e deixar a CompanyConfiguration só com o *switch*.

**P-29 🟠 Empresas novas ficam sem cadastro (silenciosamente não enviam)**
- O seed só roda uma vez para `EMPRESA` existentes. Empresa criada depois **não tem linhas** e, por regra, "meio sem cadastro nunca envia" → não conformidade fiscal silenciosa. Opções: trigger `AFTER INSERT ON EMPRESA`, rotina na criação de empresa, ou semântica *default* diferente (ausência = valor de *template* `IDEMPRESA = 0`).
- Idem: **novo meio** criado em `FORMA_PAGREC` não entra no cadastro.

**P-30 🟡 Sem FK/validação contra `FORMA_PAGREC`**
- `MEIOPGTO VARCHAR(2)` livre; `CHECK` de domínio e FK (ou consistência por *job*) contra a tabela mestra evitam códigos órfãos. Cuidado com `MEIOPGTO` numérico vs. caractere com zero à esquerda (`'03'` vs `'3'`) — o comentário diz "2 dígitos"; criar `CHECK (LENGTH(MEIOPGTO)=2)`.
- `TIPOENVIO` default `'N'`, mas o seed insere `'A'`. Sem auditoria (usuário/data da última alteração) — mudança de `A` → `N` altera comportamento fiscal e deveria ser rastreável.

---

### 2.6 Lacunas em relação ao que o Épico/Visão pedem

**P-31 🔴 Tabelas e requisitos não cobertos pela proposta**

| Requisito | Situação na proposta |
|-----------|---------------------|
| Guarda do evento e XML (`ECONF_EVENTO` / `NOTA_FISCAL_ELETRONICA_EVENTO` + `_XML`) | Decisão em aberto no Épico ("conforme validação fiscal"); a proposta pressupõe reaproveitar `NFE_EVENTO` mas **não altera** nem valida colunas necessárias (`TPEVENTO` 110750/110751 já compatível? `nProt`, `cStat`, ambiente, XML gerado × transmitido, `DTHREVENTO`) |
| RN02 (HU002): XML gerado **e** XML assinado/transmitido, ambiente, cStat, protocolo, data/hora, situação | Não está mapeado em colunas; **[VALIDAR]** se a tabela reaproveitada já tem tudo |
| Log técnico de transmissão/retorno | Inexistente (HU002 requisito não funcional) |
| Controle de sequencial `nSeqEvento` concorrente | Inexistente (ver P-18) |
| Notificações/alertas por e-mail (regras, histórico de alertas executados) | Sem tabelas |
| Dashboard (gráficos/totais) e relatórios | Sem estrutura nem índices de suporte; consultas agregadas sobre `NFE_EVENTO` + Mongo tendem a ser caras |
| Auditoria cAut (POS) | Sem tabela; é pré-requisito do status `P` e da origem `P` |
| Envio manual para movimentos antes da implantação (Visão RN03) | Depende de dados que a fila não terá (fora da janela de 7 dias) |
| Agrupamento (RN05: um recebimento bancário liquida N títulos/NFs) | `ORIGEM='A'` na fila, mas **sem coluna de agrupamento** (ex.: `IDGRUPO`) que associe as linhas do mesmo recebimento |
| Parâmetro Liga/Desliga e janela | Fora do DB2 (CompanyConfiguration); comportamento da fila para empresa desligada (`I` vs não captura) não definido |

---

### 2.7 Arquitetura de dados MongoDB ⇄ DB2

**P-32 🟠 Consistência entre as duas bases**
- O estado "vivo" do evento fica no Mongo (`EconfEvento`), e a fila no DB2. Há dois *sources of truth* durante o ciclo de vida; a tela "Eventos pendentes" precisa de dados do DB2 (fila) **e** Mongo (evento em andamento). Risco de divergência (fila `F` consumida, mas evento não foi persistido no Mongo por falha). Não há *outbox*/*idempotency key* explícita.
- O sincronizador copia só estados finais (AUTORIZADO, CANCELADO, REJEITADO_DEFINITIVO). Eventos em `PENDENTE`/`TRANSMITINDO` ficam invisíveis para relatórios SQL e para o expurgo da fila.
- **Recomendação:** chave de idempotência (`IDEMPOTENCYKEY` ou a própria PK natural) usada em Mongo e DB2; reconciliação periódica (contagem por estado/dia).

**P-33 🟠 Re-sincronização de cancelamento e `MERGE`**
- A re-sincronização zera `synchronizationDate` do 110750 original para forçar `MERGE` do novo status. O `MERGE` precisa: (a) atualizar só colunas mutáveis (status, protocolo de cancelamento); (b) **não** apagar/reinserir filhos (P-17); (c) rodar em `REQUIRES_NEW` com *retry* idempotente.
- Janela de inconsistência: entre o 110751 autorizado e a re-sincronização, o DB2 mostra o 110750 como AUTORIZADO e a fila `B` já pode ter sido expurgada.
- Ordem de sincronização: se o 110751 for sincronizado **antes** do 110750 (por ordem de varredura), há FK/precedência a respeitar (o 110751 aponta o 110750).

**P-34 🟠 Retenção de XML (90 dias no Mongo) e DB2 como guarda oficial**
- DB2 passa a ser o **único** repositório do XML após 90 dias; 10 anos de guarda. Exige: tablespace LOB dimensionado, *backup* testado (inclui LOB), `COMPRESS`, política de *archive* de partições/retention por ano, e plano de restauração.
- Estimar volume: eventos/dia × KB por XML (assinado, com `detPag`) × 10 anos × empresas. Ex.: 50.000 eventos/dia × 6 KB ≈ 110 GB/ano só de XML (sem índices). Sem estimativa no ticket.
- Considerar **particionamento por faixa** (data do evento) em `NOTA_FISCAL_ELETRONICA_EVENTO[_XML]` para facilitar *backup*, *archive* e consultas por período; avaliar impacto no reaproveitamento de tabela já existente.
- *Validar* se o XML gravado no DB2 é **o transmitido/assinado** (e o gerado), pois a Visão exige guardar ambos.

**P-35 🟡 Transação `REQUIRES_NEW` por documento**
- Em lote grande de sincronização, 1 transação por evento é segura, mas lenta; definir tamanho de lote, *timeout* e política em caso de falha (não bloquear o resto do lote; registrar erro com contador).

---

### 2.8 Performance e escala

| # | Ponto | Recomendação |
|---|-------|-------------|
| P-36 | Fila: polling por `TIPOSTATUS='A'` com índice `(TIPOSTATUS, IDEMPRESA, IDFILA)` | Adequado para fila; marcar tabela `VOLATILE`; garantir que o `ORDER BY IDFILA` use o índice. Considerar `FETCH FIRST N ROWS ONLY` + `OPTIMIZE FOR N ROWS` |
| P-37 | Captura de baixas por `DTPAGAMENTO >= CURRENT DATE - 7 DAYS` na tabela de baixas/recebimentos | Confirmar índice em `DTPAGAMENTO` (ou *watermark* por ID). Sem índice, *table scan* a cada ciclo × empresa |
| P-38 | Índice único de 8 colunas na fila | Custo de inserção e tamanho; avaliar `CHAVEDEDUPE` hash ou reduzir colunas |
| P-39 | `DELETE` de expurgo | Lotes com `COMMIT`, índice `(TIPOSTATUS, DTCONSUMO)`, `REORG` periódico |
| P-40 | Dashboard/relatório | Tabela agregada diária por empresa/status/tpEvento (`ECONF_RESUMO_DIARIO`), alimentada pelo sincronizador, em vez de `COUNT(*)` sobre eventos |
| P-41 | `CHECK` constraints por `DROP/ADD` | Em tabelas grandes, `ADD CHECK` valida a tabela inteira; para novas tabelas, defina as `CHECK` no `CREATE TABLE` |

---

### 2.9 Segurança, LGPD e auditoria

- `CAUT` (código de autorização), `CNPJPAG`, `CNPJIF`, `CNPJRECEB`: dados fiscais; `cAut` não é PAN, mas é identificador de transação. Controlar `GRANT SELECT` para usuários de relatório e **não logar** em texto aberto (`DESCRERRO`/logs técnicos).
- Falta auditoria de quem alterou `TIPOENVIO`, quem inseriu manualmente na fila (`ORIGEM='M'`) e quem solicitou cancelamento manual (RN09). Adicionar `USUARIOINCLUSAO`/`USUARIOALTERACAO` + `DTALTERACAO`.
- Acesso à tela: "mesmos logins e senhas do CISSPoder" — garantir *role* específica por empresa para envio/cancelamento manual.
- Retenção legal (10 anos) × LGPD: manter base legal e política de expurgo documentadas.

---

### 2.10 Qualidade da modelagem e convenções

- **Nomes:** `DTCONSUMO` vs `DTULTIMATENTATIVA` (padrões `DT*` ok); `VALEVENTO` (prefixo `VAL*`) vs `VPAG`, `VPAG` replica nome da tag, mas o restante usa nomes do ERP — inconsistência que atrapalha. Padronizar (ex.: `VLPAGAMENTO`).
- `CHARACTER(1)`/`CHAR(2)` para códigos: bom; porém `DIGITOTITULO VARCHAR(2)` e `SERIENOTA VARCHAR(3)` seguem o legado — **[VALIDAR]** se os tamanhos batem exatamente com a tabela de títulos (senão FK/join implícito falha por *padding*).
- Não há FKs para `EMPRESA` na fila e em `EVENTO_*` (herdada via FK de `NFE_EVENTO`, ok), nem para título/baixa (aceitável por tabelas legadas com PK composta, mas cria órfãos). Documentar a decisão.
- A proposta mistura **tabela técnica de integração** (fila) com **tabela de guarda fiscal** (evento_*) no mesmo pacote; considerar separar em migrations distintas, pois têm ciclos de vida e retenção diferentes.
- Faltam *tests* de aceite SQL: casos de (a) duplicidade de captura, (b) estorno após expurgo, (c) NF com 100+ pagamentos, (d) nSeqEvento concorrente, (e) re-sync de cancelamento.

---

## 3. Riscos de ocorrência em produção (cenários)

| Cenário | Consequência | Mitigação principal |
|---------|--------------|---------------------|
| Reexecução da migration | `CREATE TABLE` falha e tabelas ficam sem PK/constraints | P-01 |
| Dois nós do scheduler consumindo a fila | Eventos duplicados / `nSeqEvento` queimado / rejeição por duplicidade | P-06 |
| SEFAZ/serviço fora > 7 dias | Baixas nunca capturadas, **sem alerta** | P-12 |
| Baixa lançada com data de pagamento retroativa (> 7 dias) | Evento nunca gerado | P-12 |
| Estorno físico da baixa (DELETE) | `110751` nunca gerado | P-11 |
| Cliente POS com `tPag` 03/04 | Cartão POS enviado automaticamente sem auditoria do cAut (ou nunca enviado) | P-26 |
| Empresa nova criada após o seed | Nenhum meio cadastrado → nenhum envio, sem erro | P-29 |
| NF com > 99 pagamentos do mesmo tipo | `nSeqEvento` > 99 → rejeição | P-18 |
| `DELETE` em `NOTA_FISCAL_ELETRONICA_EVENTO` (ou `MERGE` mal implementado) | Perda em cascata de pagamentos e baixas (guarda fiscal) | P-17, P-33 |
| Expurgo da fila após 30 dias + recaptura | Evento duplicado para a mesma baixa | P-15, P-23 |
| Estorno de baixa com origem em evento com N baixas | Regra de cancelamento parcial indefinida | P-24 |
| XML 90 dias → só DB2 | Perda do XML se o DB2 ainda não sincronizou (falha do sincronizador) | P-34 (só expurgar se `synchronizationDate` ≠ NULL **e** conferido) |
| Crescimento de LOB do XML (10 anos) | Estouro de tablespace/backups longos | P-34 |

---

## 4. Proposta de ajustes (DDL de referência)

> Trechos ilustrativos; ajustar tipos conforme o DDL real das tabelas legadas.

```sql
-- Fila: estado de processamento, controle de concorrência e contexto
CREATE TABLE DBA.ECONF_FILA_CAPTURA (
    IDFILA              BIGINT        NOT NULL GENERATED ALWAYS AS IDENTITY (START WITH 1 INCREMENT BY 1 CACHE 100),
    IDEMPRESA           INTEGER       NOT NULL,   -- empresa emitente da NF (definir!)
    IDEMPRESABAIXA      INTEGER       NOT NULL,
    IDCLIFOR            INTEGER       NOT NULL,
    IDTITULO            INTEGER       NOT NULL,
    DIGITOTITULO        VARCHAR(2)    NOT NULL,
    SERIENOTA           VARCHAR(3)    NOT NULL,
    IDPLANILHABAIXA     INTEGER       NOT NULL,   -- renomeado (era IDPLANILHA)
    IDPLANILHANOTA      INTEGER,                  -- NF/NFC-e de origem, resolvida na captura
    MEIOPGTO            VARCHAR(2)    NOT NULL,
    VLBAIXA             DECIMAL(15,2) NOT NULL,
    DTPAGAMENTO         DATE          NOT NULL,
    OPERACAO            CHARACTER(1)  NOT NULL,
    ORIGEM              CHARACTER(1)  NOT NULL,
    IDGRUPO             BIGINT,                   -- agrupamento de títulos (origem 'A')
    TIPOSTATUS          CHARACTER(1)  NOT NULL DEFAULT 'A',   -- + 'R' em processamento
    CODMOTIVO           VARCHAR(10),              -- motivo de I / E
    DTCAPTURA           TIMESTAMP     NOT NULL DEFAULT CURRENT TIMESTAMP,
    DTINICIOPROC        TIMESTAMP,
    IDWORKER            VARCHAR(60),
    DTCONSUMO           TIMESTAMP,
    DTULTIMATENTATIVA   TIMESTAMP,
    DTPROXIMATENTATIVA  TIMESTAMP,
    TENTATIVAS          SMALLINT      NOT NULL DEFAULT 0,
    CODERRO             VARCHAR(10),
    DESCRERRO           VARCHAR(250),
    CONSTRAINT PK_ECONFFILACAP PRIMARY KEY (IDFILA),
    CONSTRAINT CKT_ECONFFILA_OPER CHECK (OPERACAO IN ('B','E')),
    CONSTRAINT CKT_ECONFFILA_ORIG CHECK (ORIGEM  IN ('C','P','A','M')),
    CONSTRAINT CKT_ECONFFILA_STAT CHECK (TIPOSTATUS IN ('A','R','F','E','I','P'))
);

-- Dedupe lógico sem ORIGEM
CREATE UNIQUE INDEX DBA.ECONFFILA_BAIXA ON DBA.ECONF_FILA_CAPTURA
    (IDEMPRESABAIXA, IDCLIFOR, IDTITULO, DIGITOTITULO, SERIENOTA, IDPLANILHABAIXA, OPERACAO);
CREATE INDEX DBA.ECONFFILA_STATUS ON DBA.ECONF_FILA_CAPTURA (TIPOSTATUS, IDEMPRESA, IDFILA);
CREATE INDEX DBA.ECONFFILA_EXPURGO ON DBA.ECONF_FILA_CAPTURA (TIPOSTATUS, DTCONSUMO);
ALTER TABLE DBA.ECONF_FILA_CAPTURA VOLATILE CARDINALITY;

-- Pagamentos: FK sem cascata e domínios
ALTER TABLE DBA.ECONF_EVENTO_PAGAMENTO ADD CONSTRAINT FK_ECONFEVTPAG_NFEEVT
    FOREIGN KEY (IDEMPRESA, IDPLANILHA, NUMSEQUENCIA)
    REFERENCES DBA.NOTA_FISCAL_ELETRONICA_EVENTO (IDEMPRESA, IDPLANILHA, NUMSEQUENCIA)
    ON DELETE NO ACTION;
ALTER TABLE DBA.ECONF_EVENTO_PAGAMENTO ADD CONSTRAINT CKT_ECONFEVTPAG_VPAG CHECK (VPAG > 0 AND VPAG <= 9999999999999.99);
ALTER TABLE DBA.ECONF_EVENTO_PAGAMENTO ADD CONSTRAINT CKT_ECONFEVTPAG_XPAG CHECK (TPAG <> '99' OR XPAG IS NOT NULL);
ALTER TABLE DBA.ECONF_EVENTO_PAGAMENTO ADD CONSTRAINT CKT_ECONFEVTPAG_IND  CHECK (INDPAG IS NULL OR INDPAG IN ('0','1'));

-- Baixa: vínculo com o item do detPag
ALTER TABLE DBA.ECONF_EVENTO_BAIXA ADD COLUMN NUMITEM SMALLINT;   -- depois NOT NULL + FK para EVENTO_PAGAMENTO

-- Sequencial concorrente de nSeqEvento
CREATE TABLE DBA.ECONF_SEQUENCIAL (
    IDEMPRESA  INTEGER  NOT NULL,
    IDPLANILHA INTEGER  NOT NULL,
    TPEVENTO   INTEGER  NOT NULL,
    ULTIMOSEQ  SMALLINT NOT NULL DEFAULT 0,
    CONSTRAINT PK_ECONFSEQ PRIMARY KEY (IDEMPRESA, IDPLANILHA, TPEVENTO),
    CONSTRAINT CKT_ECONFSEQ CHECK (ULTIMOSEQ BETWEEN 0 AND 99)
);
```

Claim da fila (multi-instância):

```sql
SELECT IDFILA FROM DBA.ECONF_FILA_CAPTURA
 WHERE TIPOSTATUS = 'A' AND IDEMPRESA = ?
 ORDER BY IDFILA
 FETCH FIRST 50 ROWS ONLY
 FOR UPDATE SKIP LOCKED DATA WITH CS;   -- (ou UPDATE ... SET TIPOSTATUS='R' ... com verificação de linhas afetadas)
```

---

## 5. Perguntas em aberto (precisam de resposta antes do aceite)

1. **Estorno de baixa:** o ERP marca ou exclui a baixa? Existe como detectar o estorno por polling?
2. **Janela de 7 dias:** é a data do pagamento ou a de inclusão? Como tratar baixa retroativa e *backfill* ao ligar o ECONF?
3. **`NUMSEQUENCIA` em `NOTA_FISCAL_ELETRONICA_EVENTO`:** é o `nSeqEvento`? A PK inclui `TPEVENTO`? Quais colunas existem para protocolo, cStat, ambiente, XML gerado/assinado?
4. **TEF × POS:** como distinguir no cadastro de meios (mesmo `tPag`)? A chave deve ser a forma de pagamento do ERP?
5. **Quais meios** entram no ECONF (boleto 15, duplicata 14, PIX 17/20/23, vales)? Validar com consultor contábil/fiscal.
6. **Empresa da fila:** emitente da NF ou empresa da baixa? Qual empresa carrega o parâmetro Liga/Desliga?
7. **Agrupamento (RN05) e limite de 99 sequenciais:** haverá agrupamento de vários pagamentos no mesmo evento (até 100 `detPag`)? Como a fila representa o grupo?
8. **Cancelamento parcial:** o que acontece quando só uma das N baixas de um evento é estornada?
9. **`SP_PREP_TAB_COM`:** o que faz? A fila (dado transitório e central) precisa passar por ela? Conflito de `IDENTITY` entre bases?
10. **Dono da lista de meios** (`:MEIOS_ELETRONICOS` na CompanyConfiguration × `ECONF_CADASTRO_MEIOS_PAGAMENTO`)?
11. **Volumetria** (eventos/dia, tamanho do XML, nº de empresas) para dimensionamento de tablespace, particionamento e backup.
12. **Local da auditoria de cAut (POS)** e da entrada manual de bandeira/CNPJ da adquirente.
13. **Tabelas de notificação/alerta e dashboard**: entram neste ticket ou em outro? (sem DDL na proposta).
14. **Nova NT/CNPJ alfanumérico:** os campos `CNPJPAG/CNPJIF/CNPJRECEB` já estão preparados (14 posições alfanuméricas)?

---

## 6. Checklist de revisão antes do aceite

- [ ] Remover `DROP` destrutivos; script idempotente; rollback criado
- [ ] FKs sem `CASCADE` nas tabelas de guarda fiscal
- [ ] Estado `R` + colunas de *claim*/retry + job de recuperação na fila
- [ ] Captura por *watermark*/data de inclusão (não por `DTPAGAMENTO`) + reconciliação
- [ ] Índice único da fila sem `ORIGEM`; índice de expurgo `(TIPOSTATUS, DTCONSUMO)`
- [ ] `nSeqEvento` com chave/constraint por (empresa, NF, tpEvento) e limite 99 tratado
- [ ] `NUMITEM` em `ECONF_EVENTO_BAIXA` + vínculo do 110751 com o 110750 original
- [ ] Cadastro de meios: dimensão TEF/POS, seed revisado, tratamento para empresas/meios novos
- [ ] `CHECK`s de domínio (`TPAG`, `INDPAG`, `VPAG`, `XPAG` se 99, tamanho de CNPJ) em `ECONF_EVENTO_PAGAMENTO`
- [ ] Definição da fonte de verdade (Mongo × DB2) e da reconciliação entre as bases
- [ ] Estimativa de volume + tablespace/LOB/compressão/backup para guarda de 10 anos
- [ ] `GRANT`s, `RUNSTATS`, `VOLATILE`, comentários de coluna completos
- [ ] Casos de teste SQL de duplicidade, concorrência, estorno pós-expurgo e re-sincronização
