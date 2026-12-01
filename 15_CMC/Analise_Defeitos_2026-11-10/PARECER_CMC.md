# Validação do CMC - três defeitos Jira

Data: 10/11/2026. Escopo: análise dos objetos fornecidos e confirmação por consultas no FERRARI, sem alteração de objetos, parâmetros ou dados do banco.

## Resultado

Os três relatos têm explicação técnica no cálculo. Os arquivos locais não representam integralmente a versão instalada no FERRARI. A bonificação já recebeu tratamento parcial no banco; o balanço permanece omitido. A divergência com saldo negativo exige distinguir quantidade física de base de ponderação do custo.

| História | Evidência do relato | Situação conferida no FERRARI | Solução recomendada |
| --- | --- | --- | --- |
| CISS-183168 | Balanço anterior à compra não entra no CMC; resultado 22,00 | Função e valor gravado continuam em 22,00 | Incorporar quantidade **e valor** do ajuste de balanço, com regra de posicionamento temporal e fila própria |
| CISS-183922 | Bonificação sem atualização de custo é omitida da quantidade; CMC 16,666667 contra médio 17,50 | Função e valor gravado hoje são 17,50; banco contém tratamento ausente dos arquivos locais | Consolidar o ajuste existente, corrigir escopo do parâmetro 751 e garantir reprocessamento de alteração/exclusão da bonificação |
| CISS-186827 | Duas compras com início -5: CMC 17,00 contra médio 16,50 | Gravado 17,00; chamada atual retorna 16,50, mas lê saldo anterior 0 e não -5 | Normalizar o saldo inicial para a base de custo antes de acumular compras; manter saldo físico separado e investigar a inconsistência dos saldos sintéticos |

O parecer adota como alvo de compatibilidade os cálculos de custo médio demonstrados nos chamados. Isso não significa que CMC e custo médio devam ser iguais em qualquer cenário, especialmente com agrupamentos de empresas ou bases históricas diferentes.

## Fontes e limites da validação

- PDFs em `../Análise Defeitos`: CISS-183168 (6 páginas), CISS-183922 (8 páginas) e CISS-186827 (9 páginas). Texto extraído das 23 páginas e inspeção visual das telas e planilhas relevantes.
- Objetos locais: `../ObjetosCMC.sql`, `../ObjetosCMC_v2.sql`, `../ObjetosCMC_V3.sql` e `../SP_FUNCTION_Origem AJF.sql`.
- `evidencias_banco.json`: SQLs e resultados da coleta iniciada em 10/11/2026 às 14:44:29, horário retornado pelo servidor. Contém definições de rotinas/triggers, colunas e registros dos produtos.
- `evidencias_detalhes.json`: chamadas efetivas da calculadora, COIs, configuração 751, saldos e componentes de custo.
- `fontes_banco/`: definições extraídas do catálogo. A assinatura instalada da calculadora retorna também `CMCANTERIOR`; os arquivos principal, v2 e AJF retornam três colunas, enquanto V3 já retorna quatro. Preservar essa diferença em qualquer futura implantação.
- `CONSULTAS_VALIDACAO.sql`: consultas de reprodução, somente leitura, sem credenciais.
- `validar_memorias.py` e `resultado_memorias.json`: validação aritmética local com Decimal. Não representam implantação nem homologação de uma rotina SQL corrigida.

Foram executados SELECTs e a função `UF_CALCULADORA_CMC`, declarada `READS SQL DATA`; a procedure de processamento não foi chamada. As consultas de dados usam `WITH UR`: são uma fotografia de diagnóstico, não uma captura transacional consistente. Não foi reconstruído o histórico completo nem executada a aplicação CISSPoder. Valores atuais podem diferir do momento da exportação dos chamados.

## Como o cálculo atual funciona

Em `ObjetosCMC.sql`, a `UF_CALCULADORA_CMC` monta três componentes:

