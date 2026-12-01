# Obrigatoriedade dos campos da NT 2025.002-RTC v1.50 na UF do DANFE

Data da análise: 30/11/2026. Fonte: `NT_2025.002_v1.50_RTC_NF-e_IBS_CBS_IS.pdf` (cronograma, seção 7 de regras de validação).

## 1. Resposta

**Não.** A NT já está em produção (v1.50: 03/11/2026), mas ela não exige todos os campos que foram incluídos na versão completa das functions. O leiaute (schema) aceita todos, e a NT não obriga o emitente a preencher boa parte deles.

| Situação na NT | Quando vale | Efeito na UF |
|---|---|---|
| **IBS/CBS por item e totais** (emitente CRT 3 - Regime Normal) | Produção desde **03/08/2026** (RV UB12-10) | Obrigatório agora |
| Grupos exigidos por indicador do `cClassTrib`/CST ou pela finalidade da nota (diferimento, redução, tributação regular, transferência de crédito, ajuste de competência, estorno, crédito presumido ZFM, débito/crédito, `DFeReferenciado`) | Em produção, só nas operações que o indicador exige | Obrigatório agora (nesses cenários) |
| **Imposto Seletivo (IS)** | Regras UB01 a UB11 e W31: "Implementação Futura" | Futuro |
| **Monofasia** (`gIBSCBSMono`) | Exigência em produção a partir de **04/01/2027** (UB14-50). Em 2026 só existe Ad Valorem; Ad Rem de CBS a partir de 2027 e de IBS a partir de 2029 (UB85a-10) | Futuro |
| **Simples Nacional, Simples excesso e MEI (CRT 1, 2, 4)** | Exigência a partir de **04/01/2027** (UB12-10, obs. 3) | Futuro |
| `vItem` (VB01) e `vNFTot` (W60) | Regras VB01-05/10/20 e W60-05/10: "Implementação Futura" | Futuro |
| Campos facultativos (0-1) sem regra que exija a presença | Sem data | Futuro |

> Critério usado para a nova versão: **entra** o campo cuja presença é exigida por uma regra de validação já em produção, mesmo que só em certos cenários (por exemplo, quando o `cClassTrib` exige diferimento). **Fica de fora** o campo cuja regra é "Implementação Futura", que vale só a partir de 2027, ou que o emitente informa por escolha, sem regra que obrigue.

## 2. Arquivos

| Arquivo | Conteúdo |
|---|---|
| `UF_DANFE_NT_IBS-CBS_ADEQUADO.sql` | **Mantido.** Versão completa: todos os campos da NT (+32 no cabeçalho, +111 em produtos). Para uso futuro. |
| `UF_DANFE_NT_IBS-CBS_OBRIGATORIOS.sql` | **Novo.** Só os campos exigidos agora (+16 no cabeçalho, +34 em produtos). |

A versão nova contém as mesmas correções da completa (`CDV`, `IBSCBS_VIBSMUN`, caminhos completos no lugar de `//`, alíquotas com `DECIMAL(13,4)`). Ela foi executada como SELECT avulso na base TSTPONTO (somente leitura) e rodou sem erro, com 127 colunas no cabeçalho e 104 em produtos.

## 3. O que ficou na versão nova (exigido agora)

### Cabeçalho (+16 colunas)

| Coluna | Tag | Por quê |
|---|---|---|
| `TPNFDEBITO`, `TPNFCREDITO` | `ide/tpNFDebito`, `ide/tpNFCredito` | B25.1-20 e B25.2-20: obrigatórios quando a finalidade é nota de débito (6) ou de crédito (5) |
| `TOTAL_VBCIBSCBS` | `IBSCBSTot/vBCIBSCBS` | W53-10: o grupo de totais é obrigatório quando algum item tem IBS/CBS |
| `TOTAL_IBSUF_VDIF`, `_VDEVTRIB` | `gIBS/gIBSUF/vDif`, `vDevTrib` | Elementos 1-1 do grupo de totais |
| `TOTAL_IBSMUN_VDIF`, `_VDEVTRIB` | `gIBS/gIBSMun/vDif`, `vDevTrib` | idem |
| `TOTAL_VIBS`, `TOTAL_IBS_VCREDPRES`, `TOTAL_IBS_VCREDPRESCONDSUS` | `gIBS/vIBS`, `vCredPres`, `vCredPresCondSus` | idem |
| `TOTAL_CBS_VDIF`, `_VDEVTRIB`, `_VCREDPRES`, `_VCREDPRESCONDSUS` | `gCBS/...` | idem |
| `TOTAL_VIBSESTCRED`, `TOTAL_VCBSESTCRED` | `gEstornoCred/vIBSEstCred`, `vCBSEstCred` | Estorno de crédito (W59f/g), exigido quando o `cClassTrib` obriga o grupo no item |

### Produtos (+34 colunas)

