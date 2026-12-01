import json,pathlib
root=pathlib.Path(__file__).parent
p=json.loads((root/'plano_acesso.json').read_text(encoding='utf-8'))
ops={o['OPERATOR_ID']:o for o in p['EXPLAIN_OPERATOR'] if o['EXPLAIN_LEVEL']=='P'}
streams=[s for s in p['EXPLAIN_STREAM'] if s['EXPLAIN_LEVEL']=='P']
lines=['PLANO ESTIMADO — AGROM — CISS-191565','Captura: '+str(p['contexto'][0]),'Custos cumulativos em timerons; cardinalidades estimadas.','Os ramos internos da funcao podem ser condicionais. Nao somar custos cumulativos.','']
def walk(i,depth=0,path=()):
    if i in path:return
    o=ops[i]
    output=[str(s['STREAM_COUNT']) for s in streams if s['SOURCE_TYPE']=='O' and s['SOURCE_ID']==i]
    lines.append('  '*depth+f"[{i}] {o['OPERATOR_TYPE'].strip()} custo={o['TOTAL_COST']} linhas_saida={','.join(output) or '-'}")
    for s in streams:
        if s['TARGET_ID']!=i:continue
        if s['SOURCE_TYPE']=='O' and s['SOURCE_ID'] in ops:walk(s['SOURCE_ID'],depth+1,path+(i,))
        elif s['SOURCE_TYPE']=='D':lines.append('  '*(depth+1)+f"OBJETO {s['OBJECT_SCHEMA'].strip()}.{s['OBJECT_NAME'].strip()} cardinalidade_catalogo={s['STREAM_COUNT']}")
walk(1)
lines.extend(['','PREDICADOS'])
for r in p['EXPLAIN_PREDICATE']:lines.append(f"[{r['OPERATOR_ID']}] {r['PREDICATE_TEXT']}")
lines.extend(['','ARGUMENTOS'])
for r in p['EXPLAIN_ARGUMENT']:lines.append(f"[{r['OPERATOR_ID']}] {r['ARGUMENT_TYPE']} = {r['ARGUMENT_VALUE']}")
(root/'plano_acesso_formatado.txt').write_text('\n'.join(lines),encoding='utf-8')
print('Plano formatado:',len(ops),'operadores')
