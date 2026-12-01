# Plano de acesso — relatório 153 — AGROM

Captura em 09/11/2026, 10:31:00 (timestamp do servidor). EXPLAIN PLAN da consulta original, empresa 1, data-base 30/09/2026, CURRENT SCHEMA DBA. Apenas a sintaxe de data ODBC foi convertida para DATE. Não houve execução integral do relatório nem coleta de actuals. Dados completos em plano_acesso.json e árvore com predicados e argumentos em plano_acesso_formatado.txt.

## Conclusão

O maior gargalo **estimado pelo plano** é a leitura integral de ESTOQUE_SINTETICO seguida da ordenação de milhões de registros para escolher o último movimento. Isso refina o parecer anterior: a função de custo continua relevante pelas medições da amostra, mas não é o componente dominante no custo estimado desta compilação. Não confundir custo estimado com participação percentual nos 43min33s relatados.

## Pontos concretos do plano

| Operador | Evidência | Interpretação |
|---|---|---|
| 1 — RETURN | Custo total 618.356,56 timerons | Custo estimado total; não é tempo em segundos |
| 29 — TBSCAN ESTOQUE_SINTETICO | 8.628.392 linhas estimadas; custo 546.914,69; prefetch sequencial | Aproximadamente 88,45% do custo total está nessa folha. O plano escolhe ler a tabela inteira, não acesso por índice |
| 28 — HSJOIN com ESTOQUE_CADASTRO_LOCAL | Filtro `(ES.IDEMPRESA=1 OR ECL.IDEMPRESAPROPRIETARIA=1)` aplicado nesse join | A condição cruza tabelas e a restrição por empresa não foi usada para evitar a leitura integral |
| 24 — SORT | Entrada estimada de 4.621.325 linhas; largura estimada de 36 bytes; custo acumulado 590.210,81 | Ordenação para o ROW_NUMBER por empresa/subproduto/local/data descendente; cerca de 166 MB de dados lógicos antes dos custos internos da ordenação |
| 24 — argumento SPILLED | 4809 | Sinal de spill no modelo de custo desta compilação; não é evidência de overflow observado em execução. Confirmar em métricas reais |
| 22 — FILTER | Reduz estimativa de 4.621.325 para 138.268 linhas | Aplica LINHA=1 e quantidade positiva depois da ordenação; a maior parte do volume já foi lida e ordenada |
| 17 → 16 — FILTER/NLJOIN | 5.105,10 linhas estimadas externas; lado interno 34 associado à rotina SQL260908112427262 | Cálculo de custo correlacionado ao conjunto de estoque; o plano incorpora vários ramos internos da função |
| 362 — GRPBY venda futura | Subárvore com custo 9.564,24 | Cerca de 1,55% do custo total estimado; prioridade inferior neste cenário, cuja configuração coletada em 06/11 era F |

Os custos dos operadores superiores são **cumulativos**. Não somar pai e filhos. A lista de ramos da função tampouco significa que todos os caminhos condicionais sejam executados para cada produto. Cardinalidades das entradas de objetos de índice não significam que cada probe leia a tabela inteira.

O otimizador estima apenas 1 linha no agrupamento 7 e 0,1 linha na saída final. Essa forte redução, comparada com as 15.323 chaves de subproduto medidas na seleção intermediária em 06/11, é um alerta para validar as cardinalidades intermediárias e finais. Ainda não há contagem real do resultado final para quantificar o erro de estimativa.

## Soluções, em ordem de abordagem

### 1. Reduzir o histórico processado para obter o último saldo

Testar a separação do OR em conjuntos disjuntos: empresa física 1; e outras empresas cujo local tenha proprietário 1. Usar UNION ALL sem repetir a interseção. A empresa da tabela é chave não nula, mas validar isso no catálogo antes de fixar a condição complementar. Aplicar os mesmos joins e filtros em ambos os ramos e preservar as partições originais.

Comparar duas estratégias: ROW_NUMBER com entrada seletiva e ordenada por índice; ou conjunto de chaves de produto/local seguido de busca do último movimento com ORDER BY DTMOVIMENTO DESC FETCH FIRST 1 ROW ONLY por chave. A segunda pode trocar um scan/sort grande por muitas buscas; o ganho depende de quantas chaves e páginas são acessadas. Avaliar também MAX(data)+join, garantindo unicidade de movimento e sem multiplicar empates.

