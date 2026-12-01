# Ajuste das functions UF_DANFE_CABECALHO e UF_DANFE_PRODUTOS - NT 2025.002-RTC (IBS / CBS / IS)

| Item | Valor |
|---|---|
| Nota Técnica | NT 2025.002-RTC v1.50 (Reforma Tributária do Consumo - NF-e / NFC-e) |
| Origem das functions | `UF'S NT.sql` (versão atual, não alterada) |
| Arquivo ajustado | `UF_DANFE_NT_IBS-CBS_ADEQUADO.sql` |
| Functions | `DBA.UF_DANFE_CABECALHO(AI_IDEMPRESA, AI_IDPLANILHA)` e `DBA.UF_DANFE_PRODUTOS(AI_IDEMPRESA, AI_IDPLANILHA)` |

> **Status:** o arquivo novo foi executado como SELECT avulso na base TSTPONTO (somente leitura) e comparado com as functions atuais. As functions não foram criadas na base. Resultado e pendências nas seções 6 e 7.

---

## 1. Resumo

As duas functions já leem o XML da NF-e (`NOTA_FISCAL_ELETRONICA_XML.DADOSXML`) com `XMLTABLE`, mas só cobrem uma parte pequena dos campos da NT:

| Function | Campos da NT lidos hoje | Campos da NT no arquivo ajustado |
|---|---|---|
| `UF_DANFE_CABECALHO` | 3 (`vCBS`, `vIBSUF`, `vIBSMun` dos totais) | **35** (+32 novas colunas) |
| `UF_DANFE_PRODUTOS` | 8 (`cClassTrib`, `vBC`, `pIBSUF`, `vIBSUF`, `pIBSMun`, `vIBSMun`, `pCBS`, `vCBS`) | **119** (+111 novas colunas) |

Também foram encontrados **2 erros de caminho** e **3 problemas de precisão/ambiguidade** nas colunas que já existiam (seção 3).

**Compatibilidade:** nenhuma coluna existente foi removida ou mudou de posição. Todas as colunas novas ficam **no final** do `RETURNS TABLE`. Única mudança de tipo em coluna existente: `IBSCBS_PIBSUF`, `IBSCBS_PIBSMUN` e `IBSCBS_PCBS` passam de `DECIMAL(13,2)` para `DECIMAL(13,4)` (seção 3.3).

---

## 2. O que não era atendido na versão atual

### 2.1 UF_DANFE_CABECALHO

| Grupo da NT | Campo (tag) | Situação atual | Coluna nova |
|---|---|---|---|
| B (ide) | `dPrevEntrega` | não retorna | `DPREVENTREGA` |
| B | `cMunFGIBS` | não retorna | `CMUNFGIBS` |
| B | `tpNFDebito` | não retorna | `TPNFDEBITO` |
| B | `tpNFCredito` | não retorna | `TPNFCREDITO` |
| BB (ide/gCompraGov) | `tpEnteGov`, `pRedutor`, `tpOperGov` | não retorna | `COMPRAGOV_TPENTEGOV`, `COMPRAGOV_PREDUTOR`, `COMPRAGOV_TPOPERGOV` |
| BB | `refDFeAnt` (0-99 ocorrências) | não retorna | `COMPRAGOV_REFDFEANT` (chaves separadas por vírgula) |
| BC (ide/gPagAntecipado) | `refNFe` (1-99 ocorrências) | não retorna | `PAGANTECIPADO_REFNFE` (chaves separadas por vírgula) |
| C (emit) | `ISUFEmit` (Suframa do emitente) | não retorna | `EMIT_ISUFEMIT` |
| W03 | `ISTot/vIS` | não retorna | `TOTAL_VIS` |
| W03 | `IBSCBSTot/vBCIBSCBS` | não retorna | `TOTAL_VBCIBSCBS` |
| W03 | `gIBS/gIBSUF/vDif`, `vDevTrib` | não retorna (só `vIBSUF`) | `TOTAL_IBSUF_VDIF`, `TOTAL_IBSUF_VDEVTRIB` |
| W03 | `gIBS/gIBSMun/vDif`, `vDevTrib` | não retorna (só `vIBSMun`) | `TOTAL_IBSMUN_VDIF`, `TOTAL_IBSMUN_VDEVTRIB` |
| W03 | `gIBS/vIBS`, `vCredPres`, `vCredPresCondSus` | não retorna | `TOTAL_VIBS`, `TOTAL_IBS_VCREDPRES`, `TOTAL_IBS_VCREDPRESCONDSUS` |
| W03 | `gCBS/vDif`, `vDevTrib`, `vCredPres`, `vCredPresCondSus` (só `vCBS` existia) | não retorna | `TOTAL_CBS_VDIF`, `TOTAL_CBS_VDEVTRIB`, `TOTAL_CBS_VCREDPRES`, `TOTAL_CBS_VCREDPRESCONDSUS` |
| W03 | `gMono/vIBSMono`, `vCBSMono`, `vIBSMonoReten`, `vCBSMonoReten`, `vIBSMonoRet`, `vCBSMonoRet` | não retorna | `TOTAL_VIBSMONO`, `TOTAL_VCBSMONO`, `TOTAL_VIBSMONORETEN`, `TOTAL_VCBSMONORETEN`, `TOTAL_VIBSMONORET`, `TOTAL_VCBSMONORET` |
| W03 | `gEstornoCred/vIBSEstCred`, `vCBSEstCred` | não retorna | `TOTAL_VIBSESTCRED`, `TOTAL_VCBSESTCRED` |
| W03 | `vNFTot` (total da NF-e com IBS/CBS/IS) | não retorna | `TOTAL_VNFTOT` |

