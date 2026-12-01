# Consultas por fases de CST

As consultas com `Fases` no nome classificam a nota inteira antes de aplicar o
filtro. A CTE `FASES` contém o mapeamento fixo de cada combinação de CST para
as fases 1, 2 ou 3.

- `:RA_FASE = 1,2` retorna somente as combinações previstas nas fases 1 e 2.
- `:RA_FASE = 0` é o curinga e retorna todas as combinações.
- Combinações que não constam no mapeamento recebem `FASE = 0`; assim elas
  permanecem visíveis com o curinga e podem ser incluídas em uma fase futura.

O CST 60 é apresentado como `ST` para ST Normal e `SF` para ST Fronteira.
Não há filtro `:RA_CST` nas consultas de fases. O total do período é calculado
diretamente em `NOTAS_MOVIMENTO`; portanto, considera somente os filtros fixos
da base e não é afetado por filtros dinâmicos de fase, produtor ou regime.
O total de cada tipo/CST segue a mesma regra; filtros dinâmicos afetam apenas
as quantidades CAD, XML e MISTO exibidas para a seleção.

Os scripts anteriores foram preservados sem alteração na pasta `V1`.

As consultas `Sintético Individuais` possuem uma versão para CAD, XML e Misto.
Cada uma expõe a quantidade da origem escolhida, `% TIPO` (sobre o total do
CST) e `% TOTAL` (sobre o total-base do período).

`Resumo Sintético Fases` consolida a saída em quatro linhas: CAD, XML, Misto e
Total do Período. O filtro de fase é aplicado às três origens; o total do
período permanece o total-base fixo.
