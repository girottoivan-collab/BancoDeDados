# Validação CISS-191305

Validação realizada em 05/11/2026 por análise dos três arquivos e execução no Db2 NEGRAOH de homologação, versão 11.5.8.0, schema DBA. Os arquivos originais foram preservados. Não houve alteração de índices, estatísticas ou dados de negócio. Os registros de EXPLAIN foram capturados na transação e revertidos com ROLLBACK.

## Parecer

As três consultas novas executaram sem erro nos cenários avaliados. A seleção de uma única conferência torna a associação consistente entre listagem, itens e cálculo de status. Entretanto, **não recomendo aprovação irrestrita como está**: há perda comprovada de usuário/data de conferências sem itens e regressão de performance em diversos cenários. As regras de desempate e associação por 21 caracteres precisam de aceite funcional.

A alteração modifica quais conferências são consideradas. Igualdade do total de linhas não significa igualdade de conteúdo.

## 1. Regra comum às três alterações

Antes, o vínculo principal era diretamente por `SUBSTR(CODBARVOLUME,1,22) = SUBSTR(CODIGOBARRAS,1,22)`, podendo trazer várias conferências. A segunda parte do UNION de itens era uma exceção: já usava 21 caracteres, diferentemente da consulta de status.

Agora a tabela derivada VC escolhe no máximo uma conferência por volume:

1. Busca candidatas com os primeiros 21 caracteres iguais.
2. Elimina candidatas sem qualquer item em CONFERENCIA_VOLUME_ITEM.
3. Calcula EXATA comparando os primeiros 22 caracteres e TEMEXATA por volume.
4. Havendo candidata exata **com itens**, considera somente as exatas. Não exige produto em comum para elas.
5. Sem exata com itens, aceita candidatas de 21 caracteres se houver pelo menos um par IDPRODUTO/IDSUBPRODUTO em comum com os itens recebidos.
6. Entre as candidatas aceitas, escolhe o maior IDCONFERENCIAVOLUME.

“Exata” significa igualdade de prefixo de 22 caracteres, não necessariamente do código integral. Uma exata sem itens é descartada antes de TEMEXATA e não impede a escolha de uma alternativa com itens.

Maior ID é um desempate determinístico, mas não comprova a última alteração ou a conferência correta. Não há consolidação de contagens anteriores.

## 2. Validação por arquivo

### d_recepcao_volume_sql.txt

**Alteração:** substitui o LEFT JOIN direto de CONFERENCIA_VOLUME pelo seletor VC e um LEFT JOIN pela chave da conferência. O seletor repete os filtros de período e número da nota.

**Impacto:** evita multiplicação causada por várias conferências do mesmo prefixo e permite associação alternativa por 21 caracteres. Usuário e DTHORARECEPCAO passam a representar somente a escolhida. Os status continuam vindo de RN/RNV, sem recálculo nesta consulta.

**Problema comprovado:** exigir itens elimina da associação cabeçalhos de conferências iniciadas sem itens. Na nota 54599, ambas as versões retornam 42 linhas, mas 33 diferem. Na nota 54598, ambas retornam 183 linhas, mas 102 diferem. Nessas amostras, mantém a quantidade de linhas e perde metadados de conferência.

**Performance:** o seletor não repete explicitamente os filtros de empresa e status. Isso não altera por si só o resultado final, mas pode preparar candidatas para volumes descartados depois. Não se pode presumir que esses filtros sejam empurrados pelo otimizador através da janela e agregação.

**Parecer:** associação mais controlada; supressão dos cabeçalhos sem itens precisa ser aceita ou corrigida. Houve regressão nas amostras com resultados.

### d_itens_confvolume_sql.txt

**Alteração:** ambos os ramos do UNION ALL usam o mesmo seletor VC. O primeiro mantém LEFT JOIN para conservar itens esperados ainda não contados; o segundo usa JOIN para retornar produtos extras da conferência escolhida.

**Efeito positivo:** corrige a assimetria anterior: itens esperados eram associados por 22 caracteres e extras por 21, sem escolha única. Conferências descartadas deixam de gerar produtos extras na tela.

**Impactos:** os itens das conferências descartadas deixam de participar. Uma alternativa de 21 caracteres contendo somente produtos estranhos ao volume não será aceita; esses produtos deixam de aparecer como divergência. Se as contagens forem cumulativas entre conferências, selecionar somente o maior ID pode produzir resultado incompleto. CASE de quantidade, mensagens e colunas retornadas foram mantidos.

