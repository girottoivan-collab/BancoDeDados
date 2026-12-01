import os, sys, json, time, pathlib, statistics, collections
os.add_dll_directory(r'C:\Program Files\IBM\SQLLIB\BIN')
import ibm_db
ROOT = pathlib.Path(__file__).parent
c = ibm_db.connect('DATABASE=NEGRAOH;HOSTNAME=HOMOLOGACAOFERRAGENSNEGRAODB.DATACISS.COM.BR;PORT=49480;PROTOCOL=TCPIP;UID=dba;PWD='+sys.argv[1]+';CONNECTTIMEOUT=15;', '', '')
ibm_db.autocommit(c, ibm_db.SQL_AUTOCOMMIT_OFF)
def query(sql):
    s=ibm_db.prepare(c,sql)
    ibm_db.set_option(s,{ibm_db.SQL_ATTR_QUERY_TIMEOUT:60},0)
    ibm_db.execute(s)
    rows=[]
    while True:
        r=ibm_db.fetch_assoc(s)
        if r is False: break
        rows.append(r)
    ibm_db.free_stmt(s)
    return rows
out={}
try:
    ibm_db.exec_immediate(c,'set current schema DBA')
    out['conferencias_recentes']=query("select IDCONFERENCIAVOLUME,CODBARVOLUME,IDEMPRESA,DTHORAALTERACAO from CONFERENCIA_VOLUME cv where exists (select 1 from CONFERENCIA_VOLUME_ITEM ci where ci.IDCONFERENCIAVOLUME=cv.IDCONFERENCIAVOLUME) order by DTHORAALTERACAO desc fetch first 20 rows only with ur")
    out['volumes']=[]
    for cv in out['conferencias_recentes']:
        prefix=cv['CODBARVOLUME'][:21].replace("'","''")
        rs=query("select r.IDRECEPCAOVOLUME,r.IDRECEPCAONOTA,r.CODIGOBARRAS,n.NUMNOTA,n.IDEMPRESA,n.DTHORAINCLUSAO from RECEPCAO_MOVIMENTO_NOTA_VOLUME r join RECEPCAO_MOVIMENTO_NOTA n on n.IDRECEPCAONOTA=r.IDRECEPCAONOTA where r.CODIGOBARRAS like '"+prefix+"%' with ur")
        out['volumes'].extend(rs)
        if len(out['volumes'])>=5:break
    out['columns']=query("select tabname,colname,typename from syscat.columns where tabschema='DBA' and tabname in ('EXPLAIN_STREAM','EXPLAIN_PREDICATE') order by tabname,colno")
except Exception as e:out['error']=str(e)
finally:
    ibm_db.rollback(c);ibm_db.close(c)
    (ROOT/'diagnostico_itens_db2.json').write_text(json.dumps(out,default=str,indent=2),encoding='utf-8')
    print(json.dumps(out.get('volumes',out),default=str,indent=2))
