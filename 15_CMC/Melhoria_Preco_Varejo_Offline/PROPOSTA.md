# Atualiza??o do pre?o varejo offline ap?s o CMC

Data: 11/11/2026. Base: `../ObjetosCMC_V3.sql`.


## Versoes para comparacao

| Arquivo | Leitura da configuracao | Decisao dentro do laco |
| --- | --- | --- |
| `SP_PROCESSA_CUSTO_MEDIO_COMPRA_CMC_V1.sql` | Consulta DBA.CONFIG_FAT_ENTRADA por movimento | IF EXISTS consulta a configuracao da empresa |
| `SP_PROCESSA_CUSTO_MEDIO_COMPRA_CMC_V2.sql` | Carga unica no inicio em tabela temporaria por empresa | IF valida I_TIPOMOVPRECO obtido da fotografia |
| `SP_PROCESSA_CUSTO_MEDIO_COMPRA_CMC_V3.sql` | LEFT JOIN com a configuracao no cursor ROW_MOV | IF valida CFG.TIPOMOVPRECO retornado como I_TIPOMOVPRECO |

V1 reproduz a primeira proposta. V2 utiliza carga antecipada. V3 integra a configuracao ao cursor por LEFT JOIN. As tres definem o mesmo objeto DBA.SP_PROCESSA_CUSTO_MEDIO_COMPRA_CMC e sao alternativas para comparacao; a ultima definicao aplicada substitui a anterior. Todas mantem o mesmo UPDATE de preco e a mesma base ObjetosCMC_V3.sql. As secoes de carga inicial e tabela temporaria abaixo descrevem a V2.

## Objetivo e regra

Ap?s atualizar o CMC de cada movimento, copiar `DBA.PRODUTO_CUSTO.SUGESTAOVAREJO`, convertido para `DECIMAL(18,2)`, para `DBA.POLITICA_PRECO_PRODUTO_OFF.VALPRECOVAREJO`, somente quando a configura??o de faturamento de entrada da empresa do movimento estiver com `TIPOMOVPRECO = 'F'`.

| Configura??o | Comportamento adicional |
| --- | --- |
| F ? offline | Atualizar registros offline existentes |
| L ? online | Nenhuma atualiza??o de pre?o pela melhoria |
| N ? n?o gera pre?os | Nenhuma atualiza??o de pre?o pela melhoria |
| Ausente, nula ou outro valor | Nenhuma atualiza??o de pre?o pela melhoria |

## Implementa??o

`SP_PROCESSA_CUSTO_MEDIO_COMPRA_CMC_V2.sql` contem a procedure V3 com carga inicial da configuracao e atualizacao condicional do preco. Revisao em 12/11/2026: a configuracao passa a ser lida uma unica vez no inicio da SP.

Antes dos lacos, a SP copia IDEMPRESA e TIPOMOVPRECO de DBA.CONFIG_FAT_ENTRADA para a tabela temporaria de sessao SESSION.CMC_CONFIG_FAT_ENTRADA. ON COMMIT PRESERVE ROWS conserva essa fotografia durante os commits internos; WITH REPLACE reinicializa a tabela em cada chamada na mesma sessao. A tabela e isolada por sessao, sem compartilhamento entre execucoes concorrentes em sessoes diferentes.

O cursor ROW_MOV consulta apenas essa fotografia e retorna I_TIPOMOVPRECO: F quando a empresa tem configuracao F; N nos demais casos. Dentro do laco, IF ROW_MOV.I_TIPOMOVPRECO = 'F' decide se executa o UPDATE, apos os updates do CMC e antes do historico e do commit. A tabela de configuracao do sistema nao e relida durante o processamento. Empresas de um mesmo agrupamento continuam respeitando suas configuracoes individuais. Assume-se configuracao estatica durante toda a chamada, conforme a regra informada.

Os par?metros do comando solicitado s?o substitu?dos pelos campos do movimento rec?m-processado:

| Par?metro | Campo |
| --- | --- |
| IDEMPRESA | ROW_MOV.I_IDEMPRESA |
| IDPLANILHA | ROW_MOV.I_IDPLANILHA |
| IDSUBPRODUTO | ROW_MOV.I_IDSUBPRODUTO |
| NUMSEQUENCIA | ROW_MOV.I_NUMSEQUENCIA |

Foi mantida a sele??o do destino por subproduto e planilha de entrada, sem adicionar filtro por empresa ou sequ?ncia ao destino. Todas as linhas offline que satisfizerem esses dois filtros ser?o atualizadas. A coluna no `SET` fica sem qualifica??o pelo alias, seguindo o padr?o dos updates da V3.

A opera??o ? UPDATE: n?o cria linha offline inexistente. N?o recalcula a sugest?o de varejo; l? o valor dispon?vel em PRODUTO_CUSTO ap?s os updates de CMC e seus efeitos s?ncronos. N?o inclui processamento adicional dos destinos MCC/TRC; o pre?o usa as chaves do ROW_MOV, conforme solicitado.

## Premissas para homologa??o

