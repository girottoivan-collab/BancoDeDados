# Revisão dos problemas: DANFE RTC (NT 2026.010) — causa por causa

**Escopo:** `d_danfe_xml_retrato_reforma.srd` e as UDFs `DBA.UF_DANFE_CABECALHO` e `DBA.UF_DANFE_PRODUTOS` (banco `NOPONTO`, leitura em 30/11/2026).
**Como ler:** cada ficha traz o problema, a **causa** (onde e o trecho de código), a prova, o efeito no DANFE, o requisito afetado e uma correção sugerida.
**Camada:** **SRD** é alteração no PowerBuilder. **UDF** é script de banco, que o Humano executa.
As correções sugeridas são ponto de partida para a revisão, não código validado. Os caminhos XML marcados com "conferir no MOC" precisam ser confirmados no leiaute RTC vigente.

## Índice por prioridade

| Ordem | Ficha | Camada | Severidade | Problema |
|---|---|---|---|---|
| 1 | [P01](#p01) | UDF | 🔴 crítico | Valor do IBS Município lê a alíquota |
| 2 | [P02](#p02) | UDF + SRD | 🔴 crítico | Alíquotas truncadas em 2 casas |
| 3 | [P03](#p03) | UDF + SRD | 🔴 crítico | Alíquota efetiva (`gRed/pAliqEfet`) ignorada |
| 4 | [P04](#p04) | SRD | 🔴 crítico | Imposto Seletivo fixo em "0,00" |
| 5 | [P05](#p05) | SRD | 🔴 crítico | DIFAL ligado ao campo errado |
| 6 | [P06](#p06) | SRD | 🔴 alto | Valor zero informado some do item |
| 7 | [P07](#p07) | UDF | 🔴 alto (pré-existente) | FCP UF destino recebe o FCP comum |
| 8 | [P08](#p08) | UDF | 🔴 alto (pré-existente) | IPI e Outras despesas recalculados pelo cadastro atual |
| 9 | [P09](#p09) | SRD | 🔴 médio | Informações complementares truncadas |
| 10 | [P10](#p10) | SRD | 🟠 médio | Tributos do item desalinhados entre colunas |
| 11 | [P11](#p11) | UDF + SRD | 🟠 lacuna | IS por item e total não implementados |
| 12 | [P12](#p12) | UDF + SRD | 🟠 lacuna | Totais monofásicos não implementados |
| 13 | [P13](#p13) | UDF + SRD | 🟠 lacuna | ICMS monofásico não implementado |
| 14 | [P14](#p14) | SRD | 🟠 lacuna | Contingência não sinalizada |
| 15 | [P15](#p15) | — | 🟠 lacuna | Paisagem, `d_Adanfe` e personalizados fora do pacote |
| 16 | [P16](#p16) | — | 🟡 a decidir | CRT impresso só como número |
| 17 | [P17](#p17) | UDF + SRD | 🟡 a decidir | CST de IBS/CBS não exibido |
| 18 | [P18](#p18) | código PB | 🟡 a verificar | Supressão de canhoto e fatura |
| 19 | [P19](#p19) | UDF | ⚪ nit | `CDV` lê `tpEmis` |

---

<a id="p01"></a>
## P01 — Valor do IBS Município lê a alíquota 🔴

- **Camada:** UDF `DBA.UF_DANFE_PRODUTOS`
- **Causa:** a coluna de **valor** aponta para o caminho XML da **alíquota**:
  ```sql
  IBSCBS_PIBSMUN      DECIMAL(13,2)   PATH 'imposto/IBSCBS//pIBSMun',
  IBSCBS_VIBSMUN      DECIMAL(13,2)   PATH 'imposto/IBSCBS//pIBSMun',   -- ← deveria ser vIBSMun
  ```
  É um erro de copiar e colar da linha anterior.
- **Prova:** fonte da UDF em `SYSCAT.ROUTINES.TEXT`. Nas 3 notas RTC da base (empresa 38), `pIBSMun` = 0,0000 e `vIBSMun` = 0,00. Como os dois são zero, o resultado sai igual por coincidência, e é por isso que o defeito ainda não apareceu.
- **Efeito:** quando houver alíquota municipal diferente de zero, a coluna "VALOR DOS TRIBUTOS" do item vai mostrar, por exemplo, "IBS MUN.: 0,10" (a alíquota) no lugar do valor em reais.
- **Requisito:** 2.4 (valor IBS Município, UB54) e 2.7 (fidelidade ao XML).
- **Correção sugerida:**
  ```sql
  IBSCBS_VIBSMUN      DECIMAL(13,2)   PATH 'imposto/IBSCBS/gIBSCBS/gIBSMun/vIBSMun',
  ```

<a id="p02"></a>
## P02 — Alíquotas truncadas em 2 casas 🔴

- **Camada:** UDF `UF_DANFE_PRODUTOS` (origem) e SRD (formatação)
- **Causa 1 (UDF):** as alíquotas são convertidas para `DECIMAL(13,2)` no `XMLTABLE`:
  ```sql
  IBSCBS_PIBSUF   DECIMAL(13,2) PATH 'imposto/IBSCBS//pIBSUF',
  IBSCBS_PIBSMUN  DECIMAL(13,2) PATH 'imposto/IBSCBS//pIBSMun',
  IBSCBS_PCBS     DECIMAL(13,2) PATH 'imposto/IBSCBS//pCBS',
  ```
- **Causa 2 (SRD):** a formatação também usa 2 casas: `VARCHAR_FORMAT(PRODUTOS.IBSCBS_PCBS, '990.00')` ([linhas 274–291](d_danfe_xml_retrato_reforma.srd:274)).
- **Prova (teste no DB2 desta base):**

  | XML | `DECIMAL(13,2)` |
  |---|---|
  | 0.1250 | **0,12** |
  | 17.7550 | **17,75** |
  | 0.0050 | **0,00** |

  O DB2 **trunca**, não arredonda.
- **Efeito:** a alíquota impressa difere da que está no XML. Uma alíquota menor que 0,01 vira 0,00 e depois é escondida pelo filtro de [P06](#p06).
- **Requisito:** 2.4, 2.5 ("não recalcular") e 2.8 ("acomodar a precisão necessária").
- **Correção sugerida:** na UDF, usar `DECIMAL(7,4)` (as alíquotas RTC têm até 4 casas; conferir no MOC). No SRD, usar o formato `'990.0000'`, ou outro que não perca casas.

<a id="p03"></a>
## P03 — Alíquota efetiva (`gRed/pAliqEfet`) ignorada 🔴

- **Camada:** UDF `UF_DANFE_PRODUTOS` e SRD
- **Causa:** a UDF não lê nenhum `gRed`. Ela expõe só a alíquota nominal (`pIBSUF`, `pIBSMun`, `pCBS`), e o SRD imprime essa coluna sem nenhuma regra.
- **Prova:** fonte da UDF, onde não existe nenhum caminho com `gRed` ou `pAliqEfet`. Na base não há nota com `gRed`, então não há como testar com dados.
- **Efeito:** em item com redução (inclusive compra governamental), o DANFE mostra a alíquota nominal no lugar da efetiva.
- **Requisito:** 2.5 (aplicar por tributo e por item, e preservar a efetiva igual a zero).
- **Correção sugerida:**
  - UDF: novas colunas, uma por tributo (conferir no MOC):
    ```sql
    IBSCBS_PALIQEFETUF   DECIMAL(7,4) PATH 'imposto/IBSCBS/gIBSCBS/gIBSUF/gRed/pAliqEfet',
    IBSCBS_PALIQEFETMUN  DECIMAL(7,4) PATH 'imposto/IBSCBS/gIBSCBS/gIBSMun/gRed/pAliqEfet',
    IBSCBS_PALIQEFETCBS  DECIMAL(7,4) PATH 'imposto/IBSCBS/gIBSCBS/gCBS/gRed/pAliqEfet',
    ```
  - SRD: decidir pela **existência do grupo** `gRed`, e não pelo valor. `COALESCE(efetiva, nominal)` não serve, porque a efetiva pode ser zero. Ou a UDF expõe um indicador de presença do `gRed`, ou faz a escolha ela mesma com `CASE WHEN <existe gRed>`.

<a id="p04"></a>
## P04 — Imposto Seletivo fixo em "0,00" 🔴

- **Camada:** SRD
- **Causa:** o lugar do valor é um **objeto `text`**, e não uma coluna:
  ```
  text(band=header.3 text="VALOR DO IMPOSTO SELETIVO" name=t_36 x=2555 y=1268)
  text(band=header.3 text="0,00"                       name=t_17 x=2560 y=1308)   ← literal
  ```
  [linha 493](d_danfe_xml_retrato_reforma.srd:493). Provavelmente é um marcador de protótipo que ficou no layout.
- **Prova:** o SRD não tem coluna `total_vis`, e a UDF de cabeçalho também não expõe o IS (ver [P11](#p11)).
- **Efeito:** **toda** nota impressa (RTC, histórica ou com IS de verdade) mostra "0,00".
- **Requisito:** 2.2 (vIS W33), 2.6 ("não criar valores") e 2.7 (nota histórica sem conteúdo).
- **Correção sugerida:** remover `t_17` e incluir uma coluna `total_vis`, que depende de [P11](#p11). Enquanto o IS não existir, deixar o campo **vazio**.

<a id="p05"></a>
## P05 — DIFAL ligado ao campo errado 🔴

- **Camada:** SRD
- **Causa:** o rótulo e a coluna logo abaixo dele não correspondem:
  ```
  text  t_28  "VALOR DO DIFAL NA UF DE DESTINO"  x=1714 y=1104
  column total_vfcpstret                          x=1719 y=1144   ← FCP retido anteriormente por ST
  ```
  [linhas 475 e 480](d_danfe_xml_retrato_reforma.srd:475). A coluna correta, `total_vicmsufdest` (`ICMSTot/vICMSUFDest`), é lida no SQL do SRD, mas **nenhum objeto a exibe**.
- **Prova:** inventário dos objetos do SRD. Na base, `TOTAL_VICMSUFDEST` volta NULL e `TOTAL_VFCPSTRET` volta 0,00 nas notas testadas. O campo imprimiria "0,00" quando o certo é vazio.
- **Efeito:** o valor de DIFAL impresso é, na verdade, o FCP-ST retido anteriormente.
- **Requisito:** 2.6 (DIFAL na UF de destino "quando a informação existir no XML").
- **Correção sugerida:** trocar a coluna sob `t_28` para `total_vicmsufdest`. Conferir se `vFCPSTRet` precisa de um campo próprio no modelo da NT.

<a id="p06"></a>
## P06 — Valor zero informado some do item 🔴

- **Camada:** SRD (SQL do `retrieve`)
- **Causa:** todos os blocos de base, alíquota e valor por item usam `> 0` como condição de exibição:
  ```sql
  WHEN PRODUTOS.IBSCBS_PIBSMUN IS NOT NULL AND PRODUTOS.IBSCBS_PIBSMUN > 0 THEN 'IBS MUN.: ' || ...
  ```
  [linhas 252–319](d_danfe_xml_retrato_reforma.srd:252). Vale também para ICMS e IPI.
- **Prova real:** as 3 notas RTC trazem `pIBSMun` = 0,0000 e `vIBSMun` = 0,00 **informados no XML**, e o DANFE não imprime "IBS MUN." no item.
- **Efeito:** o DANFE não diferencia "zero informado" de "não informado". A alíquota efetiva zero desaparece.
- **Requisito:** 2.5 ("preservar a alíquota efetiva igual a zero") e 2.6 ("não considerar valor zero como ausência").
- **Correção sugerida:** para os campos RTC, trocar `IS NOT NULL AND x > 0` por `IS NOT NULL`. Para ICMS e IPI, avaliar à parte, porque mudar ali altera o comportamento das notas atuais.

<a id="p07"></a>
## P07 — FCP UF destino recebe o FCP comum 🔴 (pré-existente)

- **Camada:** UDF `UF_DANFE_CABECALHO`
- **Causa:**
  ```sql
  CASE WHEN COALESCE(CABECALHO.TOTAL_VFCPUFDEST, 0.00) = 0.00 THEN
      CABECALHO.TOTAL_VFCP
  ELSE
      CABECALHO.TOTAL_VFCPUFDEST
  END AS TOTAL_VFCPUFDEST,
  ```
- **Efeito:** em nota com `vFCP` > 0 e sem FCP de destino, o mesmo valor aparece em "VALOR DO FCP" **e** em "VALOR DO FCP NA UF DE DESTINO".
- **Requisito:** 2.6 ("preenchimento quando a informação existir no XML") e 2.7.
- **Correção sugerida:** devolver `CABECALHO.TOTAL_VFCPUFDEST` puro. Antes, confirmar se algum outro DataWindow depende desse comportamento (essa UDF é compartilhada).

<a id="p08"></a>
## P08 — IPI e Outras despesas recalculados pelo cadastro atual 🔴 (pré-existente)

- **Camada:** UDF `UF_DANFE_CABECALHO`
- **Causa:** `vIPIDevol` é somado ao IPI ou a Outras despesas conforme a configuração **atual** da empresa (`CONFIG_SAIDA.DESTACAIPIDEVOLUCAO`, `ATIVIDADE.FLAGCALCULARIPISAIDA`, `CONFIG_SAIDA.FLAGUTILIZAIPISAIDA`):
  ```sql
  (CABECALHO.TOTAL_VIPI + CASE WHEN DESTACAIPIDEVOLUCAO = 'P' OR (... = 'T' AND ... = 'T') THEN TOTAL_VIPIDEVOL ELSE 0 END) AS TOTAL_VIPI,
  (CABECALHO.TOTAL_VOUTRO + CASE WHEN DESTACAIPIDEVOLUCAO <> 'D' OR (...) THEN 0 ELSE TOTAL_VIPIDEVOL END) AS TOTAL_VOUTRO,
  ```
- **Efeito:** reimprimir a mesma nota depois de uma mudança de configuração altera os totais impressos.
- **Requisito:** 2.7 ("não substituir por dados atuais de cadastro ou cálculos posteriores").
- **Correção sugerida:** é decisão de negócio, porque a regra existe por algum motivo (destaque de IPI na devolução, conforme o Manual do DANFE). Avaliar com a área fiscal se o destaque deve seguir o XML (`vIPIDevol` em campo próprio) em vez da configuração.

<a id="p09"></a>
## P09 — Informações complementares truncadas 🔴

- **Camada:** SRD
- **Causa:** o compute `cpt_inf_cpl` corta o texto ([linha 541](d_danfe_xml_retrato_reforma.srd:541)):
  ```
  mid(infadic_infcpl,1,500)          -- a coluna tem 5000
  mid(infadic_infadfisco,1,300)      -- a coluna tem 2000
  ```
- **Efeito:** o texto além de 500 (ou 300) caracteres é perdido, sem continuação em outra folha.
- **Requisito:** 2.8 ("evitar omissão", "informações adicionais extensas").
- **Correção sugerida:** retirar o `mid` e tratar a continuação conforme o Manual do DANFE (quadro de continuação nas folhas seguintes).

<a id="p10"></a>
## P10 — Tributos do item desalinhados entre colunas 🟠

- **Camada:** SRD (SQL)
- **Causa:** cada coluna monta as linhas numa ordem diferente:

  | Coluna | Ordem das linhas |
  |---|---|
  | `PROD_BC` | ICMS, IBS/CBS, IPI |
  | `PROD_ALIQ` | ICMS, CBS, IBS UF, IPI, IBS MUN |
  | `PROD_VLRTRIB` | ICMS, CBS, IBS UF, IPI, IBS MUN |

  Além disso, como cada linha só aparece quando o valor é maior que zero ([P06](#p06)), o número de linhas varia de coluna para coluna.
- **Efeito:** a base de um tributo não fica na mesma altura da alíquota e do valor correspondentes. A associação fica dependendo só do rótulo.
- **Requisito:** 2.4 ("identificar cada base, alíquota e valor pelo respectivo tributo") e 2.8 ("preservar a associação").
- **Correção sugerida:** uma ordem fixa, igual nas três colunas (ex.: ICMS, IPI, IBS UF, IBS Mun, CBS, IS), com a mesma regra de exibição por tributo. A base IBS/CBS se repete nas linhas de IBS UF, IBS Mun e CBS, ou se adota o arranjo do modelo de referência da NT.

<a id="p11"></a>
## P11 — IS por item e total não implementados 🟠

- **Camada:** UDF (nos dois arquivos) e SRD
- **Causa:** nenhuma UDF lê o grupo `IS`. Não existem as colunas `vBCIS` (UB05), `pIS` (UB06), `vIS` (UB11) nem o total `vIS` (W33).
- **Correção sugerida (conferir os caminhos no MOC):**
  - Produtos: `IS_VBCIS PATH 'imposto/IS/vBCIS'`, `IS_PIS PATH 'imposto/IS/pIS'`, `IS_VIS PATH 'imposto/IS/vIS'`
  - Cabeçalho: `TOTAL_VIS PATH 'total/ISTot/vIS'`
  - SRD: novas linhas "IS" em Bases, Alíquotas e Valores, e a coluna `total_vis` (resolve [P04](#p04)).

<a id="p12"></a>
## P12 — Totais monofásicos não implementados 🟠

- **Camada:** UDF de cabeçalho e SRD
- **Causa:** não existem `vIBSMono` (W58), `vCBSMono` (W59), `vIBSMonoReten` (W59a) nem `vCBSMonoReten` (W59b), nem a regra de exibição condicionada ao grupo de monofasia.
- **Correção sugerida:** ler de `total/IBSCBSTot/gMono/...` (conferir no MOC). No SRD, exibir só quando o grupo existir (2.6).

<a id="p13"></a>
## P13 — ICMS monofásico não implementado 🟠

- **Camada:** UDF de cabeçalho e SRD
- **Causa:** a UDF não lê as bases quantitativas nem os valores de ICMS monofásico e por retenção (`ICMSTot/qBCMono`, `vICMSMono`, `qBCMonoReten`, `vICMSMonoReten` etc.).
- **Requisito:** 2.6 (bases como quantidade e valores conforme o XML).

<a id="p14"></a>
## P14 — Contingência não sinalizada 🟠

- **Camada:** SRD
- **Causa:** `tpemis` é retornado, mas nenhum objeto o usa. O `t_60` trata só homologação e "não autorizada".
- **Efeito:** um DANFE em FS-DA, EPEC ou SVC sai sem a identificação de contingência.
- **Requisito:** 2.8 ("preservar as informações de autorização e contingência"). Antes, confirmar se a contingência é tratada em outro DataWindow ou em `n_impressao_danfe`.

<a id="p15"></a>
## P15 — Paisagem, `d_Adanfe` e personalizados fora do pacote 🟠

- **Causa:** só o retrato foi entregue. `d_Adanfe_xml_retrato`, `d_composite_danfe_xml_paisagem`, os compostos e o `Layout.dwSyntax` não fazem parte do pacote analisado.
- **Requisito:** 2.1 (as duas orientações e os modelos personalizados).

<a id="p16"></a>
## P16 — CRT impresso só como número 🟡

- **Causa:** `emit_crt` usa `format="[general]"` ([linha 393](d_danfe_xml_retrato_reforma.srd:393)). A origem está correta: vem do XML (`emit/CRT`).
- **Decisão:** o modelo da NT pede só o código ou também a descrição (1 – Simples Nacional, 2 – SN excesso, 3 – Regime Normal, 4 – MEI)?

<a id="p17"></a>
## P17 — CST de IBS/CBS não exibido 🟡

- **Causa:** a coluna "CST / CFOP" usa só `ICMS_XCST`, e a UDF não expõe `imposto/IBSCBS/CST`. Nas notas RTC da base, o CST IBS/CBS = `000`.
- **Decisão:** o modelo da NT exibe o CST de IBS/CBS no item? A tabela 2.4 da HU não o lista, mas a HU fala em "preservar zeros à esquerda de CST".

<a id="p18"></a>
## P18 — Supressão de canhoto e fatura 🟡

- **Causa:** no SRD, o canhoto (visível na página 1) e o quadro "FATURA / DUPLICATAS" não têm regra de supressão nem de reaproveitamento de espaço.
- **Verificar:** se `n_impressao_danfe` ou o `Layout.dwSyntax` fazem isso em tempo de execução (2.6).

<a id="p19"></a>
## P19 — `CDV` lê `tpEmis` ⚪

- **Camada:** UDF `UF_DANFE_CABECALHO`
- **Causa:** `CDV INTEGER PATH 'ide/tpEmis'`; deveria ser `ide/cDV`.
- **Efeito:** nenhum no DANFE atual, porque o campo não é impresso. Corrigir junto com a próxima alteração da UDF.

---

### Limites desta revisão

- A análise do SRD foi estática: nada foi impresso nem pré-visualizado.
- A base tem só 3 notas RTC, sem `gRed`, IS, monofasia ou contingência. P03, P11, P12, P13 e P14 não foram testados com dados.
- Os padrões da casa (servidor `padroes-cisspoder`) **não foram conferidos**, porque o servidor estava fora do ar nesta sessão.