O filtro de saldo positivo deve continuar **depois** da escolha do último movimento. Antecipá-lo muda o inventário.

### 2. Testar índice alinhado ao acesso escolhido

A PK atual começa por produto/subproduto/local/empresa/data. Há também ESTSIT_EDPS com empresa/data/produto/subproduto. Nenhum desses começa exatamente por empresa/produto/subproduto/local/data para a seleção física da empresa. Um candidato a avaliar é:

```sql
-- Proposta para avaliação; não executada.
CREATE INDEX DBA.IX_ES_INVENTARIO_CAND
ON DBA.ESTOQUE_SINTETICO
  (IDEMPRESA, IDPRODUTO, IDSUBPRODUTO, IDLOCALESTOQUE, DTMOVIMENTO DESC);
```

Para o ramo de proprietário, pode ser mais útil começar pelo local, obtido em ESTOQUE_CADASTRO_LOCAL, seguido de empresa/produto/subproduto/data. Não criar ambos de saída. Medir cada candidato, considerar sobreposição com os índices atuais, espaço e impacto de manutenção. Mesmo um índice alinhado pode não eliminar a ordenação após hash joins; confirmar no novo plano.

### 3. Tratar a função de custo como segunda frente

Os testes anteriores mediram 7,289 s e 6,890 s para 30 chaves isoladas; não extrapolar linearmente. Materializar chaves distintas de proprietário/produto/subproduto/data/local e calcular uma vez por chave, ou reescrever o cálculo em conjunto. Uma CTE sozinha não garante materialização nem uma única chamada.

Preservar as regras da função: no tipo 1, os componentes positivos são filtrados antes da seleção do último movimento elegível, diferentemente da quantidade do relatório. Preservar também propriedade, local, saldo inicial negativo, DECIMAL e fallback para tinta. O estoque usado para quantidade não substitui automaticamente o estoque usado para custo.

### 4. Atualizar estatísticas de forma dirigida e validar sort

As estatísticas coletadas em 06/11 eram de 17/06/2026. Conferir novamente e testar RUNSTATS com distribuição nas colunas de filtro e estatísticas de grupos de colunas correlacionadas. Recapturar o plano antes/depois. Isso pode alterar as estimativas e os métodos de join, mas não garante a eliminação do scan.

Verificar sort overflows, memória de sort e contenção de temporary tablespace em execução. Ajustar SORTHEAP/SHEAPTHRES_SHR apenas com métricas de concorrência e consumo; aumentar memória isoladamente não resolve as leituras de milhões de registros.

### 5. Melhorias secundárias

Evitar expandir a venda futura quando a opção estiver desativada, com geração de SQL por opção no relatório. Avaliar a remoção do segundo acesso a PRODUTOS_VIEW após validar sua multiplicidade. São frentes secundárias ao scan/sort e ao custo histórico.

## O que ainda é necessário para atribuir os 43min33s

Este é um plano estimado da compilação de 09/11, não a seção comprovadamente usada na execução lenta original. Capturar uma execução representativa com deltas por executable_id no cache ou activity event monitor/section actuals, separando CPU, leitura física, lock wait, tempo de sort, linhas reais e chamadas de rotina. A mesma consulta pode ter outro plano com ambiente de compilação, estatísticas ou parâmetros diferentes. Comparar original e candidata sobre o mesmo estado dos dados, com EXCEPT ALL nos dois sentidos, e ler integralmente o resultado.

## Captura e efeitos no banco

O coletor não encontrou tabelas EXPLAIN sob DBA/SYSTOOLS e criou a infraestrutura técnica EXPLAIN sob DBA com SYSINSTALLOBJECTS. Exportou as evidências e executou rollback ao final. A verificação posterior confirmou que EXPLAIN_INSTANCE permanece no catálogo: o rollback não removeu a infraestrutura criada pela rotina administrativa. As tabelas técnicas foram mantidas para diagnósticos posteriores. Não foram criados índices de negócio, executado RUNSTATS nem alterados dados do inventário.

Referências: [IBM — Explain tables](https://www.ibm.com/docs/en/db2/11.1.0?topic=sql-explain-tables), [IBM — ferramentas de análise de Explain](https://www.ibm.com/docs/en/db2/12.1.x?topic=facility-tools-collecting-analyzing-explain-information).
