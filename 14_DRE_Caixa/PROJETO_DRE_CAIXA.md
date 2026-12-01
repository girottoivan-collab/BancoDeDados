# Projeto DRE em Regime de Caixa

Diretório padrão do projeto: `14_DRE_Caixa`. Este arquivo é o diário vivo: tudo o que for decidido ou descoberto entra aqui, em ordem cronológica no final (seção 9) e consolidado nas seções temáticas.

## 1. Objetivo

Módulo web moderno de DRE em regime de caixa, com treeview: grupos sintéticos expansíveis até as subcontas e, depois, os lançamentos. Os dados são extraídos do DB2 para uma aplicação leve em Docker com PostgreSQL acoplado.

Arquitetura alvo: `DB2 (somente leitura) -> extrator (ETL) -> PostgreSQL -> API -> frontend web`, tudo em Docker Compose. O plano completo de etapas está na seção 8.

## 2. Ambiente e conexão

| Item | Valor |
|---|---|
| Servidor DB2 | 10.250.4.67, porta 50500 |
| Banco / alias local | QUEIROZ (já catalogado no DB2 client desta máquina) |
| Versão | DB2/LINUXX8664 11.5.9.0 |
| Usuário | `dba` (senha **não** fica registrada aqui) |
| Schema | `DBA` |

Como conectar (método padrão do workspace, ver `00_referencias/METODO_CONEXAO_DB2.md`):

```powershell
db2cmd /c /w /i db2 -tf script.sql   # script.sql começa com: connect to QUEIROZ user dba using <SENHA>;
```

Observações:
- A senha informada tinha um ponto final (`...E10.`). A autenticação só funcionou **sem** o ponto final.
- Para o ETL, o usuário deve ser trocado por um usuário **somente leitura** (ver pendências).
- Credenciais nunca vão para o repositório: usar `.env` fora do git.

## 3. Tabelas de configuração da DRE (escopo informado)

Cardinalidade em 2026-11-17:

| Tabela | Linhas | Papel |
|---|---|---|
| `DRE_CAIXA` | 1 | Cabeçalho da configuração/versão da DRE |
| `DRE_CAIXA_EMPRESA` | 2 | Empresas que usam a configuração |
| `DRE_GRUPO` | 41 | Catálogo de grupos (linhas) da DRE |
| `DRE_ESTRUTURA` | 41 | Ordem e natureza de cada grupo na DRE |
| `DRE_ESTRUTURA_COMPOSICAO` | 99 | O que compõe cada linha (contas e outros grupos) |
| `DRE_CAIXA_CONTAS_BASE` | 21 | Contas contábeis que definem o "caixa" |
| `DRE_CAIXA_RELACIONA_CONTA` | 3 | Conta contrapartida por tipo de movimento (R/P) |
| `DRE_CAIXA_ESTRUTURA` | 0 | **Vazia**; mesmas colunas da `DRE_GRUPO` (provável legado) |

### 3.1 Colunas e chaves

- `DRE_CAIXA` (PK `IDDRECAIXA`): `IDDRECAIXA`, `DTFIMVIGENCIA`, `DESCRICAO`, `IDUSUARIO`, `DTHORAALTERACAO`.
- `DRE_CAIXA_EMPRESA`: `IDDRECAIXA`, `IDEMPRESA`.
- `DRE_GRUPO` (PK `IDDREGRUPO`): `IDDREGRUPO`, `DESCRICAO`, `TIPOAGRUPADOR` (T totalizador / A agrupador), `OBSERVACAO`.
- `DRE_ESTRUTURA` (PK `IDESTRUTURA`): `IDESTRUTURA`, `IDDRECAIXA`, `IDDREGRUPO`, `NUMSEQUENCIAGRUPO` (ordem de exibição), `TIPONATUREZA` (C crédito / D débito / T total).
- `DRE_ESTRUTURA_COMPOSICAO` (PK `IDESTRUTURACOMPOSICAO`): `TIPOCOMPOSICAO` (A grupo / C conta contábil), `IDESTRUTURA` (linha pai), `IDCTACONTABIL` (quando C), `IDDREGRUPO` (quando A), `TIPOVALORGRUPO` (S soma / D desconta).
- `DRE_CAIXA_CONTAS_BASE` (PK `IDDRECAIXA + IDCTACONTABIL`): `IDUSUARIO`, `DTHORAALTERACAO`.
- `DRE_CAIXA_RELACIONA_CONTA` (PK `IDCODIGO`): `DESCRICAO`, `IDCTACONTABIL`, `TIPOMOVIMENTO` (R contas a receber / P contas a pagar).
- Plano de contas: `CONTABIL_PLANO_CONTAS` (416 contas): `IDCTACONTABIL`, `CLASSIFICACAO`, `DESCRCTACONTABIL`, `TIPOCTACONTABIL` (A analítica / S sintética), `TIPONATUREZA`, `FLAGCTABANCARIA`, `NIVEL`.
- Não há FKs declaradas entre essas tabelas; os relacionamentos são lógicos.

### 3.2 Configuração atual

