"""Valida memorias aritmeticas; nao conecta nem modifica banco."""
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path
import json

ROOT = Path(__file__).resolve().parent
D = lambda value: Decimal(str(value).replace(',', '.'))
def scale(value):
    return value.quantize(Decimal('0.000001'), rounding=ROUND_HALF_UP)

evidence = json.loads((ROOT / 'evidencias_detalhes.json').read_text(encoding='utf-8'))
stock = {row['IDSUBPRODUTO']: row for row in evidence['sintetico_alvos']['rows']}
balance = stock[551]
balance_cost = (D(balance['VALSALDOINICIAL']) + D(balance['VALENTRAESTOQUE']) + D(balance['VALAJUSTEBALANCO'])) / (D(balance['QTDENTRAESTOQUE']) + D(balance['QTDAJUSTEBALANCO']))
cases = [
    ('183168_valor_e_quantidade_banco', balance_cost, D('31.158856')),
    ('183922_codigo_local_omite_bonus', (D(5)*D(20)+D(4)*D('12.5'))/D(9), D('16.666667')),
    ('183922_quantidade_bonus_incluida', (D(8)*D(20)+D(4)*D('12.5'))/D(12), D('17.500000')),
    ('186827_base_fisica_relato', (D(5)*D(15)+D(10)*D(18))/D(15), D('17.000000')),
    ('186827_base_inicial_normalizada', (D(10)*D(15)+D(10)*D(18))/D(20), D('16.500000')),
    # Inicio -15; primeira compra 10 a 15 ainda deixa estoque fisico negativo.
    ('186827_primeira_compra_ainda_negativa_base_custo', (D(10)*D(15)+D(10)*D(18))/D(20), D('16.500000')),
    ('186827_normalizar_acumulado_nao_resolve', D(18), D('18.000000')),
]
results = []
for name, calculated, expected in cases:
    actual = scale(calculated)
    assert actual == expected, (name, actual, expected)
    results.append({'caso': name, 'obtido': str(actual), 'esperado': str(expected), 'ok': True})

calls = {row['IDPLANILHA']: row for row in evidence['calculadora_atual']['rows']}
assert D(calls[7399222]['CMCCALCULADO']) == D(22)
assert D(calls[7399418]['CMCCALCULADO']) == D('17.5')
assert D(calls[7399732]['CMCCALCULADO']) == D('16.5')
assert D(calls[7399732]['MEMORIA'].split('SLDINI: ')[1].split('-')[0]) == D(0)
output = {'escopo': 'Aritmetica local e conferencia da fotografia de SELECTs; sem homologacao de DDL', 'casos': results, 'fotografia_banco_conferida': True}
(ROOT / 'resultado_memorias.json').write_text(json.dumps(output, ensure_ascii=False, indent=2), encoding='utf-8')
print(f'{len(results)} memorias aritmeticas e fotografia do banco conferidas.')
