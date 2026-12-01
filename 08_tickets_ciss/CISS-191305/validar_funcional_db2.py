import os, sys, json, time, pathlib, statistics, collections
os.add_dll_directory(r'C:\Program Files\IBM\SQLLIB\BIN')
import ibm_db
ROOT = pathlib.Path(__file__).parent
OUTPUT = ROOT / ('evidencias_conferidas.json' if len(sys.argv)>2 and sys.argv[2]=='conferidas' else 'evidencias_db2.json')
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
    out['cabecalhos']=query("select cv.IDCONFERENCIAVOLUME,cv.CODBARVOLUME,cv.IDEMPRESA,cv.IDUSUARIO,cv.DTHORAALTERACAO,(select count(*) from CONFERENCIA_VOLUME_ITEM ci where ci.IDCONFERENCIAVOLUME=cv.IDCONFERENCIAVOLUME) ITENS from CONFERENCIA_VOLUME cv where cv.IDCONFERENCIAVOLUME in (900960,900959) with ur")
    out['status']=[]
    text=(ROOT/'d_status_recepcao_volume_sql.txt').read_text(encoding='utf-8-sig')
    old,new=text.split('========== OLD SQL ==========')[1].split('========== CHANGED SQL ==========')
    ids=query('select IDRECEPCAOVOLUME from RECEPCAO_MOVIMENTO_NOTA_VOLUME where IDRECEPCAONOTA=54598 with ur')
    volumes=','.join(str(x['IDRECEPCAOVOLUME']) for x in ids)
    for label,sql in [('old',old),('new',new)]:
        sql=sql.replace(':RA_IDRECEPCAONOTA','54598').replace(':RA_IDRECEPCAOVOLUME',volumes).rsplit('HAVING',1)[0].strip()
        t=time.perf_counter();rows=query(sql)
        out['status'].append({'version':label,'seconds':time.perf_counter()-t,'rows':rows})
        ibm_db.rollback(c)
    out['candidatos']=query("select r.IDRECEPCAOVOLUME,cv.IDCONFERENCIAVOLUME,cv.IDEMPRESA,cv.CODBARVOLUME,case when substr(cv.CODBARVOLUME,1,22)=substr(r.CODIGOBARRAS,1,22) then 1 else 0 end EXATA,(select count(*) from CONFERENCIA_VOLUME_ITEM ci where ci.IDCONFERENCIAVOLUME=cv.IDCONFERENCIAVOLUME) ITENS from RECEPCAO_MOVIMENTO_NOTA_VOLUME r join CONFERENCIA_VOLUME cv on substr(cv.CODBARVOLUME,1,21)=substr(r.CODIGOBARRAS,1,21) where r.IDRECEPCAOVOLUME in (933379,933241) with ur")
except Exception as e:out['error']=str(e)
finally:
    ibm_db.rollback(c);ibm_db.close(c)
    (ROOT/'validacao_funcional_db2.json').write_text(json.dumps(out,default=str,indent=2),encoding='utf-8')
    print('cabecalhos',out.get('cabecalhos'));print('candidatos',out.get('candidatos'));print('error',out.get('error'))
    for s in out.get('status',[]):
        print(s['version'],s['seconds'],len(s['rows']),collections.Counter((x['IDSTATUS'],x['NOVOIDSTATUS']) for x in s['rows']))