1. `ANTERIOR`: último CMC de um movimento que alterou custo, com timestamp estritamente menor que o atual.
2. `ANTERIORDIA`: soma das quantidades de movimentos anteriores do mesmo dia, com filtro de origens e, no arquivo local, `FLAGALTEROUCUSTO='T'`.
3. `CUSTOESTATUAL`: custo da compra atual e saldo fechado até o dia anterior, via `UF_SALDOEST_DTPOSICAO_CMC`.

Para custo anterior positivo e base positiva, a fórmula é:

```text
Qbase = saldo do dia anterior + quantidades elegíveis anteriores do dia
CMCnovo = (CMCanterior × Qbase + custoCompraAtual × quantidadeAtual)
          / (Qbase + quantidadeAtual)
```

Se a base não é positiva, usa o custo da compra atual. O código copia o saldo para `ATU_SALDOINIATUAL_HIST` e depois zera a variável original quando negativa. Entretanto, usa a cópia HIST na fórmula e no retorno de quantidade. Portanto, esse `IF` de normalização não produz o efeito pretendido na ponderação.

A procedure percorre movimentos posteriores da fila e atualiza `MOVIMENTO_CUSTO` e o histórico. Isso não resolve eventos sem representação elegível no cursor. Um balanço presente apenas no analítico não passa a integrar o cálculo por simplesmente incluir uma nova origem no `IN` do cursor.

## CISS-183168 - balanço antes da compra

### Evidência e causa

PDF, páginas 2 a 5: empresa 1, produto/subproduto 551, dia 28/08/2026. O saldo inicial era -1; a contagem de 16 unidades gerou um **ajuste de +17**, seguido de compra de 4 unidades a 22,00, planilha 7399222. O ajuste efetivo está em `ESTOQUE_ANALITICO`, planilha 7399218, COI 2000; a tela de lançamento mostra também a planilha 7399217.

No banco:

| Componente sintético do dia | Valor |
| --- | ---: |
| QTDSALDOINICIAL | -1 |
| QTDENTRAESTOQUE | 4 |
| QTDAJUSTEBALANCO | 17 |
| VALSALDOINICIAL | 0 |
| VALENTRAESTOQUE | 88 |
| VALAJUSTEBALANCO | 566,335977 |
| VALCUSTOMEDIO | 31,158856 |

A calculadora retorna `ANTCMC=28,864947; SLDINI=-1; QTDDIA=0; CUSCOM=22; QTDREG=4`, resultando em **22,00**. Não existe movimento do balanço em `MOVIMENTO_CUSTO` no recorte consultado. COI 2000: `FLAGATUALIZACUSTO=F`, `FLAGMOVCUSMEDIO=T`, `FLAGMOVSALDOPRO=T`.

O defeito tem duas dimensões: a quantidade do balanço está ausente e sua valorização também. Somar 17 unidades ao custo CMC histórico não reproduz o custo médio do exemplo, pois o CMC histórico era 28,864947, enquanto o balanço foi valorizado pelo custo médio de aproximadamente 33,313881. Essa diferença já existia antes da compra.

### Correção proposta

Na `UF_CALCULADORA_CMC`, separar acumuladores de quantidade e valor para custo. Para compatibilidade com o custo médio do chamado, o balanço deve contribuir com o delta assinado de estoque e com o **valor de ajuste efetivamente calculado**, sem ser tratado como compra a custo zero ou como a quantidade contada de 16 unidades.

Memória de aceitação, usando os valores reais do banco:

```text
QinicialCusto = 0, porque saldo inicial é negativo e seu valor é zero
Qbase antes da compra = 0 + 17 = 17
Vbase antes da compra = 0 + 566,335977
CMC após compra = (566,335977 + 4 × 22) / (17 + 4)
                = 31,158856 na escala de 6 casas
Saldo físico após compra = -1 + 17 + 4 = 20
```

Não confundir a base de custo de 21 unidades com o saldo físico de 20. Usar simplesmente as 16 unidades físicas anteriores à compra produziria outra média. Tampouco basta `Qbase=-1+17=16` e multiplicação pelo CMC antigo.

