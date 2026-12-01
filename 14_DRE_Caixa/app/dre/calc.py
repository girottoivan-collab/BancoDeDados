"""Motor de calculo da DRE em arvore. Puro (sem acesso a banco), facil de testar.

Modelo (derivado de DRE_GRUPO / DRE_ESTRUTURA / DRE_ESTRUTURA_COMPOSICAO):
  * Linha T (totalizador): valor = soma/desconto (S/D) dos grupos A ou T listados na composicao.
  * Linha A (agrupador):   valor = soma dos lancamentos cujo IDDREGRUPO e o do grupo.
  * Posicao: cada linha A fica logo abaixo da linha T que a antecede na sequencia da DRE.
  * Subcontas: sob cada agrupador, as contas da composicao (sinteticas) abrem pela hierarquia do
    plano de contas (prefixo do codigo) ate a conta analitica.
"""
from collections import defaultdict
from decimal import Decimal

ZERO = Decimal("0")
SEM_CONTA = 0


def _add(vec, per, val):
    vec[per] = vec.get(per, ZERO) + val


def _plus(a, b, sign=1):
    out = dict(a)
    for per, v in b.items():
        out[per] = out.get(per, ZERO) + (v if sign > 0 else -v)
    return out


def _nonzero(vec):
    return any(v != 0 for v in vec.values())


def _num(vec, periodos):
    vals = {p: float(vec.get(p, ZERO)) for p in periodos}
    return vals, float(sum(vec.get(p, ZERO) for p in periodos))


