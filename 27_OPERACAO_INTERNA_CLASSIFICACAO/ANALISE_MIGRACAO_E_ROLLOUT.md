# Análise da migração e do rollout da classificação de operações

Data: 13/11/2026. Revisão estática dos quatro arquivos da pasta. Nenhum comando foi executado no banco e os arquivos de origem não foram alterados.

## Parecer

**A proposta não está pronta para rollout com preservação do comportamento atual.** A carga inicial não reproduz todas as condições da `SP_PROCESSA_SALDO_VAtual.sql`, e a SP proposta introduz alterações adicionais em valores, datas e tratamento de documentos. Corrigir somente o de/para não resolve essas diferenças.

No arquivo entregue, os comandos após a SP são um `INSERT INTO DBA.OPERACAO_INTERNA_CLASSIFICACAO ... SELECT` (linhas 1686–1878), seguido de `COMMIT`. Não existem ali updates de `OPERACAO_INTERNA`. Este parecer considera esse INSERT como a carga de rollout mencionada na solicitação.

Referências de linha abaixo usam `Atual` para `SP_PROCESSA_SALDO_VAtual.sql` e `Proposta` para `Proposta de Melhoria 2024.sql`.

## 1. Funcionamento atual e alcance real da proposta

Hoje a SP recebe atributos da movimentação e decide quais acumuladores alimentar por condições independentes. As regras variam conforme movimenta saldo, natureza de entrada/saída, categoria, subcategoria, operação, nota e flags. A mesma operação pode participar de indicadores diferentes, com critérios distintos para quantidade, valor, lote, giro, CMV e datas.

A proposta cria uma classificação por operação (`IDOPERACAO` é a PK), converte a classificação em flags pela view e faz a SP usar parte dessas flags. O fluxo demonstrado é:

`OPERACAO_INTERNA_CLASSIFICACAO → VIEW de flags → SP_PROCESSA_SALDO → acumuladores persistidos → consultas das telas`.

A view apresentada não consulta `ESTOQUE_SINTETICO` nem lista movimentos por período. Ela fornece flags à SP. Não foram fornecidos os SQLs das telas nem uma view de análise de compra e venda; portanto, não é possível validar seus filtros, totais, abatimentos ou dependências somente com estes arquivos.

Alterar a classificação não altera os acumulados já gravados. É necessário reprocessar os movimentos do período atingido, usando o processo oficial que reconstrói os derivados, e conferir também as consequências sobre saldo atual, lotes, última compra/venda e sugestão de compra.

## 2. Solicitação versus desenho proposto

O PDF (páginas físicas 5 e 6, HU001 e HU002) pede seleção de COIs por tela/grupo. O protótipo tem três colunas independentes: **Histórico Compra e Venda**, **Entradas e Saídas** e **Transferências e Bonificações**. Também pede manter as devoluções descontadas na linha do COI de origem, migrar a opção antiga de transferências e aplicar a configuração em todos os locais do sistema.

| Requisito | Situação encontrada | Trabalho necessário |
|---|---|---|
| Seleção independente nos três grupos | Uma única classificação por COI; não há flags de participação por grupo | Acrescentar configuração por grupo de consulta e definir sua aplicação no consumidor; um único `TIPOCOI` não representa o protótipo completo |
| Defaults iguais aos atuais | INSERT aproxima regras e mistura condições comentadas como “Gerencial” | Elaborar matriz por indicador e contexto, separando regras das telas de regras da SP |
| Migrar “Apresentar notas de transferência” | O INSERT não lê a configuração antiga | Localizar sua persistência e escopo; transportar a seleção para o grupo correspondente antes de retirar a opção |
| Devolução abatida na linha de origem | A classificação guarda somente o COI da movimentação | Validar os vínculos da devolução com a origem nas consultas; considerar origem excluída, consignação e devolução parcial |
| Permitir ocultar histórico sem custo de consulta | Não há código de tela no SQL | Criar processo e evitar executar a consulta quando o histórico estiver oculto |
| Ativação controlada, somente usuário CISS | A arquitetura pede atributo; a SP proposta usa o novo modelo incondicionalmente | Criar atributo e desvio efetivo entre regra antiga e nova, com default preservando a operação vigente |
| CRUD, auditoria e alerta de reprocessamento | Somente tabela/view/SP/carga estão entregues | Implementar permissões, log de inclusão/alteração/exclusão, alerta e tratamento do período afetado |