- `DRE_CAIXA` id 1: "DRE REGIME DE CAIXA - HOMOLOGAÇÃO", vigência até 31/12/2099, criada pelo usuário 6 em 2026-01-19. Empresas 1 e 2.
- **Contas base do caixa (21):** caixas 1110101-1110105, bancos 1110201-1110210, bancos "título cap./rend. fácil/inv. fácil" 11102111-11102115 e aplicação financeira 1110301.
- **Relaciona conta:** R -> 3110102 (venda a prazo, "Agrupamentos à Receber"); P -> 4210299 (outras despesas, "Agrupamentos à Pagar"); R -> 3110103 (venda em cartão POS, "Cartões").

## 4. Estrutura da DRE (como está parametrizada)

Cada linha de `DRE_ESTRUTURA` tem um grupo. Linhas **A** (agrupador) somam contas ou outros grupos. Linhas **T** (totalizador) somam/descontam outros grupos.

| Seq | Grupo | Tipo | Natureza | Composição |
|---|---|---|---|---|
| 1 | Receita operacional bruta | T | T | + grupo 2 |
| 2 | Venda de mercadorias | A | C | contas 31102, 31101, 1120501 |
| 3 | Deduções e abatimentos | T | T | + grupo 4 |
| 4 | Deduções de vendas | A | D | contas 31103, 2110304 |
| 5 | Receita operacional líquida | T | T | + grupo 1 - grupo 3 |
| 6 | Custo operacional bruto (CMV) | T | T | + grupo 7 |
| 7 | Custo da mercadoria vendida | A | D | conta 11301 |
| 8 | Lucro operacional bruto | T | T | + grupo 5 - grupo 6 |
| 9 | Despesas operacionais | T | T | + grupos 10, 11, 12, 13 |
| 10-13 | Comerciais / Administrativas / Pessoal / Tributárias | A | D | contas 42101 / 42102 / 42103 / 42104 |
| 14 | Outras receitas operacionais | T | T | + grupos 15, 16, 17 |
| 15 | Receitas com investimentos | A | C | contas 123, 124 |
| 16 | Receitas com empréstimos | A | C | contas 22101, 22102, 21109 |
| 17 | Outras receitas | A | C | 17 contas (ver 7) |
| 18 | Outras despesas operacionais | T | T | + grupos 19, 20, 21 |
| 19 | Despesas com investimentos | A | D | contas 123, 124, 2110403 |
| 20 | Despesas com empréstimos | A | D | contas 21109, 22101, 22102 |
| 21 | Outras despesas | A | D | 11 contas (ver 7) |
| 22 | Resultado antes das rec./desp. financeiras | T | T | + grupo 8 - 9 + 14 - 18 |
| 23-24 | Receitas financeiras | T / A | C | conta 31201 |
| 25-26 | Despesas financeiras | T / A | D | conta 42105 |
| 27 | Resultado operacional | T | T | + 22 + 23 - 25 |
| 28-30 | Receitas não operacionais | T / A / A | C | contas 32101; 2410101 e 32102 |
| 31-33 | Despesas não operacionais | T / A / A | D | contas 42201; 42202 e 32102 |
| 34-35 | Despesas indedutíveis | T / A | D | sem contas na composição |
| 36 | Resultado antes do IRPJ e CSLL | T | T | + 27 + 28 - 31 - 34 |
| 37-38 | Provisão CSLL | T / A | D | conta 4310102 |
| 39-40 | Provisão IRPJ | T / A | D | conta 4310101 |
| 41 | Resultado do exercício | T | T | + 36 - 37 - 39 |

Observação: a ordem da tabela segue `NUMSEQUENCIAGRUPO`; a composição vem de `DRE_ESTRUTURA_COMPOSICAO` com `TIPOVALORGRUPO` (S soma, D desconta).

## 5. Lógica de caixa (confirmada pela consulta analítica, seção 6)

1. **Universo de caixa:** o que entra ou sai das 21 contas de `DRE_CAIXA_CONTAS_BASE` (caixas, bancos, aplicação) é movimento de caixa. Os títulos baixados, os lançamentos contábeis, o front/PDV, adiantamentos e cheques ligados a essas contas formam o universo.
2. **Classificação:** cada movimento é classificado pela **conta de contrapartida** (a outra perna), casada com a composição da DRE por **prefixo** de `IDCTACONTABIL` e pela **natureza do lançamento (C/D)**.
3. **Contas a receber/pagar:** `DRE_CAIXA_RELACIONA_CONTA` define contas de agrupamento (venda a prazo, cartão POS, outras despesas) usadas pelos processos de apoio, como `SP_PROCESSAFILADRE`.
4. **Treeview:** nível 1 = grupo/linha da DRE, nível 2 = conta sintética configurada, nível 3+ = subcontas analíticas (por `CLASSIFICACAO`), último nível = lançamentos.

## 6. Consultas-base e tabela fato (analisadas em 2026-11-17)

