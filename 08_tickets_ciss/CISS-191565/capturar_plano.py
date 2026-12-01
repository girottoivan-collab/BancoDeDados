import os,json,pathlib,time,re
os.add_dll_directory(r'C:\Program Files\IBM\SQLLIB\BIN')
import ibm_db
root=pathlib.Path(__file__).parent
c=ibm_db.connect('DATABASE=AGROM;HOSTNAME=10.250.7.3;PORT=50014;PROTOCOL=TCPIP;UID=dba;PWD='+os.environ['AGROM_PASSWORD']+';CONNECTTIMEOUT=15;','','')
ibm_db.autocommit(c,ibm_db.SQL_AUTOCOMMIT_OFF)
out={}
def rows(sql):
    s=ibm_db.exec_immediate(c,sql); result=[]
    while ibm_db.num_fields(s)>0:
        r=ibm_db.fetch_assoc(s)
        if r is False:break
        result.append(r)
    ibm_db.free_stmt(s)
    return result
def save(): (root/'plano_acesso.json').write_text(json.dumps(out,default=str,indent=2),encoding='utf-8')
try:
    rows('set current schema DBA')
    out['contexto']=rows('select current timestamp as captura,current schema as esquema,current query optimization as opt from sysibm.sysdummy1')
    out['explain_existente']=rows("select tabschema,tabname from syscat.tables where tabname='EXPLAIN_INSTANCE' and tabschema in ('DBA','SYSTOOLS')")
    if not out['explain_existente']:
        rows("call sysproc.sysinstallobjects('EXPLAIN','C',cast(null as varchar(128)),'DBA')")
        out['infraestrutura']='Tabelas EXPLAIN criadas nesta transacao; rollback ao final.'
    sql=(root/'consulta_original.sql').read_text(encoding='cp1252').strip().rstrip(';')
    sql=re.sub(r"\{d\s*'([^']+)'\s*\}",r"DATE('\1')",sql)
    t=time.perf_counter();rows('EXPLAIN PLAN SET QUERYNO=191565 FOR '+sql)
    out['compilacao_seconds']=time.perf_counter()-t
    for tab in ('EXPLAIN_STATEMENT','EXPLAIN_OPERATOR','EXPLAIN_STREAM','EXPLAIN_OBJECT','EXPLAIN_PREDICATE','EXPLAIN_ARGUMENT'):
        out[tab]=rows('select * from DBA.'+tab+" where explain_time=(select max(explain_time) from DBA.EXPLAIN_STATEMENT where queryno=191565 and explain_requester=current user)")
    save()
    print('Plano capturado',len(out['EXPLAIN_OPERATOR']),'operadores',flush=True)
    out['dependencias_rotina']=rows("select * from syscat.routinedep where routineschema='DBA' and specificname=(select specificname from syscat.routines where routineschema='DBA' and routinename='UF_BUSCACUSTOMEDIO')")
    save()
except Exception as e:
    out['erro']=str(e);save();raise
finally:
    ibm_db.rollback(c);ibm_db.close(c)
