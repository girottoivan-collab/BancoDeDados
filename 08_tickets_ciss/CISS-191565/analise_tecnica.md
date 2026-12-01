# CISS-191565 — Relatório 153: Inventário de Estoques

Análise em 06/11/2026, com acesso ao AGROM, Db2 11.5.9.0. Cenário do SQL: empresa 1, data-base 30/09/2026, todos os locais e produtos ativos/inativos, saldos positivos. Os 43min33s foram informados no chamado; não foram reproduzidos por uma execução integral nesta análise.

## Parecer

O principal candidato é o cálculo escalar de custo por produto, executado por `DBA.UF_BUSCACUSTOMEDIO`, com novas leituras históricas de estoque para cada chave. Há evidência de custo relevante nessa função, mas a causa dos 43min33s ainda não está comprovada por plano e métricas da execução integral. Não é tecnicamente seguro atribuir o problema apenas à ausência de índices ou prometer um tempo após a otimização.

## Evidências coletadas

| Item | Resultado |
|---|---|
| Configuração fiscal, empresa 1 | IDTIPOCUSTO = 1 |
| UF_GET_CUSTO_REPLICADO(1, 30/09/2026) | F |
| Desconto de venda futura, SPE/6/1 | F |
| Seleção de último saldo, com os joins e filtros internos originais | 30,848 s; 16.206 registros de locais e 15.323 subprodutos distintos |
| Seleção de 30 chaves com chamada de custo | 25,568 s, incluindo seleção de estoque |
| Função isolada | Duas execuções das mesmas 30 chaves; tempos em custos_isolados.json |
| Duplicidades de configuração de atributos 91 e 134 | Nenhuma, considerando empresa/atributo |
| Cache de SQL compatível com o texto pesquisado | Nenhuma entrada encontrada |
| Tabelas EXPLAIN pesquisadas no catálogo | Nenhuma encontrada |

As medições incluem execução e leitura completa do resultado pelo cliente Python. A amostra de 30 chaves não é aleatória nem representativa de todo o inventário; não extrapolar seu tempo linearmente para 15 mil produtos. A contagem de locais não é a quantidade de linhas final do relatório.

As estatísticas de ESTOQUE_SINTETICO são de 17/06/2026, com CARD=8.628.392 e NPAGES=616.771. CARD é estimativa do catálogo, não contagem atual. As demais tabelas pesquisadas também têm estatísticas dessa data. A idade exige verificar crescimento e distribuição, mas não prova estatísticas inadequadas.

## Onde concentrar a otimização

1. **Função de custo.** No caminho confirmado para a empresa 1 (replicado F, local 0, tipo 1), a rotina busca o histórico de ESTOQUE_SINTETICO por produto, aplica filtros de componentes positivos antes do ROW_NUMBER e obtém o último registro elegível por proprietário/produto/subproduto/local. Depois calcula a razão de somas, preservando ajustes de saldo inicial e conversões decimais. Existe ainda fallback para produtos de tinta em PRODUTO_CUSTO. O relatório já leu o histórico para o saldo, e a função volta a acessá-lo para cada chave. A declaração DETERMINISTIC não comprova uma única avaliação nem cache dos resultados.
2. **Materialização dos custos por chave distinta.** Separar as chaves `(empresa proprietária, produto, subproduto, local de filtro, data)` e calcular o custo uma única vez por chave. Uma CTE isoladamente não garante materialização nem número de chamadas; verificar o plano ou usar etapa temporária explicitamente materializada. A solução mais abrangente é calcular o custo em conjunto, preservando todos os caminhos da rotina.
3. **Histórico para saldo.** O ROW_NUMBER percorre os movimentos anteriores à data-base. A seleção custou cerca de 31 s nesta execução; ainda merece plano, mas não explica isoladamente os 43 minutos informados. O OR entre empresa e proprietário pode dificultar acesso seletivo. Uma alternativa é separar ES.IDEMPRESA=1 e proprietário=1/empresa<>1 com UNION ALL, cuidando de NULL e evitando duplicar a interseção.
4. **Venda futura.** No AGROM atual, SPE/6/1=F faz os dois ramos desse cálculo não produzirem linhas. Logo não é o primeiro alvo neste cenário. O SQL ainda contém subconsultas correlacionadas e um NOT IN que merecem revisão quando a opção estiver ativa. Não remover esse bloco de uma consulta genérica que permita habilitar a opção.
5. **PRODUTOS_VIEW duas vezes.** Avaliar um único acesso, transportando os atributos necessários. Antes de remover um join, validar unicidade e multiplicidade da view; apenas observar os nomes das chaves não garante equivalência.