class Dre:
    def __init__(self, estrutura, grupos, composicao, plano, fatos, periodos):
        """
        estrutura : [{idestrutura, iddregrupo, numsequenciagrupo}]
        grupos    : {iddregrupo: {descricao, tipoagrupador}}
        composicao: [{tipocomposicao, idestrutura, idctacontabil, iddregrupo, tipovalorgrupo}]
        plano     : {idctacontabil: {descricao, classificacao}}
        fatos     : iteravel de (iddregrupo|None, idctacontabil|None, periodo, valor)
        periodos  : lista ordenada de chaves de periodo
        """
        self.periodos = list(periodos)
        self.grupos = grupos
        self.plano = plano
        self.estrutura = sorted(estrutura, key=lambda e: e["numsequenciagrupo"])
        self.est_por_grupo = {e["iddregrupo"]: e for e in self.estrutura}
        self.comp_por_est = defaultdict(list)
        for c in composicao:
            self.comp_por_est[c["idestrutura"]].append(c)

        self.folha = defaultdict(dict)                       # grupo -> vec
        self.conta = defaultdict(lambda: defaultdict(dict))  # grupo -> conta -> vec
        for g, conta, per, val in fatos:
            val = Decimal(val)
            if g is not None and g not in self.est_por_grupo:
                g = None
            _add(self.folha[g], per, val)
            _add(self.conta[g][SEM_CONTA if conta is None else conta], per, val)

        self._memo = {}

    # ---- valores ---------------------------------------------------------
    def valor_grupo(self, g, _stack=()):
        if g in self._memo:
            return self._memo[g]
        if g in _stack:
            raise ValueError("Ciclo na composicao da DRE no grupo %s" % g)
        est = self.est_por_grupo.get(g)
        comps = self.comp_por_est.get(est["idestrutura"], []) if est else []
        vec = {}
        tem_conta = not comps or any(c["tipocomposicao"] == "C" for c in comps)
        if tem_conta:
            vec = dict(self.folha.get(g, {}))
        for c in comps:
            if c["tipocomposicao"] == "A" and c["iddregrupo"] is not None:
                sinal = 1 if (c["tipovalorgrupo"] or "S") == "S" else -1
                vec = _plus(vec, self.valor_grupo(c["iddregrupo"], _stack + (g,)), sinal)
        self._memo[g] = vec
        return vec

    def formula(self, g):
        est = self.est_por_grupo[g]
        partes = []
        for c in self.comp_por_est.get(est["idestrutura"], []):
            if c["tipocomposicao"] == "A" and c["iddregrupo"] is not None:
                sinal = "+" if (c["tipovalorgrupo"] or "S") == "S" else "-"
                partes.append("%s %s" % (sinal, self.grupos[c["iddregrupo"]]["descricao"].title()))
        return " ".join(partes).lstrip("+ ").strip() if partes else ""

    # ---- arvore de contas -----------------------------------------------
    def _raizes(self, g):
        est = self.est_por_grupo.get(g)
        if not est:
            return []
        return sorted({c["idctacontabil"] for c in self.comp_por_est.get(est["idestrutura"], [])
                       if c["tipocomposicao"] == "C" and c["idctacontabil"] is not None})

    def _cadeia(self, conta, raizes):
        """Caminho raiz -> conta pelo prefixo do codigo, usando as contas existentes no plano."""
        s = str(conta)
        cands = [r for r in raizes if s.startswith(str(r))]
        raiz = max(cands, key=lambda r: len(str(r))) if cands else conta
        sr = str(raiz)
        meio = sorted((a for a in self.plano if len(str(a)) > len(sr) and len(str(a)) < len(s) and s.startswith(str(a))),
                      key=lambda a: len(str(a)))
        cadeia = [raiz] + meio
        if conta != raiz:
            cadeia.append(conta)
        return cadeia

    def _nome_conta(self, c):
        if c == SEM_CONTA:
            return {"codigo": "", "descricao": "SEM CONTRAPARTIDA NO TITULO"}
        p = self.plano.get(c)
        return {"codigo": (p or {}).get("classificacao") or str(c),
                "descricao": (p or {}).get("descricao") or "Conta %s" % c}

    def _arvore_contas(self, g, prefixo):
        raizes = self._raizes(g)
        nos = {}          # conta -> {vec, filhos(set)}
        topo = []
        for conta, vec in self.conta.get(g, {}).items():
            cadeia = [conta] if conta == SEM_CONTA else self._cadeia(conta, raizes)
            for i, c in enumerate(cadeia):
                no = nos.setdefault(c, {"vec": {}, "filhos": []})
                for per, v in vec.items():
                    _add(no["vec"], per, v)
                if i == 0:
                    if c not in topo:
                        topo.append(c)
                else:
                    pai = nos[cadeia[i - 1]]
                    if c not in pai["filhos"]:
                        pai["filhos"].append(c)

        def montar(c):
            no = nos[c]
            valores, total = _num(no["vec"], self.periodos)
            info = self._nome_conta(c)
            return {
                "id": "%s.c%s" % (prefixo, c), "tipo": "conta", "grupo": g, "conta": c if c != SEM_CONTA else None,
                "codigo": info["codigo"], "descricao": info["descricao"], "valores": valores, "total": total,
                "children": [montar(f) for f in sorted(no["filhos"]) if _nonzero(nos[f]["vec"])],
            }
        return [montar(c) for c in sorted(topo) if _nonzero(nos[c]["vec"])]

    # ---- montagem final --------------------------------------------------
    def _linha(self, g, tipo, filhos):
        valores, total = _num(self.valor_grupo(g), self.periodos)
        info = self.grupos[g]
        return {
            "id": "g%s" % g, "tipo": tipo, "grupo": g, "descricao": info["descricao"],
            "formula": self.formula(g) if tipo == "total" else "",
            "valores": valores, "total": total, "children": filhos,
        }

    def montar(self):
        linhas = []
        atual = None
        for est in self.estrutura:
            g = est["iddregrupo"]
            info = self.grupos.get(g)
            if not info:
                continue
            if info["tipoagrupador"] == "T" or atual is None:
                atual = self._linha(g, "total" if info["tipoagrupador"] == "T" else "grupo", [])
                linhas.append(atual)
            else:
                atual["children"].append(self._linha(g, "grupo", self._arvore_contas(g, "g%s" % g)))
            if info["tipoagrupador"] != "T" and atual["grupo"] == g:
                atual["children"] = self._arvore_contas(g, "g%s" % g)

        if _nonzero(self.folha.get(None, {})):
            valores, total = _num(self.folha[None], self.periodos)
            linhas.append({
                "id": "gnc", "tipo": "naoclassificado", "grupo": None,
                "descricao": "NAO CLASSIFICADO (SEM GRUPO NA DRE)", "formula": "",
                "valores": valores, "total": total, "children": self._arvore_contas(None, "gnc"),
            })
        return linhas