A implementação deve obter o balanço de uma fonte com quantidade, valor e posicionamento temporal confiáveis. `ESTOQUE_ANALITICO.DTMOVIMENTO` é **DATE**, ao passo que o movimento de custo tem TIMESTAMP. Não foi localizada a ligação desses eventos em `PLANILHAS_LANCAMENTO` para as planilhas pesquisadas. Logo, apenas filtrar o analítico por data não prova que o balanço precedeu uma compra intradiária.

Para preservar o processamento por movimento, registrar o evento de balanço com timestamp e chave de ordenação no momento de sua efetivação, ou integrar uma fonte já existente que ofereça essa ordenação depois de validá-la. A segunda alternativa é adotar explicitamente fechamento diário; nesse caso, todos os movimentos do dia seriam reavaliados pela regra diária e a memória deve deixar claro que não representa posição intradiária. Não usar o total final de `QTDAJUSTEBALANCO` do dia indistintamente em todas as compras do dia.

Adicionar enfileiramento de inclusão, alteração, estorno e exclusão do balanço para o produto e todas as empresas do grupo afetado. A fila deve começar no primeiro evento afetado. O tratamento de balanço negativo precisa usar delta/valor assinados e validar denominador; não reutilizar a fórmula de entrada positiva sem essa proteção.

Aceitação: reprodução do exemplo em 31,158856 pela política de compatibilidade, preservação do saldo físico 20, e cenário inverso (compra antes do balanço) sem antecipar efeito de evento futuro. Se a política do produto for preservar o custo gerencial anterior no balanço, documentar essa opção: ela corrige a omissão do balanço, mas **não garante igualdade** com 31,158856 neste caso.

## CISS-183922 - bonificação sem atualização de custo

### Evidência e causa

PDF, páginas 3 a 8: empresa 1, produto 31089. Compra inicial em 03/09, planilha 7399414, 5 unidades a 20. Em 04/09: bonificação de 3 unidades, planilha 7399416, seguida de compra de 4 unidades a 12,50, planilha 7399418.

COI 40 no banco: `FLAGATUALIZACUSTO=F`, `FLAGMOVCUSMEDIO=F`, `FLAGMOVSALDOPRO=T`, `FLAGNAOGERARCUSTOMEDIOBONIF=T`. O movimento bonificado tem `FLAGALTEROUCUSTO=F`, CMC zero, e não tem correspondente no conjunto de `PRODUTO_CUSTO` consultado. Seu CFOP é 1910 e o cenário fiscal é nulo.

No código local, `ANTERIORDIA` filtra `FLAGALTEROUCUSTO='T'`, perdendo as 3 unidades. Isso reproduz:

```text
Local/relato: (5 × 20 + 4 × 12,50) / (5 + 4) = 16,666667
Compatível:  (8 × 20 + 4 × 12,50) / (8 + 4) = 17,50
```

Não é o caso de uma bonificação que deva reduzir imediatamente o custo com entrada a valor zero. Nesse COI, o lançamento mantém o custo e aumenta a quantidade que pondera a próxima compra.

### Ajuste já existente e pendências

A calculadora instalada já inclui em `ANTERIORDIA`:

```sql
(MC2.FLAGALTEROUCUSTO = 'T') OR
(TPOPER.BONIFICA = 'T' AND
 COALESCE((SELECT V_VARCHAR
           FROM DBA.CONFIG_ATRIBUTO_VALORES
           WHERE IDATRIBUTO = 751 FETCH FIRST 1 ROWS ONLY), 'F') = 'T')
```

A `UF_TPOPERACAO_CMC` instalada usa LEFT JOIN no cenário e reconhece CFOP 1910/2910 quando não há cenário. Isso permite identificar a bonificação deste exemplo. O código local usa INNER JOIN no cenário e não possui o fallback, logo pode não retornar linha para esse documento.

Consulta efetiva: `ANTCMC=20; SLDINI=5; QTDDIA=3; CUSCOM=12,50; QTDREG=4`; retorna **17,50**, também gravado em `MOVIMENTO_CUSTO`. O defeito relatado não se reproduz hoje para essa compra com os dados atuais.