Arquivos na pasta do projeto:
- `SELECT ANALITICO (2).txt`: consulta que gera os **lançamentos** (um por movimento). É a fonte da tabela fato.
- `SELECT SINTETICO (1).txt`: **mesma** consulta como subselect, agrupada por `DTPAGAMENTO` e conciliada com `CONTABIL_SALDO` das contas base. Serve de **controle de qualidade** (colunas `SALDODRE`, `SALDOCONTABASE`, `DIFERENCA`).

### 6.1 Parâmetros

`:RA_DTINI`, `:RA_DTFIM` (período), `:RA_IDEMPRESA`, `:RA_IDPLANILHAS` (0 = todas) e `:RA_IDCTACONTABIL` (0 = todas).

### 6.2 Estrutura da consulta analítica

Um `UNION ALL` de 7 blocos, cada um com um `CONT` fixo, seguido do enriquecimento com a estrutura da DRE:

| CONT | Origem | O que captura |
|---|---|---|
| 1 | `CONTAS_PAGAR_BAIXAS` + `CONTAS_PAGAR` | Pagamentos de títulos, lançados como **débito** na conta de contrapartida (`IDCTACONTABILCONTRAPARTIDA`) |
| 2 | `CONTAS_RECEBER_BAIXAS` + `_DETALHES` + `FORMA_PAGREC` | Recebimentos de títulos, como **crédito** na contrapartida; trata desconto concedido e juros proporcionais |
| 3 | `CONTABIL_MOVIMENTO` | Juros/descontos (contas de `CONFIG_CAIXA`), taxas de administradoras e despesas, com rateio pelo fator de juros e dedução de cheques |
| 4 | `CONTABIL_MOVIMENTO` | Demais lançamentos contábeis ligados a planilhas do caixa, excluindo os já cobertos pelos blocos 1-3 |
| 5 | Função `UF_REPROCESSADOR_CONTABIL_FRONT_V2` | Movimento de caixa do front (PDV), por caixa e dia |
| 6 | `ADIANTAMENTO_BAIXA` + `ADIANTAMENTO` | Baixas de adiantamentos (fornecedor/cliente/outros) |
| 7 | `CHEQUES_MOVIMENTO` | Cheques ligados a pagamentos |

Enriquecimento final:
```
TMP LEFT JOIN DRE_ESTRUTURA_COMPOSICAO ON TMP.IDCTACONTABIL LIKE (comp.IDCTACONTABIL || '%')   -- casa por PREFIXO
    LEFT JOIN DRE_ESTRUTURA ON estrutura = composição AND DRE_ESTRUTURA.TIPONATUREZA = TMP.TIPONATUREZALCTO
```
Resultado: cada lançamento recebe `IDDREGRUPO`.

**Confirmado:** o grupo é decidido pela **natureza do lançamento (C/D)**. É por isso que a mesma conta aparece em grupos de receita e de despesa (resolve o achado 2 da seção 7).
**Confirmado:** contas sintéticas na composição cobrem as subcontas pelo prefixo de `IDCTACONTABIL`. É a base da treeview.

### 6.3 Tabela fato `DBA.DRE_DETALHES`

Colunas: `NUMCONSULTA`, `BUSCAPLANILHA`, `IDCTACONTABIL`, `IDPLANILHA`, `TIPONATUREZALCTO`, `VALCTACONTABIL` (decimal 15,2), `ORIGEMMOVIMENTO`, `DTPAGAMENTO`, `IDEMPRESA`, `TIPONATUREZACTA`, `COMPLEMENTO`, `FLAGAGRUPADO`, `IDUSUARIO`, `IDCAIXA`, `IDRECEBIMENTO`, `IDABERTURA`, `IDDREGRUPO`, `IDDRECAIXA`. Sem índices e sem PK.

Mapeamento da consulta: `CONT` -> `NUMCONSULTA`, `VALCREDITO+VALDEBITO` -> `VALCTACONTABIL`. `BUSCAPLANILHA` e `IDDRECAIXA` não vêm da consulta.

Estado em 2026-11-17:
- **2.142.391 linhas**, de 11/05/2024 a 23/04/2026 (empresa 1: 741.696; empresa 2: 1.400.695).
- `IDDRECAIXA` e `BUSCAPLANILHA` estão **sempre nulos**.
- `NUMCONSULTA` só tem os valores 1 a 5: **os blocos 6 (adiantamentos) e 7 (cheques) não estão na tabela**.
- 3.390 linhas sem `IDDREGRUPO` (804 na empresa 1, 2.586 na empresa 2).
- Volume por mês cresce até 187 mil (jan/2026) e cai para 2.862 em mar/2026 e 9 em abr/2026: **a carga está defasada ou parada** desde cerca de março de 2026.
- Origens: SIT, FRE, TES, CAI, COB, NFS, CTB, NFE, AVU.
- Faltam na tabela campos úteis para drill-down e carga incremental: `IDTITULO`, `DIGITOTITULO`, descrição da conta, nome do usuário e `DTALTERACAO`.
- Não há trigger nem rotina que escreva nela; **a carga é feita por algo externo** (ver pendências).

### 6.4 Rotina de apoio `SP_PROCESSAFILADRE(IN_DTINI, IN_DTFIM)`