### 2.2 UF_DANFE_PRODUTOS

| Grupo da NT | Campo (tag, relativo a `det`) | Situação atual | Colunas novas |
|---|---|---|---|
| I (prod) | `tpCredPresIBSZFM`, `indBemMovelUsado` | não retorna | `PROD_TPCREDPRESIBSZFM`, `PROD_INDBEMMOVELUSADO` |
| UB01-UB11 | **Imposto Seletivo** (`imposto/IS`): `CSTIS`, `cClassTribIS`, `vBCIS`, `pIS`, `pISEspec`, `uTrib`, `qTrib`, `vIS` | grupo inteiro ausente | `IS_CST`, `IS_CCLASSTRIB`, `IS_VBC`, `IS_PIS`, `IS_PISESPEC`, `IS_UTRIB`, `IS_QTRIB`, `IS_VIS` |
| UB13 / UB14a | `IBSCBS/CST`, `indDoacao` | só `cClassTrib` era lido | `IBSCBS_CST`, `IBSCBS_INDDOACAO` |
| UB21-UB28 | `gIBSUF`: `gDif` (`pDif`, `vDif`), `gDevTrib` (`pDevTrib`, `vDevTrib`), `gRed` (`pRedAliq`, `pAliqEfet`) | não retorna | `IBSCBS_UF_PDIF`, `_VDIF`, `_PDEVTRIB`, `_VDEVTRIB`, `_PREDALIQ`, `_PALIQEFET` |
| UB40-UB47 | `gIBSMun`: mesmos subgrupos | não retorna | `IBSCBS_MUN_PDIF`, `_VDIF`, `_PDEVTRIB`, `_VDEVTRIB`, `_PREDALIQ`, `_PALIQEFET` |
| UB54a | `gIBSCBS/vIBS` | não retorna | `IBSCBS_VIBS` |
| UB59-UB66 | `gCBS`: `gDif`, `gDevTrib`, `gRed` | não retorna | `IBSCBS_CBS_PDIF`, `_VDIF`, `_PDEVTRIB`, `_VDEVTRIB`, `_PREDALIQ`, `_PALIQEFET` |
| UB66a-UB66e | `gALCZFMCBS` (ALC/ZFM): `tpALCZFMCBS`, `nProcSuframa`, `pAliqEfetRegCBS`, `vTribRegCBS` | não retorna | `IBSCBS_ALCZFM_*` (4 colunas) |
| UB68-UB72d | `gTribRegular` (8 campos) | não retorna | `IBSCBS_TRIBREG_*` (8 colunas) |
| UB82a-UB82g | `gTribCompraGov` (6 campos) | não retorna | `IBSCBS_COMPRAGOV_*` (6 colunas) |
| UB84-UB104 | **Monofasia** (`gIBSCBSMono`), layout v1.50: IBS e CBS, Ad Rem e Ad Valorem, cada um com `gMonoPadrao`, `gMonoReten`, `gMonoRet`, `gpBioDiferenca`, mais `vTotIBSMonoItem` e `vTotCBSMonoItem` | grupo inteiro ausente | `MONO_IBS_ADREM_*`, `MONO_IBS_ADVAL_*`, `MONO_CBS_ADREM_*`, `MONO_CBS_ADVAL_*`, `MONO_VTOTIBSMONOITEM`, `MONO_VTOTCBSMONOITEM` (41 colunas) |
| UB106-UB108 | `gTransfCred` (`vIBS`, `vCBS`) | não retorna | `TRANSFCRED_VIBS`, `TRANSFCRED_VCBS` |
| UB112-UB115 | `gAjusteCompet` (`competApur`, `vIBS`, `vCBS`) | não retorna | `AJUSTECOMPET_COMPETAPUR`, `_VIBS`, `_VCBS` |
| UB116-UB119 | `gEstornoCred` (`vIBSEstCred`, `vCBSEstCred`) | não retorna | `ESTORNOCRED_VIBSESTCRED`, `_VCBSESTCRED` |
| UB120-UB130 | `gCredPresOper`: `vBCCredPres`, `cCredPres`, `gIBSCredPres` e `gCBSCredPres` (`pCredPres`, `vCredPres`, `vCredPresCondSus`) | não retorna | `CREDPRESOPER_*` (8 colunas) |
| UB131-UB134 | `gCredPresIBSZFM` (`competApur`, `tpCredPresIBSZFM`, `vCredPresIBSZFM`) | não retorna | `CREDPRESZFM_COMPETAPUR`, `_TPCREDPRESIBSZFM`, `_VCREDPRESIBSZFM` |
| VB01 | `det/vItem` | não retorna | `DET_VITEM` |
| VC01-VC03 | `det/DFeReferenciado` (`chaveAcesso`, `nItem`) | não retorna | `DFEREF_CHAVEACESSO`, `DFEREF_NITEM` |