### Correção proposta

1. Consolidar a identificação de bonificação e a participação de quantidade nos arquivos de entrega, tomando o banco como evidência do ajuste parcial. Preservar a distinção entre bonificação que dilui custo e bonificação que apenas aumenta quantidade mantendo custo.
2. Correlacionar a configuração 751 à empresa e à chave funcional correta; respeitar atividade e precedência de configuração. Hoje há cinco registros, todos `T`, para empresas diferentes. `FETCH FIRST 1` sem empresa e sem regra de seleção pode aplicar a configuração de outra empresa. O significado funcional completo do atributo deve ser confirmado no cadastro de atributos antes de expandir seu uso para outros COIs.
3. A regra deve considerar as flags efetivas do COI e a configuração. O predicado atual inclui qualquer movimento bonificado reconhecido quando 751 é T; sua cobertura é maior que a combinação específica de flags descrita no chamado.
4. Rever a trigger `TR_ATCMC_FILA_AU`: ela exige `O.VALCUSTOMEDIOCOMPRA > 0`. Alterar a quantidade de uma bonificação cujo CMC é zero pode não gerar fila para a compra posterior. A condição deve reconhecer alteração de campos que afetam a base (quantidade, data, chave, flags/origem), independentemente de o CMC antigo ser positivo. Mudança de chave deve invalidar a série antiga e a nova.
5. Validar exclusão/estorno e documento retroativo para todas as empresas do grupo. Não transformar `FLAGALTEROUCUSTO` da bonificação em T apenas para contornar o filtro; isso muda o significado do lançamento.

Aceitação: custo permanece 20 imediatamente após a bonificação; a compra posterior resulta 17,50. Alterar, excluir e reinserir a bonificação deve recalcular a compra. Repetir com configuração 751 diferente entre empresas, com e sem cenário fiscal e com bonificação que efetivamente dilui custo. Não publicar novamente os objetos locais antigos sobre o banco, pois isso removeria o tratamento existente.

## CISS-186827 - início negativo e duas compras

### Evidência e causa

PDF, páginas 3 a 8: produto 31104, empresa 1, dia 24/09. Início -5; primeira compra de 10 a 15, planilha 7399729; segunda de 10 a 18, planilha 7399732. O custo médio demonstrado exclui o negativo inicial da ponderação:

```text
(10 × 15 + 10 × 18) / 20 = 16,50
```

O CMC do relato utiliza saldo físico remanescente da primeira entrada:

```text
(-5 + 10) = 5
(5 × 15 + 10 × 18) / 15 = 17,00
```

Esse 17,00 é coerente com média móvel ponderada pelo saldo remanescente. O defeito, segundo o objetivo de compatibilidade do chamado, é a divergência da política utilizada pelo custo médio diário. O comentário de 01/10 no PDF também explicita que o custo médio trata o negativo como zero. Não se resolve essa divergência alterando somente a ordem do cursor.

### Resultado atual não comprova correção

O banco mantém gravados os CMCs 15 e 17, e quantidades de base -5 e 5. Entretanto, as chamadas atuais retornaram 15 e 16,50, com `SLDINI=0`, e a segunda com `QTDDIA=10`.

Há uma inconsistência relevante na posição usada como origem: em 21/09 o sintético contém saldo inicial 10, saída 15 e saldo atual **0**. Em 24/09 o saldo inicial é **-5**. A função de saldo até 23/09 devolve **0**. A causa dessa divergência no sintético não foi determinada; pode envolver regra de manutenção ou reprocessamento. Assim, a função hoje chegar a 16,50 não prova que trate corretamente um saldo anterior negativo: seu código continua calculando com HIST sem normalização.

### Correção proposta

Separar `QINICIAL_FISICO` de `QINICIAL_CUSTO`. Na política diária demonstrada, quando o saldo é negativo e a valorização inicial é zero, normalizar a base **antes** de somar as compras do dia:

```text
QINICIAL_CUSTO = 0 para inicial negativo sem valor; senão a base inicial aplicável
QBASE_CUSTO = QINICIAL_CUSTO + quantidades elegíveis anteriores do dia
VBASE_CUSTO = valor inicial aplicável + valores elegíveis anteriores do dia
CMCnovo = (VBASE_CUSTO + custoCompraAtual × quantidadeAtual)
          / (QBASE_CUSTO + quantidadeAtual)
```

Para o exemplo: antes da segunda compra, QBASE=10 e VBASE=150, mesmo que o saldo físico seja 5. O saldo final físico continua 15. Não alterar estoque para 20 para forçar igualdade da média.

No trecho atual, substituir o uso indiscriminado de `ATU_SALDOINIATUAL_HIST` por uma variável própria da base de custo, consistentemente no numerador, denominador e teste de ramo. Não basta `MAX(0, saldoInicial + comprasAnteriores)`: isso ainda produz 5 antes da segunda compra. O necessário é `MAX(0, saldoInicial) + comprasAnteriores` para o cenário negativo sem valor inicial. A condição de valor inicial zero deve ser preservada para aderir à regra observada no custo médio; situações de saldo negativo com valor diferente de zero precisam de tratamento explícito, não de normalização automática.

`QTDESTOQUECOMPRA` deve ter contrato documentado: se representar base de ponderação, os valores esperados seriam 0 e 10; se representar posição física, seriam -5 e 5. Não usar um único campo para as duas interpretações. A memória deve expor ambos.

Investigar separadamente a propagação do saldo de 21/09 para 24/09. Quando existir linha do próprio dia, conferir sua quantidade inicial contra a posição anterior por empresa/local, em vez de supor que ambas coincidem. Não substituir a leitura pelo saldo final do próprio dia: isso anteciparia as duas compras e contaria entradas duas vezes.

Aceitação: em base coerente com posição anterior realmente -5 e valor inicial zero, obter 15 após a primeira compra e 16,50 após a segunda; validar também cenário em que a primeira compra ainda não torna o saldo físico positivo. Esse segundo teste distingue normalização inicial de normalização do saldo acumulado.

## Ajustes comuns necessários para entregar as correções

| Objeto/fluxo | Alteração e motivo |
| --- | --- |
| UF_CALCULADORA_CMC | Separar quantidade/valor físico e de custo; incluir balanço valorizado; bonificação conforme política; normalização inicial; memória com origem e componentes |
| UF_TPOPERACAO_CMC | Preservar fallback sem cenário já existente; garantir cardinalidade de uma linha por movimento; aplicar regra funcional de bonificação |
| UF_SALDOEST_DTPOSICAO_CMC | Validar consistência da posição inicial e usar o mesmo conjunto de empresas/locais do restante do cálculo; saldo físico não substitui base de custo |
| TR_ATCMC_FILA_AI/AU/AD | Invalidar a partir de eventos que alteram base, inclusive custo zero, retroatividade e mudanças de chave; contemplar grupo |
| Origem do balanço | Produzir evento quantitativo e financeiro com ordem temporal e alimentar fila; a existência apenas no analítico não basta |
| SP_PROCESSA_CUSTO_MEDIO_COMPRA_CMC | Ordenação total compatível com a calculadora, recálculo dos sucessores e preservação da assinatura instalada |

O FERRARI possui empresas 1 e 2 vinculadas ao agrupamento 61. A procedure percorre o grupo e a função de saldo soma o grupo, mas `ANTERIOR` e `ANTERIORDIA` filtram apenas `IN_IDEMPRESA`. Isso mistura custo/quantidade de uma empresa com saldo de várias. Antes de liberar os ajustes, unificar o escopo de saldo, custo e quantidades. Definir também se a normalização negativa ocorre por empresa/local antes da soma ou no saldo consolidado; os dois resultados podem diferir. Os três exemplos isolados não homologam a regra de agrupamento.