Não escreve em `DRE_DETALHES`. Ela preenche a fila `CONTAS_RECEBER_DRE_PROCESSAR` e atualiza a **conta de contrapartida** dos títulos a receber (`IDCTACONTABILCONTRAPARTIDA`, a partir de `FORMA_PAGREC`/`OPERACAO_INTERNA`). A consulta analítica depende disso (bloco 2 exige contrapartida não nula). **Ela precisa rodar antes da extração.**

### 6.5 Volumes das origens (para dimensionar o ETL)

`CONTABIL_MOVIMENTO` 1,9 M; `CONTAS_RECEBER_BAIXAS` 1,7 M; `CONTAS_RECEBER_BAIXAS_DETALHES` 1,7 M; `CONTAS_PAGAR_BAIXAS` 52 mil; `CHEQUES_MOVIMENTO` 1,8 mil; `ADIANTAMENTO_BAIXA` 1 mil; `CONTABIL_SALDO` 39 mil.

### 6.6 Pontos de atenção na consulta

1. **Precedência no `WHERE` final:** `(A) AND EST.IDDREGRUPO IS NOT NULL OR NOT EXISTS (...)`. O `AND` vale só para o primeiro ramo, então o filtro `:RA_IDCTACONTABIL` **não se aplica** às contas sem mapeamento. Elas sempre entram, com `IDDREGRUPO` nulo (explica as 3.390 linhas sem grupo). Provavelmente falta um parêntese. **Validado pelo usuário como funcional**; mantido como está, e as contas sem grupo aparecem na linha "Não classificado" da interface.
2. **Perda silenciosa:** se a conta tem composição mas a natureza do lançamento não bate com nenhuma estrutura, a linha é descartada (nem sai como "sem grupo").
3. **Risco de duplicidade:** o casamento por `LIKE prefixo%` duplica um lançamento se duas composições cobrirem a mesma conta por prefixos diferentes (por exemplo uma sintética e uma analítica filha). Precisa de teste.
4. **Custo:** subselects correlacionados, `LATERAL` e a função de tabela `UF_REPROCESSADOR_CONTABIL_FRONT_V2` por caixa/dia. A extração deve ser em janelas pequenas (dia ou semana, por empresa), nunca anos de uma vez.
5. `IDDRECAIXA` não é considerado: a consulta lê a composição de **todas** as DREs. Hoje só existe a DRE 1, mas isso quebra se houver uma segunda versão.
6. O bloco 1 usa `DISTINCT` e o 2 não; vale conferir se isso gera diferença entre blocos.

### 6.7 Outras tabelas de processamento (não usadas pela consulta)

`DRE_CAIXA_PROCESSAR` (2 colunas), `DRE_CAIXA_PROCESSADO`, `DRE_CAIXA_DETALHES`, `DRE_CONTROLE_DATA` e `CONFIG_CLASSIF_DRE` (14 linhas, mapeia `NUMESTRUTURA` para classificação; pertence à DRE por competência). Parecem de uma versão anterior da DRE; a confirmar.

## 7. Achados e pontos de atenção

1. `DRE_CAIXA_ESTRUTURA` está vazia e duplica a `DRE_GRUPO`. Confirmar se é legado e pode ser ignorada.
2. **Mesma conta em mais de um grupo**, em sentidos opostos. Exemplos: 42101-42104 e 31101 aparecem em "Outras receitas" (17, C) e em "Outras despesas" (21, D); 123/124 estão em receitas (15) e despesas com investimentos (19); 21109/22101/22102 estão em receitas (16) e despesas com empréstimos (20); 32102 está em 30 e 33. **Resolvido:** a consulta analítica casa a composição com a natureza do lançamento (C/D), então o sentido do movimento decide o grupo (seção 6.2).
3. Grupos sem conta: 34/35 (Despesas indedutíveis) não têm composição de contas.
4. Contas que parecem de balanço compondo linhas da DRE (1120501 Cheques a receber em Vendas; 11301 Estoque em CMV; 2110304 Crédito devol. clientes em Deduções). É coerente com caixa, mas precisa de validação.
5. Contas base com `FLAGCTABANCARIA = F` (1110101-1110105, 11102115, 1110301) e as demais com `T`; entender o impacto.
6. Linhas de resultado 22/27/36 usam sinais mistos (S/D) que precisam ser reproduzidos exatamente no motor de cálculo.
7. A configuração atual se chama "HOMOLOGAÇÃO"; confirmar se já reflete a regra final.
8. Há 2 empresas; confirmar se o módulo será multiempresa e se haverá consolidado.

## 8. Plano de etapas