**Caso comprovado:** volume 933379, código 0080987003500380350550, recepção 54599: antes IDCONFERENCIAVOLUME=900960, usuário 1264 e data 16/02/2026 12:27:11.873789; depois esses campos ficam nulos. A conferência existe, tem igualdade de 22 caracteres e zero itens. O produto esperado continua como pendente. No volume 933241, a conferência 900959 tem um item e os resultados antigo/novo coincidiram.

**Performance:** o seletor aparece duas vezes. Os planos capturados mostram trabalho repetido; não há garantia de reutilização automática. O ajuste não elimina multiplicidade legítima por detalhes de lote/validade nem impõe unicidade de produto nos itens.

**Parecer:** corrige a inconsistência dos ramos, mas introduz mudanças funcionais. Não representa ganho geral de performance.

### d_status_recepcao_volume_sql.txt

**Alteração:** aplica o mesmo seletor nos dois ramos. Remove o JOIN ao cabeçalho CV depois da escolha, os LEFT JOINs a CONFERENCIA_VOLUME_ITEM_DETALHE e o acesso redundante RMNV no primeiro ramo; remove também os detalhes no segundo ramo.

**Validação das remoções:** esses LEFT JOINs não forneciam filtros nem valores usados no MIN; apenas poderiam multiplicar linhas. Sua remoção preserva o MIN quando a associação de conferência é a mesma. É uma simplificação válida, mas não necessariamente compensa o custo do novo seletor.

**Status:** CASE, MIN e HAVING foram mantidos. A consulta retorna volumes cujo status precisa mudar, não todos os volumes. Zero linhas não significa ausência de itens.

Uma leitura adicional retirou somente o HAVING para comparar o status calculado dos **183 volumes da recepção 54598**. Os resultados coincidiram por volume: 102 pares (status atual=0, calculado=0) e 81 pares (2,2). O HAVING original retorna zero alterações para essa nota.

Essa amostra não comprova o comportamento para colisões de prefixos, várias conferências ou produtos extras aceitos somente pela alternativa de 21 caracteres. Nesses casos o status pode mudar porque os itens considerados mudaram.

**Parecer:** remoção dos joins válida e status preservado na nota testada. A política de seleção exige as ressalvas comuns; houve regressão de tempo em amostras.

## 3. Performance medida

Milissegundos, mediana de três execuções completas, incluindo prepare, execute e leitura de todas as linhas pelo cliente. São latências observadas de ponta a ponta, não CPU ou tempo exclusivo do servidor. EXPLAIN foi capturado separadamente, fora da medição.

| Cenário | Consulta | Linhas antiga/nova | Antiga ms | Nova ms | Variação |
|---|---|---:|---:|---:|---:|
| Volume 933379 | Itens | 1/1 | 512,2 | 766,7 | +49,7% |
| Nota 211288 / empresa 2001 | Listagem | 42/42 | 184,8 | 1.041,4 | +463,7% |
| Volume 933379 | Status com HAVING | 0/0 | 1.842,8 | 1.877,5 | +1,9% |
| Volume 933241 | Itens | 1/1 | 758,7 | 729,8 | -3,8% |
| Nota 211269 / empresa 2001 | Listagem | 183/183 | 183,5 | 357,4 | +94,8% |
| Volume 933241 | Status com HAVING | 0/0 | 687,1 | 1.145,1 | +66,7% |
| Dia 13/02/2026, todas as empresas | Listagem | 588/588 | 775,9 | 1.076,0 | +38,7% |
| 07 a 13/02/2026, todas as empresas | Listagem | 5.560/5.560 | 1.275,2 | 1.721,1 | +35,0% |

Os casos das duas notas usam período de 13/02/2026. Na listagem, o número da nota seleciona todos os volumes da nota. Os casos abertos usam empresa=0, número de nota=0 e status=999. As medições pontuais de itens/status usam os respectivos IDs e códigos de volume.

Uma primeira rodada em 16/02/2026 retornou 217 linhas na listagem em ambas as versões: 292,2 ms antiga e 488,2 ms nova (+67,1%). Nessa rodada, 92 registros de cada resultado não coincidiram. No dia 13/02, foram 306 registros diferentes de cada lado; na semana, 484. As diferenças foram contadas como multiconjuntos, conservando duplicidades e sem depender da ordem.

