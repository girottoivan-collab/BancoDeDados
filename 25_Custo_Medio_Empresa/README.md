# Preservacao de custo medio com saldo zero

A correcao usa a linha de maior DTMOVIMENTO estritamente anterior, para a mesma IDEMPRESA, IDPRODUTO e IDSUBPRODUTO, quando a quantidade consolidada e zero. Preserva VALCUSTOMEDIO e VALCUSTOMEDIOBRUTO dessa linha. Sem linha anterior, usa zero. O calculo para quantidades diferentes de zero permanece igual.

- `00_original.sql`: definicao anterior, para reversao.
- `01_correcao.sql`: definicao corrigida; terminador @.
- `02_teste_isolado.sql`: copia da procedure e tabelas de teste, executadas sem autocommit e desfeitas por ROLLBACK. Configuracao habilitada apenas na copia de teste.

Teste no FERRARI: saldo 10 com custos 12,50 / 15,00; duas datas seguintes com saldo zero mantiveram ambos; nova entrada de 4 unidades calculou 20,00 / 25,00; outra empresa sem historico manteve zero. Todas as assercoes passaram.

A substituicao da procedure nao reprocessa automaticamente registros historicos ja gravados.

Aplicacao em 28/10/2026: nao concluida devido a bloqueio pela sessao 22752. A tentativa (sessao 27000) foi cancelada, sem commit e sem encerrar a sessao bloqueadora.