1. **Descoberta e regras de negócio:** validar a hipótese da seção 5 e os pontos da seção 7 com a contabilidade; obter uma DRE de caixa de referência (planilha) para reconciliação.
2. **Análise do DB2:** mapear as tabelas de movimento contábil e financeiro (`CONTABIL_MOVIMENTO`, `CONTAS_PAGAR`, `CONTAS_RECEBER`, extrato bancário, `DRE_CAIXA_*`), volumetria, índices, datas e campos de estorno.
3. **Requisitos:** funcionais (treeview, filtros, comparativos, drill-down, exportação) e não funcionais (desempenho, segurança, auditoria).
4. **Modelagem PostgreSQL:** schemas `staging`, `dw` (dimensão de conta hierárquica, grupos/estrutura, fato de movimento de caixa) e `dre` (views/materialized views, controle de ETL).
5. **Extrator (ETL):** driver DB2, carga completa das dimensões (configuração DRE, plano de contas) e carga dos movimentos executando a **consulta analítica** em janelas pequenas (dia/semana, por empresa). Antes de cada janela, rodar `SP_PROCESSAFILADRE`. Grava na fato do PostgreSQL por **substituição da janela** (apaga e insere por empresa e período), em vez de UPSERT, porque a consulta não tem chave natural. Validação de cada janela com a consulta sintética (saldo DRE x `CONTABIL_SALDO`), agendamento e logs. A fato do Postgres deve ser um superconjunto de `DRE_DETALHES` (incluindo o bloco `CONT`, `IDTITULO`, `DIGITOTITULO`, descrição da conta e `DTALTERACAO`).
6. **API:** endpoints de DRE em árvore, drill-down paginado, filtros, status do ETL e exportação.
7. **Frontend:** tabela em árvore com meses/acumulado/AV%, filtros, painel de lançamentos, KPIs e tema claro/escuro.
8. **Docker Compose:** `postgres`, `extractor`, `api`, `web`; `.env`; healthchecks; backup.
9. **Testes e reconciliação:** resultado do sistema x DRE de referência, mês a mês.
10. **Implantação e operação:** homologação, produção, runbook, monitoramento.

## 9. Diário de evolução

### 2026-11-17
- Definido `14_DRE_Caixa` como diretório do projeto e criado este documento.
- Conexão ao DB2 `QUEIROZ` (10.250.4.67:50500) validada; senha só funcionou sem o ponto final.
- Lidas as 8 tabelas de configuração informadas (conteúdo completo, colunas, chaves, comentários).
- Documentada a estrutura da DRE (seção 4), a hipótese de lógica de caixa (seção 5) e os achados (seção 7).
- Adicionadas e lidas as consultas `SELECT ANALITICO` e `SELECT SINTETICO` (seção 6): 7 blocos de origem, enriquecimento por prefixo e natureza C/D, conciliação com `CONTABIL_SALDO`.
- Analisada a `DRE_DETALHES`: 2,14 M linhas, 11/05/2024 a 23/04/2026, `IDDRECAIXA` sempre nulo, sem os blocos 6 e 7, sem índices, carga aparentemente parada desde ~março/2026.
- Analisada a `SP_PROCESSAFILADRE`: apoio que define a contrapartida dos títulos a receber; deve rodar antes da extração.
- Registrados 6 pontos de atenção na consulta (seção 6.6), com destaque para a precedência `AND/OR` do `WHERE` final.
- Decisão de desenho do ETL: executar a consulta analítica por janelas e gravar no Postgres por substituição de janela, conciliando com a sintética.

