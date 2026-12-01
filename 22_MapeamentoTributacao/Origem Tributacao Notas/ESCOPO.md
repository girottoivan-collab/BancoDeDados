# Origem da tributação das notas

As consultas desta pasta usam o mesmo universo de notas: compras fiscais não
canceladas, operação de saldo de produto e período informado.

## Fonte da tributação

Cada nota é classificada de forma exclusiva:

- `NOTAS_XML`: todos os itens possuem `FLAGTRIBUTACAOXML = 'T'`.
- `NOTAS_CAD`: nenhum item possui `FLAGTRIBUTACAOXML = 'T'`; EAF ausente é
  tratado como Cadastro.
- `NOTAS_MISTO`: há itens XML e Cadastro na mesma nota.

Logo, `NOTAS_CAD + NOTAS_XML + NOTAS_MISTO = TOTAL_NOTAS`.

## Tributação/CST

Notas com um único tipo apresentam a descrição do tipo, como `ISENTO-40` ou
`STNORMAL-60`. Notas com mais de um CST apresentam a combinação ordenada dos
CSTs, como `40-41`, `40-50` ou `40-41-50-90`.

## Consultas disponíveis

- `Origem Tributacao Notas - Analítico (filtros).sql`: por fornecedor e CST,
  com filtros de CST, Produtor Rural e Regime Federal.
- `Origem Tributacao Notas.sql`: mesma visão analítica, sem filtros adicionais.
- `Origem Tributacao Notas - Sintético.sql`: totais por tributação/CST, sem
  identificação do fornecedor.

Nas visões analíticas, `TOTAL_NOTAS` é o total do tipo/CST, `TOTAL_NOTAS_FORNECEDOR`
é o total do fornecedor após os filtros e `TOTAL_NOTAS_RETORNADAS` é o total
geral retornado.