Há uma contradição na HU001: o processo se chama “Ocultar”, mas os bullets dizem que desmarcado não carrega e marcado carrega. A arquitetura orienta ocultar quando habilitado. É necessário fechar essa semântica antes da implementação. A arquitetura também remete o CRUD à HU001, mas ele aparece como HU002 no PDF.

É necessário decidir se a configuração é global ou por empresa. A tabela proposta é global e sua PK não permite classificações diferentes por empresa. A configuração anterior e o atributo novo precisam ter escopos compatíveis.

## 3. Validação da carga de rollout

**Resultado: cobertura parcial, com divergências demonstráveis pelas condições do código.** Os exemplos abaixo representam combinações de atributos; sua ocorrência e quantidade no cadastro de cada cliente precisam ser medidas no banco.

| Ponto | Regra atual | Carga/consumo proposto | Consequência e ajuste |
|---|---|---|---|
| Compra de entrada | No ramo de entrada, categoria C ou D com estorno T alimenta compra (Atual 810–822) | O de/para inclui isso, mas adiciona `OR TIPOMOVIMENTO='C'` fora do limite `<1000` (Proposta 1728–1744) | Compra básica está coberta; a ampliação precisa de validação. Uma saída com movimento C pode receber COMPRA e violar o CHECK |
| Devolução de compra | Categoria D, estorno F e item diferente de D12 (Atual 936–947) | O segundo OR equivale a qualquer D de saída (Proposta 1761–1766) | Esse OR torna inócuas as restrições anteriores; retirar a união genérica ou separar o contexto gerencial |
| Estorno D de saída | Conta como venda (Atual 965–979) | Cai em DEVOLUCAO antes do WHEN de VENDA | Passa a devolução de compra; a condição de venda com estorno torna-se inalcançável para esses registros, salvo desvios anteriores no CASE |
| D12 de saída | Transferência, sem QTD/VAL de devolução de compra (Atual 936–947 e 987–1000) | Cai em DEVOLUCAO antes de TRANSFERENCIA | Perde transferência e passa a somar devolução de compra |
| D12 de entrada, D e estorno F | Não soma devolução de venda no sintético; soma transferência (Atual 776–808 e 840–852) | O WHEN de devolução não exclui D12 e precede transferência (Proposta 1814–1838) | Perde transferência e passa a somar devolução de venda. No lote, o legado tem regra diferente e pode somar devolução: não uniformizar sem decisão explícita |
| D3 de entrada, D e estorno F | Excluído da devolução no sintético; não excluído no lote (Atual 706 e 777–784) | Não é excluído da classificação de devolução | Divergência comprovada com a SP atual; preservar a diferença por destino ou aprovar mudança funcional |
| D5/D6 de entrada | Excluídos de devolução no ramo com saldo | O OR gerencial com movimento E e categoria D volta a incluí-los (Proposta 1828–1834) | Não usar esse OR para definir o acumulador do sintético |
| Reentrega | `FLAGGERARREENTREGA='F'` condiciona devolução (Atual 649–675, 706 e 777–784) | A flag ainda é buscada, mas deixou de condicionar os acumuladores substituídos por `LB_DEVVENDA` | A decisão depende do documento/item, não cabe em de/para estático; reaplicar o filtro na SP após consultar a reentrega |
| Venda B2 antecipada | No ramo com saldo, B2 depende de `NOTAS.FLAGVENDAANTECIPADA='F'`, salvo outra condição de venda aplicável | O INSERT classifica B2 como VENDA independentemente da nota | De/para sozinho não preserva o comportamento; manter condição dinâmica que também possa impedir a venda |
| A11/A14 e personalização | O ramo com saldo exclui esses itens na condição normal de venda | O INSERT os exclui parcialmente, mas o IF da SP força venda para categoria A (Proposta 304–306) | A regra fixa pode ignorar tanto exclusões legadas quanto uma classificação escolhida como OUTROS |
| P1/H8 e operações sem saldo | No ramo sem saldo, quantidade de venda e valor de venda têm critérios diferentes (Atual 362–385) | O de/para reúne P1/D11/H8 como VENDA; a SP usa a mesma flag para quantidade e valor | Pode passar a somar valor antes não somado. D11 exige cuidado adicional com o acumulador de devolução |
| 1001, 1300, 1095, 1090, 3000 e 3001 | Dependem de ramos/exceções diferentes | Existem IDs explícitos e ORs por movimento no de/para | Validar individualmente com os atributos reais; por exemplo, movimento V pode reintroduzir IDs excluídos da condição normal |
| Bonificação H3 | Quantidade e valor dependem de H3, sem teste de valor de bonificação positivo (Atual 854–865) | Exige categoria H no INSERT e `LDE_VALBONIFICACAO > 0` para ativar a flag (Proposta 275) | Movimento H3 com valor de bonificação zero ou negativo deixa de acumular; reversões também exigem teste |
| Transferência F1/F4/F5/F6/F7 | Condição independente por item | Representada pelo WHEN de transferência, se nenhum WHEN anterior capturar a operação | Cobertura parcial: testar precedência de compra/devolução/venda e natureza efetiva |
| ICMS da devolução de compra | Não exclui D12 (Atual 950–955), embora QTD/VAL excluam | Agora usa `LB_DEVCOMPRA`, igual a QTD/VAL (Proposta 1150–1156) | Classificar corretamente D12 como transferência não preservará esse ICMS; exige indicador/regra própria ou mudança aprovada |
| Promoção | Sem saldo: flag de promoção; com saldo: flag de promoção e operação diferente de 3001 | Agora depende de promoção e `LB_VENDA` (Proposta 308) | Não é equivalência geral; comparar o indicador separadamente |
| Avulso, balanço, perda, quebra e desagregação | Existem tratamentos específicos, inclusive balanço por ID 2000 | A view expõe flags, mas a SP não consome essas flags; o balanço continua fixo em 2000 | A configuração dessas classes não torna esses tratamentos dinâmicos. O INSERT sequer inicializa PERDA/QUEBRA/DESAGREGACAO |