### 2026-11-17 (continuação): respostas do usuário e implementação
- **Respostas:** (1) a `DRE_DETALHES` é alimentada por uma aplicação Java que não está neste banco; a carga existente foi **manual por INSERT** (arquivo `Insert_DRE_DETALHES_20102026.sql`, que é a analítica embrulhada em `INSERT ... SELECT`). (2) Blocos 6 e 7 **devem entrar** na DRE. (3) O `WHERE` final foi validado e está funcional. (4) A fato do Postgres **pode ter colunas extras**. (5) Arquitetura desejada: **um container de banco e um da aplicação**.
- **Achado crítico: a `DRE_DETALHES` está duplicada.** Em 10/02/2026 ela tem 6.480 linhas contra 2.132 chaves distintas (a maioria repetida 3×). Globalmente, 2,14 M linhas para 1,08 M combinações distintas. Isso é consequência de cargas manuais repetidas. **Não usar a tabela como fonte**: o ETL extrai direto da consulta analítica.
- **Medição da consulta analítica no DB2 (empresas 1 e 2):** 2.185 linhas em 5,0 s (10/02/2026), 2.365 em 5,5 s (05/12/2025), 1.255 em 2,9 s (12/06/2024). Histórico completo (~900 dias): cerca de 1 a 1,5 h.
- **Bloco 6 confirmado:** aparece nos dados (1 linha de adiantamento em 10/02/2026). O bloco 7 depende de haver cheques de pagamento no período.
- **Descoberta técnica:** o `ibm_db` devolve `DECIMAL` como texto com **vírgula** (locale do cliente), por exemplo `'11,4900000000000000000'`. O ETL converte com `Decimal(str.replace(',', '.'))`. No container usamos `DB2CODEPAGE=1208` para os acentos.
- **Descoberta técnica:** o bloco 2 pode devolver linhas de outra empresa (`IDEMPRESABAIXA` ≠ empresa pedida, por causa do `OR EXISTS`). Por isso o ETL roda **todas as empresas na mesma consulta** e substitui a janela por data, nunca por empresa.
- **Projeto criado** (seção 11), com extrator, API, interface web e Docker Compose (2 containers).
- **Validação ponta a ponta** (PostgreSQL embarcado local + DB2 real, sem Docker): schema aplicado, ETL de 09-10/02/2026 com 6.918 linhas, **idempotente** (2ª execução com o mesmo resultado), 13 testes de endpoint (200/400/401 conforme esperado) e conciliação do período com diferença de **R$ -0,02**.
- **Contas sem grupo na DRE** (aparecem na linha "Não classificado"): semana de 09 a 15/02/2026 somou R$ 52.933,49 em 5 contas: 2110101 Fornecedores de Mercadoria (R$ 21.339,02), 2110701 ICMS a Pagar (R$ 22.598,30), 2440101 Ajustes de Exercícios Anteriores (R$ 7.409,25), 2110508 Diárias a Pagar (R$ 960,00) e 2110404 Seguros a Pagar (R$ 626,92). Precisa de decisão da contabilidade sobre o grupo de cada uma.
- **Conciliação semanal (09-15/02/2026):** saldo DRE -15.573,53 contra saldo das contas base -16.234,63, diferença de R$ 661,10 (nos 2 primeiros dias a diferença foi de R$ -0,02). A consulta sintética mostra em qual dia; investigar.
- **Ainda não testado:** a construção das imagens e a subida via `docker compose` (Docker não está instalado nesta máquina). A parte Python/SQL foi testada com Python 3.9 e PostgreSQL embarcado; o `Dockerfile` usa Python 3.11 e `ibm_db` 3.3.0, que baixa o clidriver da IBM na instalação.
- **Próximos passos:** (a) subir via Docker em uma máquina com Docker e rodar o `--backfill`; (b) decidir os grupos das 5 contas não classificadas; (c) investigar a diferença de R$ 661,10 da semana de 09-15/02; (d) definir autenticação de usuários; (e) criar usuário DB2 somente leitura; (f) solicitar DRE de referência para reconciliação.