**Conclusão de performance:** há evidência de regressão, especialmente na listagem. A melhora pontual de aproximadamente 4% em itens não demonstra ganho estrutural. Não é correto afirmar que as três novas consultas são mais rápidas.

**Limitações:** execução sequencial, antiga antes da nova, sem limpeza de cache, sem isolamento de carga concorrente e sem teste de saturação. Usaram-se literais no lugar dos parâmetros PowerBuilder; os planos com parâmetros vinculados/listas podem variar. Filtros seletivos de status, listas grandes e períodos mensais não foram medidos. Os dados recentes localizados são de fevereiro de 2026. Os resultados não certificam SLA de produção.

## 4. Planos e índices

Os JSONs contêm planos e objetos; a segunda rodada inclui streams para distinguir TBSCAN de tabela real e de resultado temporário.

Para itens do volume 933379, o plano antigo tem um acesso TBSCAN a CONFERENCIA_VOLUME_ITEM, cardinalidade estimada 1.415.947, e dois a CONFERENCIA_VOLUME, estimativa 900.147 cada. O novo tem quatro acessos TBSCAN a CONFERENCIA_VOLUME_ITEM e dois a CONFERENCIA_VOLUME, além de SORT/GRPBY e TEMP. São acessos e cardinalidades **estimados**, não contadores efetivos de linhas lidas.

Na listagem da nota 54599, o plano antigo tem TBSCAN de CONFERENCIA_VOLUME; o novo acrescenta dois acessos TBSCAN a CONFERENCIA_VOLUME_ITEM e um a RECEPCAO_MOVIMENTO_NOTA, além da seleção das candidatas.

Índices reais relevantes:

| Tabela | Índice / colunas | Avaliação |
|---|---|---|
| CONFERENCIA_VOLUME | IX_DC_CONFVOL_CODBARVOL (CODBARVOLUME) | Não tornou o join por SUBSTR uma busca seletiva nos planos avaliados. |
| CONFERENCIA_VOLUME_ITEM | IX_CONF_VOL_ITEM (IDEMPRESA, IDUSUARIO, IDCONFERENCIAVOLUME, IDPRODUTO, IDSUBPRODUTO) | Os dois campos iniciais não são filtrados nos EXISTS. Não equivale a índice começando por conferência. |
| RECEPCAO_MOVIMENTO_NOTA_VOLUME | Índices por CODIGOBARRAS, IDRECEPCAONOTA e PK por IDRECEPCAOVOLUME | Apoiam a seleção inicial. |
| RECEPCAO_MOVIMENTO_NOTA_VOLUME_ITEM | IX_RECMOVNOTVOLIT_IDRECVOL (IDRECEPCAOVOLUME) | Apoia volume, sem cobrir produto/subproduto. |
| CONFERENCIA_VOLUME_ITEM_DETALHE | Índice começando por IDCONFERENCIAVOLUMEITEM | Removê-lo do status evita acessos que o MIN não precisa. |

As estatísticas das tabelas principais são de 16/02/2026. CARD é estimativa de catálogo, não COUNT(*) atual. A idade recomenda revisão conforme as alterações reais da base; isoladamente, não prova estatística incorreta. Alguns custos estimados novos cresceram de forma extrema: não são segundos nem razões esperadas de latência.

## 5. Casos que exigem aceite funcional

| Caso | Comportamento / risco | Evidência |
|---|---|---|
| Exata sem itens | Perde usuário/data/ID; pode admitir alternativa com itens | Perda comprovada no volume 933379. |
| Várias exatas com itens | Só maior ID participa; descarta contagens das outras | Derivado da SQL, sem caso real demonstrado. |
| Exata com produtos estranhos e alternativa com produto comum | Exata prevalece; produto comum não é exigido para exatas | Derivado da SQL. |
| Somente alternativa, sem produto comum | Não associa; extras deixam de aparecer | Derivado da SQL. |
| Alternativa com um produto comum | Usa todos os itens da escolhida, inclusive extras | Derivado da SQL; um produto comum não prova identidade. |
| Prefixos iguais em empresas diferentes | Pode associar outra empresa; falta igualdade de IDEMPRESA no seletor | Risco não demonstrado em dados reais. Vínculo antigo também não filtrava empresa; ampliar para 21 reforça a necessidade de verificar. |
| Uma candidata válida para dois volumes | Não existe exclusividade inversa da conferência | Derivado da SQL; confirmar unicidade de negócio. |

