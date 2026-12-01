import os, json, pathlib, time
os.add_dll_directory(r'C:\Program Files\IBM\SQLLIB\BIN')
import ibm_db
root = pathlib.Path(__file__).parent
c = ibm_db.connect('DATABASE=AGROM;HOSTNAME=10.250.7.3;PORT=50014;PROTOCOL=TCPIP;UID=dba;PWD='+os.environ['AGROM_PASSWORD']+';CONNECTTIMEOUT=15;', '', '')
ibm_db.autocommit(c, ibm_db.SQL_AUTOCOMMIT_OFF)
out = {}
def q(name, sql):
    t=time.perf_counter()
    try:
        s=ibm_db.prepare(c,sql)
        ibm_db.set_option(s,{ibm_db.SQL_ATTR_QUERY_TIMEOUT:45},0)
        ibm_db.execute(s)
        rows=[]
        while True:
            r=ibm_db.fetch_assoc(s)
            if r is False: break
            rows.append(r)
        ibm_db.free_stmt(s)
        out[name]=rows
    except Exception as e: out[name]={'error':str(e)}
    out[name+'_seconds']=round(time.perf_counter()-t,3)
    (root/'evidencias.json').write_text(json.dumps(out,default=str,indent=2),encoding='utf-8')
    print(name, len(out[name]),flush=True)
try:
    ibm_db.exec_immediate(c,'set current schema DBA')
    q('version','select service_level from sysibmadm.env_inst_info')
    tables="'ESTOQUE_SINTETICO','ESTOQUE_CADASTRO_LOCAL','PRODUTO_GRADE','NOTAS_REMESSA_VFUTURA','NOTAS_VFUTURA','NOTAS_DEVOLUCAO','NOTAS','NOTAS_ENTRADA_SAIDA','CONFIG_ENTIDADE','CONFIG_ATRIBUTO_VALORES','PRODUTO_CUSTO','MOVIMENTO_CUSTO'"
    q('tables',f"select tabschema,tabname,card,npages,stats_time from syscat.tables where tabschema='DBA' and tabname in ({tables})")
    q('indexes',f"select i.tabname,i.indname,i.uniquerule,i.nleaf,i.fullkeycard,c.colname,c.colseq,c.colorder from syscat.indexes i join syscat.indexcoluse c on c.indschema=i.indschema and c.indname=i.indname where i.tabschema='DBA' and i.tabname in ({tables}) order by i.tabname,i.indname,c.colseq")
    q('routines',"select routineschema,routinename,specificname,language,deterministic,external_action,text from syscat.routines where routinename='UF_BUSCACUSTOMEDIO'")
    q('views',"select viewschema,viewname,text from syscat.views where viewname='PRODUTOS_VIEW'")
    q('config',"select * from DBA.CONFIG_ENTIDADE where entidade='SPE' and chave1=6 and chave2=1 with ur")
    q('cache',"select num_executions,total_act_time,total_cpu_time,rows_read,rows_returned,lock_wait_time,pool_read_time,total_sorts,sort_overflows,stmt_text from table(mon_get_pkg_cache_stmt('D',null,null,-2)) t where stmt_text like '%TIPOPROPRIEDADE%' and stmt_text like '%UF_BUSCACUSTOMEDIO%' and stmt_text not like '%mon_get_pkg_cache_stmt%' order by total_act_time desc fetch first 5 rows only")
    q('explain_tables',"select tabschema,tabname from syscat.tables where tabname in ('EXPLAIN_OPERATOR','EXPLAIN_STATEMENT','EXPLAIN_STREAM')")
finally:
    ibm_db.rollback(c)
    ibm_db.close(c)