- Confirmar no cat?logo que `CONFIG_FAT_ENTRADA.IDEMPRESA` ? o v?nculo correto e que existe uma configura??o efetiva por empresa. O DDL dessa tabela n?o foi localizado nos arquivos consultados. `EXISTS` evita erro de cardinalidade, mas configura??es conflitantes com ao menos um F habilitariam a atualiza??o.
- Confirmar que os mecanismos existentes atualizam `PRODUTO_CUSTO.SUGESTAOVAREJO` de forma s?ncrona ao alterar o CMC. Se a sugest?o depender de uma etapa posterior, ser? necess?rio integrar essa etapa antes do novo UPDATE.
- Confirmar unicidade da origem pelas quatro chaves fornecidas. Mais de uma linha causa erro de subconsulta escalar. Origem ausente ou sugest?o nula resulta em atribui??o de NULL, ou erro se o destino n?o aceitar NULL, conforme o comando solicitado. N?o foi introduzido fallback para zero ou preserva??o silenciosa do pre?o.
- Validar o alcance do destino por subproduto/planilha em ambiente com m?ltiplas empresas e sequ?ncias, pois o filtro fornecido n?o inclui esses campos.

## Transa??o e implanta??o

A atualiza??o do pre?o participa da transa??o do movimento junto do CMC e do hist?rico, antes do commit j? existente. N?o foram adicionados commits ou handlers. Erros seguem o comportamento da V3 e devem ser tratados pelo chamador; movimentos anteriores j? confirmados permanecem gravados.

Homologar em base de teste com fila controlada. Executar somente a defini??o da nova procedure, usando delimitador compat?vel com o cliente SQL, e manter a calculadora V3 e demais depend?ncias existentes. A execu??o de `CALL DBA.SP_PROCESSA_CUSTO_MEDIO_COMPRA_CMC()` processa toda a fila pendente e realiza commits internos; n?o deve ser usada como teste em produ??o.

`ROLLBACK_SP_V3.sql` restaura exclusivamente a defini??o local anterior da procedure. Antes da implanta??o, salvar tamb?m a defini??o efetivamente instalada: ela pode divergir da V3 local. A restaura??o da defini??o n?o desfaz dados j? confirmados; eventual recomposi??o dos pre?os exige valores anteriores preservados na homologa??o/implanta??o.

## Crit?rios de aceite

1. F: ap?s o CMC, o pre?o offline corresponde ao CAST da sugest?o do movimento, inclusive com mais de duas casas decimais na origem.
2. L, N, configura??o ausente e nula: pre?o offline permanece inalterado e CMC segue o fluxo da V3.
3. Agrupamento com empresas F e L: somente movimentos da empresa F alteram pre?o.
4. Mesmo subproduto em outras planilhas: linhas de outras planilhas permanecem inalteradas; todas as linhas que casam com os filtros fornecidos s?o atualizadas.
5. Diferentes sequ?ncias na origem: o valor consultado corresponde ? sequ?ncia do movimento processado.
6. Destino inexistente: nenhuma linha criada; origem ausente, nula ou duplicada: conferir comportamento descrito nas premissas.
7. Hist?rico e conclus?o da fila continuam funcionando; validar reprocessamento e falha de pre?o antes do commit com o tratamento transacional do chamador.
8. Confirmar que a sugest?o lida j? reflete o CMC rec?m-atualizado e que o fluxo n?o gera recurs?o inesperada em triggers de pre?o.

## Validacao realizada

Revisao estatica em 12/11/2026: confirmada uma unica leitura de DBA.CONFIG_FAT_ENTRADA, antes dos dois lacos; o cursor utiliza somente a fotografia da sessao e o IF valida o valor retornado. Conferidos PRESERVE ROWS para os commits internos e WITH REPLACE para chamadas sucessivas. A ordem CMC -> preco offline -> historico -> commit permanece preservada. Nao houve compilacao ou execucao no banco.

Acrescentar a homologacao: duas chamadas na mesma sessao, commits entre movimentos e configuracoes distintas por empresa. Confirmar suporte e permissoes para a tabela temporaria declarada no ambiente DB2 utilizado.


## Proposta V3 - JOIN no cursor de movimentos

Arquivo: `SP_PROCESSA_CUSTO_MEDIO_COMPRA_CMC_V3.sql`.

O cursor ROW_MOV faz LEFT JOIN de DBA.CONFIG_FAT_ENTRADA com MOVIMENTO_CUSTO por IDEMPRESA e retorna CFG.TIPOMOVPRECO como I_TIPOMOVPRECO. O relacionamento usa a empresa do movimento, incluindo as empresas do agrupamento, e nao somente a empresa da fila externa.

Dentro do laco, IF ROW_MOV.I_TIPOMOVPRECO = 'F' habilita o UPDATE offline. A configuracao nao possui filtro no WHERE: L, N, NULL ou ausencia de configuracao mantem o processamento normal do CMC e nao executam o UPDATE de preco. Nao ha tabela temporaria ou SELECT separado de configuracao no corpo do laco.

Premissa obrigatoria: no maximo uma linha de CONFIG_FAT_ENTRADA por IDEMPRESA. Duplicidades multiplicam movimentos no cursor; se a chave real incluir outros campos, completar o JOIN antes da implantacao. Essa premissa deve ser confirmada no catalogo e nos dados. O ganho de performance depende do plano de execucao, indices, estatisticas e volume; nao foi medido.

Validacao estatica: V1 e V2 preservadas; conferidos LEFT JOIN pela empresa do movimento, ausencia de filtro de configuracao no WHERE e IF pelo campo do cursor. UPDATE de preco, historico, commits e demais regras permanecem iguais aos da V1. Sem compilacao ou execucao no banco.

Homologar empresas F, L, N, configuracao nula e ausente, alem de agrupamento com modos distintos. Confirmar a unicidade por empresa e comparar a quantidade de movimentos com a V1, o historico e os precos resultantes. Comparar planos e tempos em filas representativas.