---

## 3. Erros encontrados nas colunas que já existiam

### 3.1 Caminhos errados (retornavam valor incorreto)

| Function | Coluna | Caminho atual | Problema | Correção |
|---|---|---|---|---|
| Cabeçalho | `CDV` | `ide/tpEmis` | devolvia o tipo de emissão no lugar do dígito verificador | `ide/cDV` |
| Produtos | `IBSCBS_VIBSMUN` | `imposto/IBSCBS//pIBSMun` | devolvia a **alíquota** do IBS municipal como se fosse o valor | `.../gIBSMun/vIBSMun` |

> **Impacto da correção:** o DANFE/relatórios que usavam `CDV` ou `IBSCBS_VIBSMUN` passam a mostrar valores diferentes dos atuais, e os novos é que estão certos.

### 3.2 Caminhos ambíguos com `//`

`imposto/IBSCBS//vCBS` casa com `gCBS/vCBS`, mas também com `gTransfCred/vCBS` e `gAjusteCompet/vCBS`. Em um item de transferência de crédito ou ajuste de competência, o valor desses grupos apareceria em `IBSCBS_VCBS`. O mesmo vale para os demais campos de `IBSCBS` lidos com `//`. Todos passaram a usar caminho completo (`imposto/IBSCBS/gIBSCBS/gCBS/vCBS`, etc.). Todos os campos novos também usam caminho completo.

### 3.3 Precisão das alíquotas

A NT define alíquotas com formato `3v2-4` (até 4 casas decimais). As colunas `IBSCBS_PIBSUF`, `IBSCBS_PIBSMUN` e `IBSCBS_PCBS` eram `DECIMAL(13,2)` e arredondavam para 2 casas (por exemplo, `0.1250` voltava como `0.13`). Passaram para `DECIMAL(13,4)`, assim como todas as alíquotas/percentuais novos.

---

## 4. Como o ajuste foi feito