O cursor ordena por timestamp e sequência, enquanto a busca do anterior usa somente `< timestamp`. Movimentos simultâneos podem ser ignorados como antecessores, e há empates entre empresas/planilhas. Usar a mesma ordem total nos dois pontos, com chave que identifique o evento (timestamp, empresa, planilha, sequência e identificador adicional se necessário). Evitar tratar uma cópia TRC de custo como nova entrada duplicada de quantidade.

A variante local `SP_FUNCTION_Origem AJF.sql` inclui AJF no cursor e exclui a origem vinculada em alguns cálculos. A procedure principal instalada não inclui AJF no cursor consultado, embora a calculadora instalada tenha exclusões AJF. Essa divergência deve ser reconciliada sem remover os tratamentos de frete. Não é causa demonstrada dos três exemplos.

### Avaliação específica de ObjetosCMC_V3.sql

V3 contém a calculadora com quatro colunas e uma procedure que inclui `AJF` e `VBL` no cursor. Para `VBL`, a procedure força o resultado para `CMCANTERIOR` (linhas 330-332). Isso indica uma tentativa de manter o custo no evento de balanço, porém não resolve a compra subsequente: as consultas `ANTERIOR` e `ANTERIORDIA` continuam sem `VBL` no conjunto elegível, e o balanço efetivo do exemplo não aparece em `MOVIMENTO_CUSTO` no recorte consultado. A inclusão da origem no cursor, isoladamente, não cria esse evento nem sua valorização.

V3 também mantém `MC2.FLAGALTEROUCUSTO='T'` na soma diária (linha 106), sem o tratamento de bonificação que está no banco, e continua usando HIST depois de normalizar outra variável (linhas 169-204). Portanto, não deve ser considerado uma correção dos três relatos. Preservar CMC no balanço pode ser uma política gerencial válida, mas não reproduz automaticamente a valorização do custo médio deste exemplo, que já tinha custo inicial diferente.

Referências principais no arquivo `ObjetosCMC.sql`: identificação de bonificação na linha 324; início da calculadora na 356; filtros de anterior e quantidade nas 416-449; cópia do saldo antes da normalização na 503; filtro e ordenação do processamento nas 644-659. Para o estado real instalado, usar as fontes extraídas e as memórias retornadas nas evidências.

## Plano de aplicação e validação

1. Versionar o estado real do banco e reconciliar arquivos locais, preservando assinatura de quatro colunas e tratamento de bonificação. As fontes exportadas acompanham este parecer.
2. Entregar separadamente a consolidação da bonificação e a normalização inicial, com testes de configuração e quantidade negativa. Para balanço, implementar a contribuição de valor e a definição temporal descritas acima.
3. Homologar os três exemplos em cópia isolada com saldo anterior coerente. Incluir balanço antes/depois de compra, balanço negativo, bonificação com e sem diluição, múltiplas compras, timestamps iguais, empresas agrupadas, transferência, desagregação e AJF.
4. Confirmar idempotência: duas execuções devem produzir os mesmos custos e bases. Alterações/exclusões retroativas devem alcançar todos os sucessores, sem duplicar quantidade ou reintroduzir eventos estornados.
5. Depois da implantação homologada, reprocessar o produto/grupo desde o primeiro evento afetado, em ordem. Para 551, incluir o balanço de 28/08 e movimentos posteriores; para 31089, desde a bonificação de 04/09 se houver necessidade; para 31104, desde a posição inicial de 24/09 após esclarecer a inconsistência do sintético.
6. Comparar valores persistidos com as chamadas da função e com a evolução de estoque. A função ler CMCs anteriores já gravados significa que SELECT isolado não simula toda uma cadeia corrigida: a homologação deve recalcular a sequência completa.

Não foram gerados DDLs de implantação automática: o pedido é de avaliação e solução, e os dados revelaram diferenças de versão e de posicionamento que impedem considerar uma substituição de função como correção pronta. As propostas acima especificam os pontos de alteração e os resultados verificáveis; nenhuma correção foi aplicada no FERRARI.