Uma limitação estrutural merece destaque: a regra antiga usa condições independentes, e o CASE novo escolhe apenas o primeiro resultado. Mesmo acertando sua ordem, não é possível representar com um único tipo diferenças como D12 no lote versus sintético, ICMS versus QTD/VAL e quantidade versus valor sem saldo. É necessário manter predicados específicos ou ampliar o modelo.

Também não é suficiente derivar entrada/saída somente pelo número do COI: a SP atual desvia pela `UF_GETNATUREZACOI` no ramo com saldo. Validar a classificação numérica contra o resultado dessa função no cadastro real.

## 4. Problemas da SP proposta que a carga não resolve

1. **Venda antecipada avaliada antes da leitura.** `LS_FLAGVENDAANTECIPADA` é usada na linha 304, mas só recebe valor da nota na linha 332. Além disso, o IF só força TRUE: não desfaz o TRUE recebido do catálogo para B2 antecipada. Carregar a nota antes e calcular a elegibilidade final conforme o contexto, sem reintroduzir COIs excluídos pelo usuário.

2. **Regressão do cálculo tributário de devolução.** A SP atual consulta o atributo 663 para escolher o valor de devolução de venda (Atual 783–808). A proposta substitui o bloco por uma fórmula única (Proposta 983–999). Reaplicar o comportamento vigente para ambas as configurações.

3. **Mudança no valor de entrada do estoque.** A proposta subtrai `LDE_VALBONIFICACAO` de `VALENTRAESTOQUE` em dois caminhos (Proposta 942 e 944); isso não existe no objeto atual (Atual 743 e 745). Pode alterar custo médio e valores posteriores. Não é mero ajuste de seleção de COI e deve ser retirado desta migração ou tratado como alteração funcional independente, com validação própria.

4. **Flag errada na devolução do saldo atual.** Em `ESTOQUE_SALDO_ATUAL.QTDDEVVENDA`, a linha 789 usa `LB_VENDA`, enquanto deveria respeitar a elegibilidade de devolução. No ramo sem saldo do sintético, `VALDEVVENDA` ainda usa diretamente D11 (Proposta 558), enquanto a quantidade passou a usar flag: há inconsistência entre destinos e métricas.