1. **Mapeamento:** cada campo do leiaute da NT (grupos B, BB, BC, C, I, UB, VB, VC e W03) foi comparado com as colunas das duas functions.
2. **Padrão mantido:** o arquivo novo usa o mesmo `XMLTABLE` com `XMLNAMESPACES(DEFAULT 'http://www.portalfiscal.inf.br/nfe')` e `PASSING DADOSXML` das functions originais. Cada campo novo entrou em três lugares: `RETURNS TABLE`, lista do `SELECT` e `COLUMNS` do `XMLTABLE`.
3. **Convenção de nomes:** `<GRUPO>_<SUBGRUPO>_<TAG>` em maiúsculas, por exemplo `IBSCBS_UF_PDIF` = `imposto/IBSCBS/gIBSCBS/gIBSUF/gDif/pDif`.
4. **Tipos:**
   - valores monetários: `DECIMAL(13,2)`;
   - alíquotas e percentuais (`3v2-4`): `DECIMAL(13,4)`;
   - quantidades (`11v0-4`): `DECIMAL(15,4)`;
   - `CST` e `cClassTrib`: `VARCHAR`, para não perder zeros à esquerda (`000`, `010`);
   - `dPrevEntrega`: lido como texto e convertido para `DATE` no `SELECT`.
5. **Campos que se repetem no XML** (`refDFeAnt` 0-99 e `gPagAntecipado/refNFe` 1-99): `XMLTABLE` com coluna simples falharia com mais de uma ocorrência. Foram lidos com `LISTAGG(..., ',')` em subselect, o mesmo padrão que a function de produtos já usa para o `NVE`. Cada subselect filtra só por `AI_IDEMPRESA`/`AI_IDPLANILHA`.
6. **Grupos exclusivos do item:** `gIBSCBS`, `gIBSCBSMono`, `gTransfCred`, `gAjusteCompet`, `gEstornoCred`, `gCredPresOper` e `gCredPresIBSZFM` são alternativos dentro de `imposto/IBSCBS`. Cada item preenche só um deles, e as colunas dos outros voltam `NULL`.

---

## 5. Decisões e limites

- **Monofasia: só o layout vigente (v1.50).** A NT marca o layout anterior (`gIBSCBSMono/gMonoPadrao` direto, com `gMonoDif`, `pDifIBS` etc.) como "layout antigo". XMLs gravados com esse layout (NT v1.33 a v1.40) terão as colunas `MONO_*` em `NULL`. Se houver XMLs assim no banco e eles precisarem sair no DANFE, é preciso incluir as colunas do layout antigo.
- **Eventos (seção 8 da NT)**, **DANFE (seção 9)** e os grupos de banco de dados (3A e 11) não fazem parte do XML da NF-e lido por estas functions e ficaram fora.
- **Regras de validação (seção 7 da NT)** não foram implementadas: as functions só leem e devolvem o que está gravado no XML.
- **Sem mudança de regra de negócio:** os cálculos já existentes (`TOTAL_VIPI`, `TOTAL_VOUTRO`, `TOTAL_VFCPUFDEST`, `ENTREGA_XLOCAL`, `ICMS_XCST`) foram mantidos como estavam.

---

## 6. Validação na base TSTPONTO (DB2 11.5, 30/11/2026)

Validação **somente leitura**: nenhuma function foi criada ou alterada na base. O corpo das funções novas foi executado como SELECT avulso (parâmetros trocados por literais) e comparado com as functions atuais da base, nas notas (1, 135062879) e (1, 135063182).

