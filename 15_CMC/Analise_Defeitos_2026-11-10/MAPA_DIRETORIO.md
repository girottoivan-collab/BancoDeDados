# Mapa - análise CMC de 10/11/2026

- `PARECER_CMC.md`: parecer dos três defeitos, causas, diferenças de versão, propostas e critérios de aceitação.
- `CONSULTAS_VALIDACAO.sql`: SELECTs usados na confirmação e reprodução dos cenários, sem conexão ou credenciais.
- `evidencias_banco.json`: primeira coleta, com SQLs, fontes e registros do FERRARI.
- `evidencias_detalhes.json`: segunda coleta, com memórias retornadas pela função, configuração e COIs.
- `validar_memorias.py`: verificação local dos cálculos documentados, sem acesso ao banco.
- `resultado_memorias.json`: resultado das verificações aritméticas.
- `fontes_banco/`: rotinas e triggers exportadas do catálogo, sem alterações.

As evidências são fotografias de leitura com `WITH UR`, não um backup transacional.

## Inventario validado em 2026-12-01

Arquivos versionados ou preparados para versionamento; arquivos locais ignorados nao sao listados.

### Arquivos

- `CONSULTAS_VALIDACAO.sql`
- `PARECER_CMC.md`
- `evidencias_banco.json`
- `evidencias_detalhes.json`
- `resultado_memorias.json`
- `validar_memorias.py`

### Subdiretorios

- `fontes_banco`