Comportamentos preexistentes: `MIN(0,2)=0`, portanto itens pendentes e finalizados juntos resultam em pendente. O filtro opcional de empresa da listagem usa NPR e pode excluir notas sem vínculo em NOTA_PEDIDO_RECEBIMENTO. As primeiras amostras da empresa 2015 retornaram zero linhas nessa listagem e não foram usadas para comprovar correção funcional.

A listagem projeta dois campos chamados IDUSUARIO, um nome e um ID numérico. Isso já existia. O fetch por dicionário conserva uma única chave homônima, limitando a comparação integral dessa projeção. A perda de ID numérico e data foi comprovada independentemente no detalhamento do volume.

## 6. Recomendações

1. Se a tela deve preservar conferências iniciadas, separar a seleção de cabeçalho para identificação/usuário/data da regra que exige itens para a contagem. Retirar EXISTS indiscriminadamente também altera a prioridade.
2. Definir o desempate correto: maior ID, última alteração, conferência ativa ou consolidação. Se for data, ordenar por DTHORAALTERACAO e ID como desempate.
3. Aplicar empresa como parte da identidade quando a regra de negócio exigir e validar os prefixos com exemplos do ticket.
4. Avaliar índice em CONFERENCIA_VOLUME_ITEM começando por `(IDCONFERENCIAVOLUME, IDPRODUTO, IDSUBPRODUTO)`, para os EXISTS e joins. Validar plano e custo de manutenção antes de criar.
5. Avaliar índice por expressão em CONFERENCIA_VOLUME para `SUBSTR(CODBARVOLUME,1,21)` ou coluna gerada equivalente indexada. Índice comum no código integral não garante busca pela expressão. A definição depende dos tipos/restrições da versão.
6. Consolidar o seletor repetido em uma CTE comum aos ramos. Isso reduz duplicação lógica; reutilização/materialização e ganho dependem do otimizador e devem ser medidos.
7. Na listagem, formar primeiro o conjunto de notas/volumes filtrados por empresa, período e status, preservando a semântica do NPR e dos LEFT JOINs, e alimentar o seletor por esse conjunto.
8. Avaliar índice nos itens recebidos por `(IDRECEPCAOVOLUME, IDPRODUTO, IDSUBPRODUTO)` e acesso por data em RECEPCAO_MOVIMENTO_NOTA conforme a carga.
9. Repetir com parâmetros vinculados da aplicação, ordem alternada, mais repetições e casos da matriz. Não aplicar automaticamente todos os índices ou RUNSTATS em produção com base neste parecer.

As propostas não foram aplicadas ao banco nem aos arquivos originais.

## 7. Evidências

- `evidencias_db2.json`: metadados, índices, planos e primeira rodada.
- `evidencias_conferidas.json`: segunda rodada, planos, streams e exemplos de diferenças.
- `diagnostico_db2.json` e `diagnostico_itens_db2.json`: amostras de cabeçalhos com e sem itens.
- `validacao_funcional_db2.json`: itens dos cabeçalhos 900960/900959 e comparação de status dos 183 volumes sem HAVING.
- `validar_db2.py`: executor das consultas originais/EXPLAIN, modos benchmark e conferidas; recebe senha em argumento, sem gravá-la no arquivo.
- `diagnosticar_db2.py`, `diagnosticar_itens_db2.py`, `validar_funcional_db2.py`: leituras auxiliares reproduzíveis.

Referências IBM: [índices por expressão](https://www.ibm.com/docs/en/db2/11.1.0?topic=indexes-expression-based), [acesso por índices e EXPLAIN no Db2 11.5](https://www.ibm.com/docs/en/db2/11.5.x?topic=methods-data-access-through-index-scans), [guia de performance Db2 11.5](https://public.dhe.ibm.com/ps/products/db2/info/vr115/pdf/en_US/db2_perf_tune_115.pdf). A documentação fundamenta os mecanismos; as conclusões específicas vêm das consultas e evidências locais.
