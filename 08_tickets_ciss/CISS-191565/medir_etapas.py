import pathlib
root=pathlib.Path(__file__).parent
source=(root/'diagnostico.py').read_text(encoding='utf-8')
exec(source.split('\ntry:\n')[0].replace("'evidencias.json'","'etapas.json'"))
try:
    ibm_db.exec_immediate(c,'set current schema DBA')
    q('config_fiscal','select * from DBA.CONFIG_ESCRITURACAO_FISCAL where idempresa=1 with ur')
    q('replicado',"select DBA.UF_GET_CUSTO_REPLICADO(1,DATE('2026-09-30')) as replicado from sysibm.sysdummy1")
    q('custo_empresa',"select tabname,card,stats_time from syscat.tables where tabschema='DBA' and tabname='CUSTO_MEDIO_EMPRESA'")
    q('rotina_replicado',"select text from syscat.routines where routineschema='DBA' and routinename='UF_GET_CUSTO_REPLICADO'")
    sql=(root/'consulta_original.sql').read_text(encoding='cp1252')
    # Extract the original stock subquery without changing its predicates.
    start=sql.index('SELECT\nES.IDEMPRESA') if 'SELECT\nES.IDEMPRESA' in sql else -1
    end=sql.index(') AS ESTOQUE\nWHERE',start)
    stock=sql[start:end].replace("{d '2026-09-30' }","DATE('2026-09-30')")
    q('saldo_atual',"with s as ("+stock+") select count(*) as locais, count(distinct idsubproduto) as subprodutos from s where linha=1 and qtdatualestoque between 0.001 and 999999999.999")
    q('amostra_custos',"with s as ("+stock+"), k as (select distinct idempresaproprietaria,idproduto,idsubproduto from s where linha=1 and qtdatualestoque between 0.001 and 999999999.999 fetch first 30 rows only) select k.*, DBA.UF_BUSCACUSTOMEDIO(idempresaproprietaria,idproduto,idsubproduto,0,DATE('2026-09-30')) as custo from k")
    q('config_duplicada',"select idempresa,idatributo,count(*) n from DBA.CONFIG_ATRIBUTO_VALORES where idatributo in (91,134) group by idempresa,idatributo having count(*)>1 with ur")
    q('indices_cme',"select i.indname,c.colname,c.colseq,c.colorder from syscat.indexes i join syscat.indexcoluse c on i.indschema=c.indschema and i.indname=c.indname where i.tabschema='DBA' and i.tabname='CUSTO_MEDIO_EMPRESA' order by i.indname,c.colseq")
finally:
    ibm_db.rollback(c)
    ibm_db.close(c)