5. **Update de última compra escreve na coluna de venda.** Proposta 1663–1670 atualiza `QTDULTIMACOMPRA` e `DTULTIMAVENDA`, compara venda com `LD_ULTCOMPRA` e não atualiza `DTULTIMACOMPRA`. Corrigir o SET para `DTULTIMACOMPRA = LD_ULTCOMPRA` e o predicado para comparar a coluna de compra. Não basta corrigir a classificação.

6. **Última compra não acompanha o objeto atual nem a configuração.** O atual considera categorias C e H, com movimento contábil T (Atual 1168 e 1183). O novo código é condicionado a `LB_COMPRA` e sua busca ainda filtra categoria C (Proposta 1432–1464). Assim, uma H3 classificada como BONIFICACAO deixa de atualizar a compra como antes, e uma compra personalizada fora de C não encontra necessariamente sua própria planilha. Definir separadamente a elegibilidade de última compra e alinhar a busca dos detalhes.

7. **Datas anteriores não são preservadas em movimentos neutros.** A leitura dos valores anteriores passa a ocorrer só para compra ou venda (Proposta 1338–1355), mas `ESTOQUE_SALDO_ATUAL` é excluído e reinserido também para outros movimentos. Nesses casos as variáveis anteriores podem ficar NULL e ser convertidas para 1900-01-01. Ler/preservar as datas para todos os caminhos de reconstrução do saldo atual.

8. **Última venda obtida de qualquer data do sintético.** O MAX em Proposta 627–640 não restringe a registros com venda. Uma compra/balanço posterior pode ser tomada como última venda. Reutilizar critério de venda válido e testar lançamento retroativo.

9. **Operação sem classificação.** O SELECT da view é um INNER JOIN, sem fallback, e as variáveis não têm default F. Se o cadastro não tiver a operação, o handler de NOT FOUND é acionado e as flags podem permanecer NULL. Definir comportamento explícito para cadastro incompleto e garantir classificação ao criar novos COIs; DELETE pelo CRUD também precisa de tratamento.

10. **Não existe chave de ativação efetiva.** Os atributos 91 etc. já presentes não implementam a nova configuração pedida pela arquitetura. É preciso definir o novo atributo, valor inicial, escopo e ramificação para usar o legado quando desativado.

## 5. Ajustes no script de instalação

- Retirar ou condicionar o `DROP CONSTRAINT` da linha 25: na instalação limpa a tabela acabou de ser criada e a constraint ainda não existe. Separar script de criação e script de evolução.
- Corrigir o CHECK: `TIPOCOI='OUTROS'` permite qualquer caractere não nulo em `TIPOENTRADASAIDA`; validar E/S independentemente do tipo. A regra também aceita 2000 como saída para determinados tipos, embora a carga o defina como entrada.
- Definir tratamento para eventual IDOPERACAO=1000. O CASE de direção não gera valor para ele e a coluna é NOT NULL; medir se existe antes da carga.
- Revisar desagregação de entrada: a tela do PDF apresenta esse indicador, mas o CHECK admite DESAGREGACAO apenas em saída e a view só oferece a flag de saída. É uma lacuna de escopo a resolver antes de declarar cobertura da tela.
- Carregar e validar a classificação antes de ativar a nova SP. O arquivo atual substitui a SP e faz COMMIT antes da carga; isso cria uma janela com consumidor ativo e catálogo vazio se houver processamento concorrente.
- O `NOT EXISTS` evita reinserção de IDs, mas não corrige classificações já carregadas incorretamente. Prever carga inicial e correção versionada sem sobrescrever personalizações posteriores do cliente.
- Garantir privilégios dos objetos e das rotinas chamadoras e validar dependências/revalidação no ambiente alvo. Compilar e executar em homologação com a versão Db2 efetiva; a presente análise não certifica compilação.

## 6. Plano de migração recomendado