| Ponto | Resultado |
|---|---|
| Functions novas executam sem erro (`XMLTABLE`, `LISTAGG`, `CAST AS DATE`) | **OK.** Cabeçalho: 111 → 143 colunas. Produtos: 70 → 181 colunas. Mesmo número de linhas da versão atual. |
| Colunas existentes continuam iguais | **OK**, exceto as diferenças esperadas: `CDV` e as alíquotas `IBSCBS_PIBSUF`/`IBSCBS_PCBS` (agora com 4 casas). |
| `CDV` | **Confirmado o erro.** Na nota 135063182 o XML tem `cDV=2` (igual ao último dígito da chave); a function atual devolvia 1 (o `tpEmis`). |
| `IBSCBS_VIBSMUN` | **Erro latente.** Em 14.103 itens amostrados `pIBSMun` e `vIBSMun` são sempre 0, então hoje a diferença não aparece. Aparece quando o IBS municipal for diferente de zero. |
| Caminhos `IBSCBS/gIBSCBS/...`, `gRed`, `gEstornoCred`, `CST`, `cClassTrib` | **Confirmados** nos XMLs reais (estrutura bate com o que a function lê). Estorno: 268 notas; redução de alíquota: 1.301 notas. |
| Totais `total/IBSCBSTot/gIBS`, `gCBS`, `gEstornoCred`, `vBCIBSCBS`, `vNFTot` | **Confirmados** nos XMLs reais. |
| `tpNFDebito` em `ide`, `vItem` e `DFeReferenciado` em `det` | **Confirmados** (nota 135062879 retornou `TPNFDEBITO=7`, `DET_VITEM` e `IBSCBS_CST` preenchidos). |
| Tag da Suframa do emitente (`ISUFEmit` x `ISUFemit` x `ISUF`) | **Não foi possível confirmar.** Nenhuma das 3 grafias existe nas 8.702 notas com IBS/CBS da base. A busca na internet confirma o campo C22 no grupo C, mas não traz o XSD. |
| `tpCredPresIBSZFM`, `indBemMovelUsado`, `cMunFGIBS`, `dPrevEntrega`, `tpNFCredito`, `indDoacao`, `gCompraGov`, `gPagAntecipado`, `gDif`, `gDevTrib`, `IS`, monofasia, `gTransfCred`, `gAjusteCompet`, `gCredPresOper`, `gCredPresIBSZFM`, `gTribRegular`, `gTribCompraGov`, `gALCZFMCBS` | **Sem ocorrência na base** (varredura completa nas notas com IBS/CBS). Os caminhos seguem a NT, mas **não puderam ser testados com dado real**. |

**Conclusão:** a parte que a base exercita (IBS/CBS regular, redução de alíquota, estorno, totais, débito, `DFeReferenciado`) está validada. Os grupos sem ocorrência estão corretos apenas conforme a NT e precisam de XML de homologação.

**Atenção à versão da NT:** a NT usada é a v1.50. A busca na internet mostra versões mais novas publicadas (v1.52 e v1.53, de outubro de 2026). Vale conferir se elas mudaram algum campo antes de publicar.

## 7. Pontos pendentes antes de publicar

1. **Nome da tag da Suframa do emitente.** O leiaute da NT escreve `ISUFEmit` e a regra de validação C22-10 escreve `emit/ISUFemit`. O arquivo lê as duas grafias e usa `COALESCE`. Confirme no XSD qual vale e remova a outra.
2. **Pai de `tpCredPresIBSZFM` e `indBemMovelUsado`.** Pela NT (grupo I, pai `I01`) são lidos em `det/prod/...`. Confirme no XSD.
3. **Testar com XMLs de homologação** dos cenários sem ocorrência na base: compra governamental, monofasia (Ad Rem e Ad Valorem), crédito presumido, transferência de crédito, ajuste de competência, ALC/ZFM, tributação regular, Imposto Seletivo e nota de crédito.

4. **Consumidores das functions** (relatório do DANFE e outras telas): se alguém usa `SELECT *` ou acessa por posição, confirmar que aceita colunas extras no final.
5. **Desempenho:** os dois `LISTAGG` do cabeçalho fazem uma leitura extra do XML cada. Se for relevante, avaliar mover para dentro do mesmo `XMLTABLE`.

### Fora do escopo, não alterado (para avaliação)

A function de produtos liga o `NVE` ao item por `cProd` (`ON(NVE.PROD_CPROD = PRODUTO.PROD_CPROD)`). Se a mesma nota tiver dois itens com o mesmo `cProd`, o `NVE` pode se misturar entre eles. O correto seria ligar por `nItem`. Mantive como estava para não misturar com este ticket.

---

## 8. Como publicar

1. Fazer backup da definição atual das duas functions (`UF'S NT.sql` já serve).
2. Executar `UF_DANFE_NT_IBS-CBS_ADEQUADO.sql` no banco. O arquivo tem as duas functions separadas por `GO` e usa `CREATE OR REPLACE`.
3. Testar com uma nota que tenha IBS/CBS e outra sem (os campos novos devem voltar `NULL`, sem erro).
