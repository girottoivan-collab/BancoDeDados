import pathlib,json
root=pathlib.Path(__file__).parent
source=(root/'diagnostico.py').read_text(encoding='utf-8')
exec(source.split('\ntry:\n')[0].replace("'evidencias.json'","'custos_isolados.json'"))
try:
    ibm_db.exec_immediate(c,'set current schema DBA')
    rows=json.loads((root/'etapas.json').read_text(encoding='utf-8'))['amostra_custos']
    keys=','.join('('+','.join(str(r[k]) for k in ('IDEMPRESAPROPRIETARIA','IDPRODUTO','IDSUBPRODUTO'))+')' for r in rows)
    for i in range(2):
        q('custos_'+str(i+1),"with k(e,p,s) as (values "+keys+") select e,p,s, DBA.UF_BUSCACUSTOMEDIO(e,p,s,0,DATE('2026-09-30')) custo from k")
finally:
    ibm_db.rollback(c)
    ibm_db.close(c)
