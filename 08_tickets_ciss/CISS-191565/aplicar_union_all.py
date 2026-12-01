import pathlib
root=pathlib.Path(__file__).parent
raw=(root/'consulta_original.sql').read_bytes()
sql=raw.decode('cp1252').replace('\r\n','\n')
start=sql.index('SELECT\nES.IDEMPRESA,')
end=sql.index(') AS ESTOQUE\nWHERE',start)
block=sql[start:end].rstrip()
old='(ES.IDEMPRESA IN (1)\n    OR ECL.IDEMPRESAPROPRIETARIA IN(1))'
assert block.count(old)==1
first=block.replace(old,'ES.IDEMPRESA IN (1)')
second=block.replace(old,'(ECL.IDEMPRESAPROPRIETARIA IN (1)\n    AND (ES.IDEMPRESA NOT IN (1) OR ES.IDEMPRESA IS NULL))')
replacement='-- Ramo 1: estoque fisico da empresa selecionada.\n'+first+'\nUNION ALL\n-- Ramo 2: estoque proprio em outras empresas, sem repetir o ramo 1.\n'+second+'\n'
candidate=sql[:start]+replacement+sql[end:]
assert candidate[:start]==sql[:start] and candidate.endswith(sql[end:])
(root/'consulta_otimizada_union_all.sql').write_bytes(candidate.replace('\n','\r\n').encode('cp1252'))
print('Candidata criada; original preservada; alteracao restrita ao bloco ESTOQUE.')