### 2026-11-17 (ambiente Docker na máquina de desenvolvimento)
- Instalados via winget: **Docker Desktop 4.99.0** (Docker 29.9.3, Compose 5.7.0) e o componente **WSL2** (`wsl --install --no-distribution`). Nenhuma distribuição Linux foi instalada.
- Máquina: Dell Latitude 3540 (i7-1355U, 15,7 GB RAM, 165 GB livres). Hipervisor ativo; Plataforma de Máquina Virtual, WSL e Hyper-V habilitados.
- Criado o `.env` local (ignorado pelo git) com as credenciais do DB2 informadas e **senha do Postgres e token administrativo gerados aleatoriamente**. `docker compose config` valida sem erros.
- Antes do reinício o motor respondia 500 (`virtualization-not-detected`). **Depois de reiniciar o Windows o motor subiu normalmente** (Docker 29.9.3, backend WSL2).
- **Containers no ar** (`docker compose up -d --build`): `dre-db` (PostgreSQL 16, healthy, sem porta publicada) e `dre-app` (healthy, `127.0.0.1:8080`). Schema `dre` criado (14 objetos). Agendamento ativo: `0 2 * * *` (America/Cuiaba).
- **Carga de teste dentro do container** (`docker compose exec app python -m dre.etl --inicio 2026-02-09 --fim 2026-02-10`): conexão ao DB2 a partir do container OK; 6.918 linhas (4.733 em 09/02, 68,7 s com cache frio; 2.185 em 10/02, 5,8 s). Resultado idêntico ao do teste com Postgres embarcado: Receita Bruta 540.790,48; Resultado do Exercício -75.122,04; Não classificado 21.097,27; conciliação -0,02. Acentos corretos no Postgres (`DB2CODEPAGE=1208`).
- **Acesso:** usar `http://127.0.0.1:8080`. Com `localhost`, o cliente do PowerShell resolve primeiro para IPv6 e dá timeout. A porta agora é publicada só em `127.0.0.1` (`APP_BIND` no `.env`, padrão seguro enquanto não há login).
- **Acesso pela rede (2026-11-17):** `APP_BIND=0.0.0.0` no `.env` e container recriado; a porta 8080 escuta em todas as interfaces. URLs: `http://10.10.101.210:8080` (Ethernet 2, rede de domínio `intranet.ciss`) e `http://192.168.18.13:8080` (Wi-Fi "Ivan 8", perfil Público). O firewall do Windows já permite a entrada porque o `com.docker.backend.exe` tem regra TCP (qualquer porta, qualquer origem) nos perfis Domínio e Público; uma regra própria não foi necessária. **Não testado a partir de outra máquina** (apenas do próprio host pelos dois IPs).
- **Risco:** a aplicação **não tem login**; qualquer máquina que alcance o IP vê a DRE e os lançamentos. A rede Wi-Fi está no perfil Público. Para limitar à rede corporativa, usar `APP_BIND=10.10.101.210` (o IP pode mudar por DHCP) ou implementar autenticação.
- **Falha de acesso por outro PC na VPN (diagnóstico):** `http://10.10.101.210:8080` não abre de outro PC conectado à VPN. Causa na topologia, não no app nem no firewall do Windows: a `Ethernet 2` é um adaptador **Fortinet SSL VPN** (IP `10.10.101.210` entregue pelo gateway `10.10.101.211`, que não responde ping) em **split tunnel**; esta máquina só tem rota `/32` para o próprio IP e rotas para redes corporativas específicas, **nenhuma rota para o pool 10.10.101.0/24**. Tráfego entre dois clientes da VPN depende de o FortiGate permitir (política SSL-VPN para SSL-VPN) e de o outro PC ter rota para o pool; isso é configuração da equipe de rede. O Wi-Fi (`192.168.18.13`) é uma rede doméstica/local: só alcança dispositivos dessa LAN.
- **Recomendação:** hospedar o `docker compose` em um servidor na rede corporativa (por exemplo uma VM na mesma rede do DB2, 10.250.x), com login de usuários. A máquina de desenvolvimento fica só para validação.
- **Múltiplas bases e painel de carga (2026-11-17):** implementados (README, seção "Administração"). Conexão = base DB2 + banco PostgreSQL próprio na mesma instância; uma conexão fica ativa e define o que a DRE mostra. Cadastro no banco de controle `dre_admin`, senhas cifradas com Fernet (`APP_SECRET_KEY`). A conexão `QUEIROZ` foi semeada a partir do `.env` apontando para o banco já existente `dre_caixa` (dados mantidos). Painel `/admin.html`: situação, progresso por janela com ETA, cancelamento, carga manual por período, histórico com tempo por janela e cobertura mensal. Cargas por base: uma por vez (trava no PostgreSQL); `agendar` por conexão controla a carga das 02:00.
- **Testes dessa entrega (Docker, DB2 real):** token (401/200), validações de nome de banco (400), senha errada sem vazar a senha, criação de 2ª conexão com banco `dre_teste` criado e migrado, carga manual de 3 dias acompanhada (0/3 → 3/3; 8.786 linhas; 2ª tentativa simultânea recusada com 409), troca da base ativa (dados da DRE trocam, valores de 09-10/02 idênticos nas duas bases), exclusão da ativa recusada, cancelamento (`cancelada` após 2 de 8 janelas), queda do container durante a carga (marcada `interrompida`). A base de teste foi removida ao final. **A interface HTML/JS foi carregada e teve a sintaxe verificada, mas não foi exercitada num navegador por mim.**
- **Achado na conciliação:** 11/02/2026 diverge em **R$ 270,49** entre o saldo da DRE e o saldo das contas base (09/02: 0,00; 10/02: -0,02). Junto com os R$ 661,10 da semana 09-15/02, indica um padrão a investigar a partir de 11/02.
- **Validação da divergência (2026-11-18): causa encontrada, a consulta analítica NÃO foi alterada.** Carregadas 09 a 15/02/2026; diferença DRE x saldo contábil: 09/02 0,00; 10/02 -0,02; 11/02 +270,49; 12/02 +89,77; 13/02 +15,98; 14/02 +284,88; 15/02 0,00 (soma 661,10). Método: (1) `CONTABIL_SALDO` das contas base = soma de `CONTABIL_MOVIMENTO` (confere ao centavo; o saldo está correto); (2) comparação por origem de movimento no dia 11/02 isolou a diferença em `FRE` (+3.270,49) e `ADT` (-3.000,00); (3) os 3.000,00 são a mesma planilha 2418099 (recebimento de título + adiantamento, sem conta base) e se anulam na DRE; (4) o resto são **baixas de contas a receber de origem FRE (recebimento de título no PDV, em dinheiro) cuja planilha não tem nenhum lançamento em `CONTABIL_MOVIMENTO`**. O bloco 2 parte de `CONTAS_RECEBER_BAIXAS` e as conta; a sintética parte do saldo contábil e não as vê. Resultado por dia: 11/02 = 198,24 (planilha 2418057) + 72,25 (2417912) = 270,49; 12/02 = 89,77 (2420838); 13/02 = 15,98 (2426333); 14/02 = 157,13 (2432018) + 127,75 (2430702) = 284,88. Fecha ao centavo nos quatro dias. Outras baixas FRE sem lançamento (ex.: 2415296, 2415890, 2417408) se compensam por um débito do bloco 1 e não geram diferença. Os recebimentos existem em `FRCAIXA_RECEBIMENTO` (dinheiro, caixas 201/203/204/206), logo o caixa entrou; o que falta é a contabilização no DB2. **Decisão:** manter a consulta, pois excluí-las tiraria da DRE de caixa dinheiro realmente recebido. Não há versão de backup da consulta porque ela não mudou. A diferença é um problema de qualidade da origem e deve ser tratada com a contabilidade. **O -0,02 de 10/02** está na origem `CAI` (não localizado; provável arredondamento do rateio de desconto no bloco 2).
- **Consulta analítica v2 aplicada (2026-11-25):** ajustes do usuário colados e aplicados em `app/sql/analitico.sql` (mantida a projeção externa estendida da carga). Backup da anterior: `app/sql/analitico_v1_bkp.sql`. Diferenças v1 → v2: (1) bloco 2: o `EXISTS` em `CONTAS_PAGAR_BAIXAS` passou a exigir também `CP.IDRECEBIMENTO = CS.IDAPROPRIACAOCREDITOVENDA`; (2) bloco 4: novo filtro `CM3.COMPLEMENTO NOT LIKE '%[CONFORME MOVIMENTO DO CAIXA%'` no `EXISTS` de `CONTABIL_INTEGRACAO`. Conferido por diff contra o texto colado (só difere um comentário). Recarregado 09-15/02/2026 (13.507 linhas): diferença DRE x saldo contábil 09/02 -1,26 (v1: 0,00); 10/02 -2,52 (-0,02); 11/02 270,49 (igual); 12/02 87,16 (89,77); 13/02 15,98 (igual); 14/02 205,70 (284,88); 15/02 0,00. Comparação linha a linha v1 x v2 no DB2: só o bloco 2 muda, removendo linhas de recebimento pequenas (planilhas 2405904 R$ 1,26; 2411638 R$ 2,50; 2418900 R$ 2,00; 2420186 R$ 0,61; 2428019 R$ 0,07; 2431895 R$ 11,12; 2430172 CAI R$ 67,99). Essas linhas estavam conciliadas; as linhas causadoras da divergência (198,24; 72,25; 89,77; 15,98; 157,13; 127,75) continuam na v2. O total absoluto parece menor, mas porque os erros se compensam: a v2 subestima a DRE nas linhas removidas.
- **Observação de desempenho:** a janela de 09/02/2026 (4.733 linhas) levou ~66 s nas duas vezes; as demais, 4 a 6 s. Convém identificar o motivo antes do backfill completo.
- **Estado do banco:** 09 a 15/02/2026 carregados (a partir de 2026-11-18; antes só 09 e 10/02). O histórico completo ainda não foi carregado (`--backfill`).
- **Licença:** o Docker Desktop exige assinatura paga em empresas com mais de 250 funcionários ou mais de US$ 10 milhões de receita anual. Se isso se aplicar, alternativa gratuita: Docker Engine dentro do WSL2.

