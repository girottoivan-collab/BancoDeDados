import os,pathlib,json,time,re,collections,hashlib
os.add_dll_directory(r'C:\Program Files\IBM\SQLLIB\BIN')
import ibm_db
root=pathlib.Path(__file__).parent
c=ibm_db.connect('DATABASE=AGROM;HOSTNAME=10.250.7.3;PORT=50014;PROTOCOL=TCPIP;UID=dba;PWD='+os.environ['AGROM_PASSWORD']+';CONNECTTIMEOUT=15;','','')
ibm_db.autocommit(c,ibm_db.SQL_AUTOCOMMIT_OFF)
out={}; results={}
def q(sql):
    s=ibm_db.prepare(c,sql)
    ibm_db.set_option(s,{ibm_db.SQL_ATTR_QUERY_TIMEOUT:180},0)
    ibm_db.execute(s);rs=[]
    while ibm_db.num_fields(s)>0:
        r=ibm_db.fetch_assoc(s)
        if r is False:break
        rs.append(r)
    ibm_db.free_stmt(s);return rs
def save(): (root/'validacao_union_all.json').write_text(json.dumps(out,default=str,indent=2),encoding='utf-8')
try:
    q('set current schema DBA')
    out['contexto']=q('select current timestamp captura,current isolation isolamento from sysibm.sysdummy1')
    for label,file in [('original','consulta_original.sql'),('union_all','consulta_otimizada_union_all.sql')]:
        sql=(root/file).read_text(encoding='cp1252').strip().rstrip(';')
        sql=re.sub(r"\{d\s*'([^']+)'\s*\}",r"DATE('\1')",sql)
        q('EXPLAIN PLAN SET QUERYNO=191566 FOR '+sql)
        plan={}
        for tab in ('EXPLAIN_STATEMENT','EXPLAIN_OPERATOR','EXPLAIN_STREAM','EXPLAIN_OBJECT','EXPLAIN_PREDICATE','EXPLAIN_ARGUMENT'):
            plan[tab]=q('select * from DBA.'+tab+" where explain_time=(select max(explain_time) from DBA.EXPLAIN_STATEMENT where queryno=191566 and explain_requester=current user)")
        (root/('plano_'+label+'_comparacao.json')).write_text(json.dumps(plan,default=str,indent=2),encoding='utf-8')
        out[label]={'custo_total':next(o['TOTAL_COST'] for o in plan['EXPLAIN_OPERATOR'] if o['OPERATOR_ID']==1 and o['EXPLAIN_LEVEL']=='P')};save()
        start=sql.index('SELECT\nES.IDEMPRESA,') if label=='original' else sql.index('-- Ramo 1:')
        end=sql.index(') AS ESTOQUE\nWHERE',start)
        stock=sql[start:end]
        # Only the changed stock stage is executed, without fiscal cost calls.
        t=time.perf_counter()
        rs=q('select * from ('+stock+') s where linha=1 and qtdatualestoque between 0.001 and 999999999.999')
        out[label].update(seconds=time.perf_counter()-t,linhas=len(rs))
        results[label]=collections.Counter(json.dumps(r,default=str,sort_keys=True) for r in rs)
        save();print(label,out[label],flush=True)
    out['comparacao_multiconjunto']={'somente_original':sum((results['original']-results['union_all']).values()),'somente_union_all':sum((results['union_all']-results['original']).values())}
    out['limite']='Comparacao da etapa alterada em execucoes sequenciais sob isolamento da sessao; sem snapshot imutavel e sem execucao integral do relatorio. Empates de data podem tornar ROW_NUMBER nao deterministico.'
    save()
except Exception as e:
    out['erro']=str(e);save();raise
finally:
    ibm_db.rollback(c);ibm_db.close(c)
