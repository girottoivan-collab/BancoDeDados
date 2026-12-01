# Aplicação da solução 1 — separação do OR

Versão candidata: consulta_otimizada_union_all.sql. A consulta_original.sql foi preservada. Alteração restrita à subconsulta ESTOQUE, mantendo os demais cálculos, parâmetros e joins do relatório.

O primeiro ramo seleciona ES.IDEMPRESA IN (1). O segundo seleciona ECL.IDEMPRESAPROPRIETARIA IN (1) e exclui as empresas do primeiro ramo; inclui explicitamente ES.IDEMPRESA IS NULL para preservar a semântica do OR mesmo sem depender da nulabilidade do catálogo. UNION ALL mantém multiplicidades. As partições de ROW_NUMBER não cruzam os ramos, porque incluem IDEMPRESA. O filtro LINHA=1 e o intervalo de quantidade permanecem depois do UNION ALL.

## Validação no AGROM em 09/11/2026

| Medida | Original | Candidata UNION ALL |
|---|---:|---:|
| Custo total estimado do relatório, timerons | 618.356,56 | 693.371,19 |
| Tempo da etapa de último saldo | 18,107 s | 41,100 s |
| Linhas da etapa | 16.206 | 16.206 |

Comparação de todas as colunas da etapa alterada, como multiconjunto: zero linhas exclusivas em cada sentido. Ambas as consultas completas compilaram no EXPLAIN. Não foi executado integralmente o relatório com chamadas de custo.

**A alteração preservou os resultados observados da etapa, mas não melhorou o desempenho neste teste.** O custo estimado aumentou aproximadamente 12,1%. O primeiro ramo usa FETCH em ESTOQUE_SINTETICO (operador 30, custo acumulado 60.481,19), mas o segundo continua com TBSCAN (operador 43, custo 547.454,75). Assim, a separação acrescentou trabalho sem eliminar a varredura predominante do histórico de terceiros.

Não recomendar implantação desta candidata isoladamente. O próximo experimento deve atacar o acesso por locais de proprietário e a busca do último movimento por chave, com avaliação de índices existentes/candidatos. Não foram criados índices nem atualizadas estatísticas nesta aplicação.

Uma única execução de cada versão, em sequência, não controla aquecimento de cache, concorrência nem alterações de dados; os tempos não constituem benchmark conclusivo. A igualdade observada não substitui homologação integral em snapshot estável. A consulta original já tem ROW_NUMBER sem desempate adicional de DTMOVIMENTO; empates podem produzir escolha não determinística.

Evidências: validacao_union_all.json, plano_original_comparacao.json e plano_union_all_comparacao.json. Scripts: aplicar_union_all.py e validar_union_all.py. O nome do arquivo candidato indica a intenção de otimização, não ganho comprovado.