1. **Fechar o contrato funcional.** Separar tipo da operação, participação por grupo de tela e elegibilidade dos acumuladores. Definir devolução ligada à origem, escopo por empresa, processo de ocultação e comportamento de COIs novos/sem classificação. Não ampliar o efeito sobre giro, CMV, custo e sugestão de compra sem decisão funcional.
2. **Partir da SP atual.** Aplicar a parametrização sobre o objeto vigente, preservando as correções já presentes. Evitar substituir diretamente pelo protótipo de 2024. Corrigir os dez pontos acima e implementar o atributo de ativação.
3. **Construir diagnóstico de cadastro.** Para cada COI, levantar categoria/item, flags, movimento e natureza efetiva; comparar cada flag proposta com a regra antiga por indicador. Listar colisões entre WHENs, ausências, violações do CHECK e diferenças de sintético/lote/valor/data. Usar dados das notas para venda antecipada e reentrega.
4. **Registrar baseline.** Copiar definição vigente da SP, configuração antiga de transferências e resultados por empresa/produto/local/data dos acumuladores e das telas; guardar a classificação inicial e sua versão. Preparar restauração da regra e dos derivados.
5. **Instalar sem ativar.** Criar/evoluir tabela e view, carregar classificação corrigida, migrar configurações anteriores, criar atributo desativado, instalar SP compatível e entregar CRUD/permissões/auditoria/telas. Não deixar processamento consumir catálogo incompleto.
6. **Homologar por comparação.** Processar os mesmos movimentos em duas bases/cópias isoladas: legado e novo com configuração equivalente. Não chamar as duas SPs sobre os mesmos acumuladores. Comparar quantidades, valores e datas, inclusive os derivados e resultados de tela; justificar qualquer diferença funcional intencional.
7. **Ativar em janela controlada.** Coordenar lançamentos e reprocessamento para não misturar regras. Alterar o atributo, reconstruir o período definido pelo processo oficial e conciliar antes de liberar. Não é suficiente executar UPDATE de configuração nem reaplicar a SP sobre agregados existentes, pois isso pode somar movimentos novamente.
8. **Liberar personalização e acompanhar.** Após provar equivalência do default, testar exclusões/inclusões por grupo e monitorar tempo de processamento, consultas, locks e diferenças. Toda mudança que afete acumuladores históricos deve informar e executar o reprocessamento correspondente.

Rollback deve restaurar SP, atributo e configuração compatíveis. Se movimentos ou reprocessamentos já ocorreram sob a nova regra, restaurar somente o código não reverte os valores persistidos: reconstruir os derivados sob a regra antiga ou restaurar o baseline com tratamento dos movimentos posteriores.

## 7. Critérios mínimos de aceite

- Configuração inicial equivalente: nenhuma diferença não explicada em cada acumulador, datas, lotes, sugestão de compra e telas de período/mensais.
- Cobrir compra C, bonificação H3 com valores positivo/zero/negativo, estorno D de entrada e saída, D3/D5/D6/D11/D12, transferências F1/F4/F5/F6/F7, B2 antecipada T/F, A11/A14, promoção e operações sem saldo P1/H8.
- Testar 80/1080/1001/1090/1095/1300/2000/3000/3001 com atributos reais; avaliar ID 1000 se existente. Executar com e sem lote, estornos/reversões, reentrega T/F, atributos 663 e 91 e natureza efetiva distinta da inferência numérica, quando aplicável.
- Testar movimento neutro posterior a compra/venda, lançamento retroativo, várias notas no mesmo dia, última compra H e compra personalizada fora de C.
- Testar o caso de consignação COI 4/origem e devolução 1034 citado no PDF, origem excluída e devolução parcial, conferindo a linha correta e evitando abatimento indevido da compra normal.
- Validar os três grupos independentemente, a migração da seleção antiga de transferências, todos os pontos de abertura das telas e a ausência de consulta quando o histórico estiver oculto.
- Testar nova operação sem classificação, exclusão via CRUD, repetição da carga, ativação/desativação e rollback com reprocessamento.

## Conclusão de liberação

A direção da solução é aproveitável, mas **a carga atual não garante equivalência e a SP proposta não deve substituir diretamente a vigente**. Os bloqueios são: perda de condições na classificação, regras dinâmicas removidas ou mal posicionadas, alterações indevidas de valores/datas e falta de representação dos grupos do protótipo. Após corrigir desenho e SP, a liberação depende de comparar os dados reais e os consumidores das telas, que não estão disponíveis nesta pasta.
