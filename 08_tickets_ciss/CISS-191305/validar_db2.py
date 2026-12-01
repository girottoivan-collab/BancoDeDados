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
    out['version']=query('select service_level from sysibmadm.env_inst_info')
    out['tables']=query("select tabschema,tabname,card,stats_time from syscat.tables where tabname in ('CONFERENCIA_VOLUME','CONFERENCIA_VOLUME_ITEM','CONFERENCIA_VOLUME_ITEM_DETALHE','RECEPCAO_MOVIMENTO_NOTA','RECEPCAO_MOVIMENTO_NOTA_VOLUME','RECEPCAO_MOVIMENTO_NOTA_VOLUME_ITEM','NOTA_PEDIDO_RECEBIMENTO')")
    ibm_db.exec_immediate(c,'set current schema DBA')
    out['indexes']=query("select i.tabschema,i.tabname,i.indname,i.uniquerule,c.colname,c.colseq from syscat.indexes i join syscat.indexcoluse c on c.indschema=i.indschema and c.indname=i.indname where i.tabschema='DBA' and i.tabname in ('CONFERENCIA_VOLUME','CONFERENCIA_VOLUME_ITEM','CONFERENCIA_VOLUME_ITEM_DETALHE','RECEPCAO_MOVIMENTO_NOTA','RECEPCAO_MOVIMENTO_NOTA_VOLUME','RECEPCAO_MOVIMENTO_NOTA_VOLUME_ITEM','NOTA_PEDIDO_RECEBIMENTO') order by i.tabname,i.indname,c.colseq")
    out['samples']=query('select r.IDRECEPCAOVOLUME,r.IDRECEPCAONOTA,r.CODIGOBARRAS,n.NUMNOTA,n.IDEMPRESA,n.DTHORAINCLUSAO from RECEPCAO_MOVIMENTO_NOTA_VOLUME r join RECEPCAO_MOVIMENTO_NOTA n on n.IDRECEPCAONOTA=r.IDRECEPCAONOTA order by n.DTHORAINCLUSAO desc fetch first 12 rows only with ur')
    out['explain_tables']=query("select tabschema,tabname from syscat.tables where tabname in ('EXPLAIN_INSTANCE','EXPLAIN_STATEMENT','EXPLAIN_OPERATOR')")
    if len(sys.argv)>2:
        import datetime
        out['benchmarks']=[]
        samples=out['samples']
        day=str(samples[0]['DTHORAINCLUSAO'])[:10]
        cases=[('volume_recente',samples[0],True),('volume_outra_nota',samples[-1],True),('dia_todas_empresas',samples[0],False)]
        if sys.argv[2]=='conferidas':
            samples=json.loads((ROOT/'diagnostico_db2.json').read_text(encoding='utf-8'))['volumes']
            day=str(samples[0]['DTHORAINCLUSAO'])[:10]
            cases=[('conferido_933379',samples[0],True),('conferido_933241',samples[1],True),('dia_13_todas_empresas',samples[0],False),('semana_todas_empresas',samples[0],False)]
        for name,sample,specific in cases:
            params={':RA_CODIGOBARRAS':"'"+sample['CODIGOBARRAS']+"'", ':RA_NUMNOTA':str(sample['NUMNOTA']) if specific else '0', ':RA_IDEMPRESA':str(sample['IDEMPRESA']) if specific else '0', ':RA_DTINICIO':"TIMESTAMP('"+day+" 00:00:00')", ':RA_DTFIM':"TIMESTAMP('"+day+" 23:59:59.999999')", ':RA_IDSTATUSNOTA':'999', ':RA_IDSTATUS':'999', ':RA_IDRECEPCAONOTA':str(sample['IDRECEPCAONOTA']), ':RA_IDRECEPCAOVOLUME':str(sample['IDRECEPCAOVOLUME'])}
            if name=='semana_todas_empresas':params[':RA_DTINICIO']="TIMESTAMP('2026-02-07 00:00:00')"
            for path in ROOT.glob('*_sql.txt'):
                if not specific and 'recepcao_volume_sql' != path.stem[2:]:
                    continue
                content=path.read_text(encoding='utf-8-sig')
                old,new=content.split('========== OLD SQL ==========')[1].split('========== CHANGED SQL ==========')
                results={}
                for label,sql in [('old',old),('new',new)]:
                    for key in sorted(params,key=len,reverse=True): sql=sql.replace(key,params[key])
                    sql=sql.strip()
                    entry={'case':name,'file':path.name,'version':label,'params':params,'times_s':[]}
                    try:
                        for turn in range(3):
                            t=time.perf_counter(); rows=query(sql); entry['times_s'].append(round(time.perf_counter()-t,6))
                            ibm_db.rollback(c)
                        entry['rows']=len(rows)
                        entry['median_s']=statistics.median(entry['times_s'])
                        results[label]=collections.Counter(json.dumps(r,default=str,sort_keys=True) for r in rows)
                        ibm_db.exec_immediate(c,'EXPLAIN PLAN FOR '+sql)
                        entry['plan']=query("select operator_type,total_cost,operator_id from DBA.EXPLAIN_OPERATOR where explain_time=(select max(explain_time) from DBA.EXPLAIN_OPERATOR where explain_requester=current user) and explain_requester=current user order by operator_id")
                        entry['objects']=query("select distinct object_schema,object_name,object_type from DBA.EXPLAIN_OBJECT where explain_time=(select max(explain_time) from DBA.EXPLAIN_OPERATOR where explain_requester=current user) and explain_requester=current user")
                        entry['streams']=query("select source_type,source_id,target_type,target_id,object_schema,object_name,stream_count from DBA.EXPLAIN_STREAM where explain_time=(select max(explain_time) from DBA.EXPLAIN_OPERATOR where explain_requester=current user) and explain_requester=current user")
                    except Exception as e: entry['error']=str(e)
                    finally: ibm_db.rollback(c)
                    out['benchmarks'].append(entry)
                    OUTPUT.write_text(json.dumps(out,default=str,indent=2),encoding='utf-8')
                    print(json.dumps({k:v for k,v in entry.items() if k not in ('plan','objects','params','streams')},default=str),flush=True)
                if len(results)==2:
                    out.setdefault('comparison',[]).append({'case':name,'file':path.name,'only_old':sum((results['old']-results['new']).values()),'only_new':sum((results['new']-results['old']).values())})
                    out['comparison'][-1]['examples_old']=[json.loads(x) for x in list((results['old']-results['new']).elements())[:5]]
                    out['comparison'][-1]['examples_new']=[json.loads(x) for x in list((results['new']-results['old']).elements())[:5]]
except Exception as e: out['error']=str(e)
finally:
    ibm_db.rollback(c)
    ibm_db.close(c)
    OUTPUT.write_text(json.dumps(out,default=str,indent=2),encoding='utf-8')
    print('Evidencias salvas em '+str(OUTPUT))