| Grupo | Colunas | Por quê |
|---|---|---|
| `IBSCBS/CST` | `IBSCBS_CST` | UB13: o CST é obrigatório quando há IBS/CBS |
| `gIBSUF` e `gIBSMun`: diferimento e redução | `IBSCBS_UF_PDIF`, `_VDIF`, `_PREDALIQ`, `_PALIQEFET` e os mesmos 4 com `IBSCBS_MUN_` | Obrigatórios quando o indicador do `cClassTrib` exige diferimento (`ind_gDif=1`) ou redução (`ind_gRed=1`) |
| `gCBS`: diferimento e redução | `IBSCBS_CBS_PDIF`, `_VDIF`, `_PREDALIQ`, `_PALIQEFET` | idem |
| `gIBSCBS/vIBS` | `IBSCBS_VIBS` | Elemento 1-1 do grupo `gIBSCBS` |
| `gTribRegular` | `IBSCBS_TRIBREG_*` (8 colunas) | UB68-10: obrigatório quando `ind_gTribRegular=1` |
| `gTransfCred` | `TRANSFCRED_VIBS`, `_VCBS` | Obrigatório quando `ind_gTransfCred=1` |
| `gAjusteCompet` | `AJUSTECOMPET_COMPETAPUR`, `_VIBS`, `_VCBS` | UB112-20: obrigatório quando o CST obriga o grupo |
| `gEstornoCred` | `ESTORNOCRED_VIBSESTCRED`, `_VCBSESTCRED` | UB116-20: obrigatório quando o `cClassTrib` obriga o grupo |
| `gCredPresIBSZFM` | `CREDPRESZFM_COMPETAPUR`, `_TPCREDPRESIBSZFM`, `_VCREDPRESIBSZFM` | UB131-50: obrigatório na nota de crédito tipo 02 (apropriação de crédito presumido na ZFM) |
| `DFeReferenciado` | `DFEREF_CHAVEACESSO`, `DFEREF_NITEM` | VC02-10 e VC02-14: obrigatório na devolução e no débito tipo 03 (devolução, desde 01/09/2026) |

Já existiam e continuam: `IBSCBS_cClassTrib`, `IBSCBS_VBC`, `IBSCBS_PIBSUF`, `IBSCBS_VIBSUF`, `IBSCBS_PIBSMUN`, `IBSCBS_VIBSMUN`, `IBSCBS_PCBS`, `IBSCBS_VCBS`, `TOTAL_VCBS`, `TOTAL_VIBSUF`, `TOTAL_VIBSMUN`.

## 4. O que ficou para versão futura (só na versão completa)

### Cabeçalho (16 colunas)

| Coluna(s) | Motivo |
|---|---|
| `TOTAL_VIS` | Imposto Seletivo: implementação futura |
| `TOTAL_VIBSMONO`, `TOTAL_VCBSMONO`, `TOTAL_VIBSMONORETEN`, `TOTAL_VCBSMONORETEN`, `TOTAL_VIBSMONORET`, `TOTAL_VCBSMONORET` | Monofasia: exigência em produção a partir de 04/01/2027 |
| `TOTAL_VNFTOT` | W60-05 e W60-10: implementação futura |
| `DPREVENTREGA` | Facultativo na NF-e (a regra B10a-10 só trata NFC-e) |
| `CMUNFGIBS` | Só é exigido na NFC-e (B25b-70) |
| `COMPRAGOV_TPENTEGOV`, `_PREDUTOR`, `_TPOPERGOV`, `_REFDFEANT` | `gCompraGov` é informado por escolha do emitente; nenhuma regra obriga sua presença |
| `PAGANTECIPADO_REFNFE` | Facultativo; a regra 11BC01-30 é implementação futura |
| `EMIT_ISUFEMIT` | Só é exigido junto de `gALCZFMCBS` (UB66a-10), que é facultativo |

### Produtos (77 colunas)

| Coluna(s) | Motivo |
|---|---|
| `IS_*` (8) | Imposto Seletivo: implementação futura |
| `MONO_*` (41), incluindo `MONO_VTOTIBSMONOITEM` e `MONO_VTOTCBSMONOITEM` | Monofasia: a partir de 04/01/2027 |
| `DET_VITEM` | VB01-05/10/20: implementação futura |
| `PROD_TPCREDPRESIBSZFM` | I05k-30: exigência só no Amazonas e marcada como implementação futura |
| `PROD_INDBEMMOVELUSADO`, `IBSCBS_INDDOACAO` | Facultativos, sem regra que exija |
| `IBSCBS_*_PDEVTRIB`, `_VDEVTRIB` (6) | `gDevTrib` (cashback) só tem regra de "informado indevidamente"; é facultativo |
| `IBSCBS_ALCZFM_*` (4) | `gALCZFMCBS` (ALC/ZFM) é facultativo |
| `IBSCBS_COMPRAGOV_*` (6) | Depende de `gCompraGov`, facultativo |
| `CREDPRESOPER_*` (8) | A NT diz que `gCredPresOper` "permite, mas não exige" (UB120) |

## 5. Pontos de atenção

1. **A classificação é interpretação das regras de validação**, não texto literal da NT. A NT não traz uma lista de "campos obrigatórios". Se alguma UF/cliente quiser antecipar um grupo (por exemplo `gCompraGov` em venda a órgão público), basta usar as colunas da versão completa.
2. **Notas sem ocorrência na base.** Na TSTPONTO, só `gRed`, `gEstornoCred` e `tpNFDebito` aparecem nos XMLs. Os demais grupos da versão nova (diferimento, tributação regular, transferência de crédito, ajuste de competência, crédito presumido ZFM) seguem a NT, mas não foram testados com dado real.
3. **Datas mudam.** O prazo de 04/01/2027 (monofasia, Simples/MEI) e as regras marcadas como "implementação futura" podem ser antecipados por NT nova. A busca na internet mostrou NT v1.52 e v1.53 (outubro de 2026) que não foram analisadas.
4. **Emitentes CRT 1, 2 e 4** só passam a ser obrigados a partir de 04/01/2027, mas as colunas da versão nova já retornam os dados se esses emitentes informarem IBS/CBS antes.