## 10. Pendências e perguntas em aberto

- Usuário somente leitura para o ETL (hoje o acesso é com `dba`).
- Existe DRE de caixa de referência (planilha ou relatório) para reconciliação?
- Quais grupos da DRE devem receber as 5 contas "não classificadas" (seção 9, 2026-11-17)?
- Origem da diferença de R$ 661,10 (09 a 15/02/2026): esclarecida em 2026-11-18 (seção 9). Decidir com a contabilidade: contabilizar os recebimentos de título do PDV sem lançamento, ou aceitar a diferença como esperada e mostrá-la na conciliação.
- O que fazer com a `DRE_DETALHES` duplicada: limpar, ou aposentar em favor do Postgres?
- A `SP_PROCESSAFILADRE` roda por outro processo hoje? Se não, o ETL precisa chamá-la (`ETL_RODAR_SP_FILA=true`, que escreve no DB2).
- Como será a autenticação de usuários do web (login local, AD/LDAP, SSO ou proxy reverso)?
- Haverá visão consolidada além das empresas 1 e 2? Hoje o filtro permite escolher as empresas livremente.
- Decisão sobre `IDDRECAIXA` quando houver uma segunda versão da DRE: a analítica lê a composição de todas as DREs (seção 6.6, item 5).

## 11. Implementação (pasta do projeto)

Documentação de uso em [README.md](README.md).

| Item | Detalhe |
|---|---|
| Containers | `db` (PostgreSQL 16) e `app` (Python 3.11: FastAPI + extrator + interface web estática) |
| Banco | schema `dre`: tabelas de configuração, `fato_caixa`, `saldo_base`, `etl_execucao`, `etl_janela` e a view `vw_conciliacao` |
| Fato | `fato_caixa`: superconjunto da `DRE_DETALHES` (bloco `cont`, título/dígito, conta e descrição de origem, usuário, data de alteração, `iddrecaixa`) |
| Extração | `app/sql/analitico.sql` (consulta oficial com projeção ampliada), janelas de `ETL_CHUNK_DIAS` dias, todas as empresas por vez, substituição da janela |
| Agendamento | APScheduler dentro do container `app`, `ETL_CRON` (padrão 02:00), reprocessa `ETL_JANELA_DIAS` dias (padrão 7) |
| Cálculo da árvore | `app/dre/calc.py`: linhas T por composição (S/D), linhas A por lançamentos, subcontas pela hierarquia do código do plano de contas |
| Interface | árvore expansível, visões mensal/diária/total, AV%, KPIs, drill-down até o lançamento, exportação CSV, tema claro/escuro |
| Segurança | credenciais só por `.env` (fora do git), sem porta do Postgres publicada, endpoint de carga protegido por token; **sem login de usuários ainda** |