## Índices e estatísticas

ESTOQUE_SINTETICO já possui PK `(IDPRODUTO, IDSUBPRODUTO, IDLOCALESTOQUE, IDEMPRESA, DTMOVIMENTO)` e índices ESTSIT_EDPS, EST_SIN_GIRO, EST_SIN_LDPS e EST_SIN_DSPLE. Portanto, não se trata de uma tabela sem índices. Para o acesso repetido da função, avaliar no plano a utilidade de `(IDPRODUTO, IDSUBPRODUTO, IDEMPRESA, IDLOCALESTOQUE, DTMOVIMENTO DESC)`; não criar sem medir ganho versus sobreposição, espaço e custo de escrita. Um índice não elimina necessariamente a ordenação causada pela partição com COALESCE(proprietário, empresa).

PRODUTO_CUSTO já possui PROCUS_EPSD em `(IDEMPRESA, IDPRODUTO, IDSUBPRODUTO, DTMOVIMENTO DESC)`. NOTAS_DEVOLUCAO já tem NOT_DEV_PLAPROSUB por planilha de devolução/produto/subproduto. Evitar recomendações genéricas de índices que já existem. Avaliar RUNSTATS dirigido às tabelas e colunas do plano, com comparação antes/depois; não houve RUNSTATS, criação de índices ou alteração de objetos nesta análise.

## Regras que uma reescrita deve preservar

- Para a quantidade do inventário, primeiro escolher o último movimento até a data, depois filtrar a quantidade positiva. Antecipar o filtro recuperaria saldo antigo de produto cujo último saldo é zero ou negativo.
- Para o custo tipo 1, a função aplica os filtros de componentes positivos antes de escolher o último movimento elegível. Reutilizar diretamente o último saldo do inventário pode mudar o custo.
- Manter propriedade, empresa física, participação de terceiros e seus respectivos agrupamentos.
- Preservar escala DECIMAL(15,6), regra de custo mínimo 0,000001, cálculos intermediários e arredondamento final.
- Não substituir custo por VALATUALESTOQUE/QTDATUALESTOQUE sem demonstrar equivalência fiscal.
- A venda futura é atualmente descontada por empresa/produto/subproduto e pode ser repetida para grupos de proprietários diferentes. Confirmar regra de negócio antes de modificar.
- NOT IN e NOT EXISTS não são equivalentes na presença de NULL. Validar nulabilidade antes da troca.
- Confirmar tipo de DTMOVIMENTO: se TIMESTAMP, o corte por DATE pode excluir movimentos após meia-noite; qualquer correção funcional deve ser tratada separadamente da comparação de desempenho.

## Critério de conclusão da validação

Capturar o plano da consulta e das instruções relevantes da função; coletar métricas da execução representativa, incluindo tempo, CPU, linhas lidas/retornadas, esperas de lock, leitura física e sort overflows. O MON_GET_PKG_CACHE_STMT fornece métricas acumuladas por seção; usar deltas e quantidade de execuções, sem confundir acumulados com uma única execução. Referência: [IBM — MON_GET_PKG_CACHE_STMT](https://www.ibm.com/docs/en/db2/11.5.x?topic=mmr-mon-get-pkg-cache-stmt-table-function-get-package-cache-statement-metrics).

Comparar original e candidata sobre o mesmo estado dos dados, lendo todas as linhas, alternando a ordem e repetindo sob condições comparáveis. Confrontar os resultados como multiconjuntos (EXCEPT ALL nos dois sentidos), além de quantidade e total por empresa/propriedade/produto. Conferir custo e arredondamento por linha: totais iguais podem esconder compensações. Cobrir saldo zero/negativo, terceiros, tinta, custos ausentes e venda futura ligada/desligada. Medir também o tempo do relatório para separar processamento SQL, transferência e renderização.

## Arquivos

- evidencias.json: catálogo, índices, configurações, definição da função e da view.
- etapas.json: configuração efetiva e medições da seleção de estoque.
- custos_isolados.json: duas medições da função sobre as mesmas 30 chaves.
- diagnostico.py, medir_etapas.py, medir_custos.py: scripts de reprodução; senha somente via AGROM_PASSWORD.
- UF_BUSCACUSTOMEDIO_AGROM.sql e PRODUTOS_VIEW_AGROM.sql: cópias das definições consultadas; não são propostas de implantação.

Não houve execução integral do relatório, plano de acesso, reescrita homologada ou melhoria de tempo comprovada. A recomendação prioritária é reduzir o trabalho repetido de custo, preservando sua semântica fiscal, e validar com plano e equivalência de resultados.
