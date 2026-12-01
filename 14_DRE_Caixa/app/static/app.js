"use strict";
(function () {
  const $ = (id) => document.getElementById(id);
  const money = new Intl.NumberFormat("pt-BR", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const pct = new Intl.NumberFormat("pt-BR", { minimumFractionDigits: 1, maximumFractionDigits: 1 });
  const MESES = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"];
  const PAGE = 200;

  const state = { data: null, aberto: new Set(), filtros: null, lanc: null };

  function el(tag, attrs, ...children) {
    const e = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs || {})) {
      if (v === null || v === undefined || v === false) continue;
      if (k === "class") e.className = v;
      else if (k.startsWith("on")) e.addEventListener(k.slice(2), v);
      else e.setAttribute(k, v === true ? "" : v);
    }
    for (const c of children.flat()) if (c !== null && c !== undefined) e.append(c.nodeType ? c : document.createTextNode(String(c)));
    return e;
  }

  async function api(path, params, opts) {
    const qs = new URLSearchParams();
    for (const [k, v] of Object.entries(params || {})) if (v !== null && v !== undefined && v !== "") qs.set(k, v);
    const r = await fetch("/api/" + path + (qs.toString() ? "?" + qs : ""), opts);
    if (!r.ok) {
      let msg = r.statusText;
      try { const j = await r.json(); msg = j.detail || msg; } catch (_) { /* ignora */ }
      throw new Error(msg);
    }
    return r.json();
  }

  const fmt = (v) => (Math.abs(v) < 0.005 ? "–" : money.format(v));
  const cls = (v) => (Math.abs(v) < 0.005 ? "zero" : v < 0 ? "neg" : "");
  const dataBR = (iso) => (iso ? iso.split("-").reverse().join("/") : "");

  function rotulo(p, visao) {
    if (visao === "total") return "Período";
    if (visao === "diaria") return p.slice(8, 10) + "/" + p.slice(5, 7);
    return MESES[parseInt(p.slice(5, 7), 10) - 1] + "/" + p.slice(2, 4);
  }

  // ---------------------------------------------------------------- filtros
  function filtrosAtuais() {
    const emps = [...document.querySelectorAll("#f-empresas input:checked")].map((i) => i.value);
    return { inicio: $("f-inicio").value, fim: $("f-fim").value, visao: $("f-visao").value, empresas: emps.join(",") };
  }

  async function iniciar() {
    try {
      const [f, st] = await Promise.all([api("filtros"), api("etl/status")]);
      state.filtros = f;
      const box = $("f-empresas");
      f.empresas.forEach((e) => box.append(el("label", {}, el("input", { type: "checkbox", value: e.idempresa, checked: true }), e.nome || "Empresa " + e.idempresa)));
      const fimIso = f.dados_ate || new Date().toISOString().slice(0, 10);
      $("f-fim").value = fimIso;
      $("f-inicio").value = fimIso.slice(0, 8) + "01";
      const ult = (st.execucoes || []).find((x) => x.status === "ok");
      const baseTxt = "Base: " + f.base.nome + " · ";
      $("subtitulo").textContent = f.dados_ate
        ? baseTxt + "dados de " + dataBR(f.dados_de) + " até " + dataBR(f.dados_ate) + (ult ? " · última carga " + new Date(ult.fim_em).toLocaleString("pt-BR") : "")
        : baseTxt + "nenhum dado carregado. Execute uma carga em Administração.";
      await carregar();
    } catch (e) { erro(e); }
  }

  function erro(e) {
    const a = $("aviso");
    a.hidden = false;
    a.textContent = "Erro: " + e.message;
  }

  // ---------------------------------------------------------------- DRE
  async function carregar() {
    const p = filtrosAtuais();
    if (!p.empresas) { erro(new Error("Selecione ao menos uma empresa.")); return; }
    $("aviso").hidden = true;
    $("rodape").textContent = "Carregando…";
    try {
      state.data = await api("dre", p);
      state.aberto = new Set();
      marcarTotaisAbertos(state.data.linhas);
      renderKpis();
      renderTabela();
      avisos();
      $("rodape").textContent = "Valores em R$, regime de caixa. AV% = % sobre a Receita Operacional Bruta no período. Clique em um valor para ver os lançamentos.";
    } catch (e) { erro(e); $("rodape").textContent = ""; }
  }

  function marcarTotaisAbertos(linhas) { linhas.forEach((l) => { if (l.tipo === "total" && l.children.length) state.aberto.add(l.id); }); }

  const linhaPorGrupo = (g) => (state.data.linhas || []).find((l) => l.grupo === g);

  function renderKpis() {
    const box = $("kpis");
    box.replaceChildren();
    const bruta = linhaPorGrupo(1), liq = linhaPorGrupo(5), lb = linhaPorGrupo(8), res = linhaPorGrupo(41);
    const base = bruta ? bruta.total : 0;
    const k = (titulo, l, comparar) => {
      if (!l) return;
      box.append(el("div", { class: "kpi" }, el("small", {}, titulo), el("strong", { class: cls(l.total) }, money.format(l.total)),
        comparar && base ? el("span", {}, pct.format((l.total / base) * 100) + "% da receita bruta") : null));
    };
    k("Receita operacional bruta", bruta, false);
    k("Receita operacional líquida", liq, true);
    k("Lucro operacional bruto", lb, true);
    k("Resultado do exercício", res, true);
  }

  function avisos() {
    const nc = state.data.linhas.find((l) => l.tipo === "naoclassificado");
    const f = state.filtros;
    const msgs = [];
    if (nc) msgs.push("Há R$ " + money.format(nc.total) + " em contas sem grupo na DRE (linha “Não classificado”). Ajuste a configuração para incluí-las no resultado.");
    if (f && f.dados_ate && state.data.fim > f.dados_ate) msgs.push("Os dados carregados vão até " + dataBR(f.dados_ate) + ".");
    const a = $("aviso");
    a.hidden = msgs.length === 0;
    a.textContent = msgs.join(" ");
  }

  function achatar(linhas, nivel, saida) {
    for (const l of linhas) {
      saida.push({ l, nivel });
      if (l.children.length && state.aberto.has(l.id)) achatar(l.children, nivel + 1, saida);
    }
    return saida;
  }

  function renderTabela() {
    const { periodos, visao } = state.data;
    const base = (linhaPorGrupo(1) || { total: 0 }).total;
    const thead = $("dre").tHead, tbody = $("dre").tBodies[0];
    const hr = el("tr", {}, el("th", { scope: "col" }, "Descrição"));
    periodos.forEach((p) => hr.append(el("th", { class: "num", scope: "col" }, rotulo(p, visao))));
    if (visao !== "total") hr.append(el("th", { class: "num", scope: "col" }, "Total"));
    hr.append(el("th", { class: "num", scope: "col" }, "AV %"));
    thead.replaceChildren(hr);

    const linhas = achatar(state.data.linhas, 0, []);
    tbody.replaceChildren(...linhas.map(({ l, nivel }) => {
      const temFilhos = l.children.length > 0;
      const aberto = state.aberto.has(l.id);
      const podeVer = l.tipo !== "total";
      const nome = el("span", { class: "nome", title: l.formula ? "= " + l.formula : null,
        onclick: () => (temFilhos ? alternar(l.id) : podeVer && abrirLancamentos(l, "total")) },
        l.codigo ? el("span", { class: "cod" }, l.codigo) : null, l.descricao);
      const toggle = temFilhos
        ? el("button", { class: "toggle", type: "button", "aria-expanded": String(aberto), "aria-label": (aberto ? "Recolher " : "Expandir ") + l.descricao, onclick: () => alternar(l.id) })
        : el("span", { class: "spacer" });
      const tr = el("tr", { class: l.tipo + (podeVer ? " clicavel" : ""), role: "row", "aria-level": nivel + 1, "aria-expanded": temFilhos ? String(aberto) : null },
        el("td", { style: "padding-left:" + (10 + nivel * 18) + "px" }, toggle, nome));
      periodos.forEach((p) => tr.append(celula(l, l.valores[p], p, podeVer)));
      if (visao !== "total") tr.append(celula(l, l.total, "total", podeVer));
      const av = base ? (l.total / base) * 100 : null;
      tr.append(el("td", { class: "num " + (av === null ? "zero" : "") }, av === null || Math.abs(l.total) < 0.005 ? "–" : pct.format(av) + "%"));
      return tr;
    }));
  }

  function celula(l, v, periodo, podeVer) {
    const ativo = podeVer && Math.abs(v) >= 0.005;
    return el("td", { class: "num val " + cls(v) + (ativo ? " link" : ""), onclick: ativo ? () => abrirLancamentos(l, periodo) : null }, fmt(v));
  }

  function alternar(id) {
    if (state.aberto.has(id)) state.aberto.delete(id); else state.aberto.add(id);
    renderTabela();
  }

  function todosIds(linhas, out) { linhas.forEach((l) => { if (l.children.length) { out.push(l.id); todosIds(l.children, out); } }); return out; }

  // ---------------------------------------------------------------- lancamentos
  async function abrirLancamentos(l, periodo) {
    const p = filtrosAtuais();
    const grupo = l.tipo === "naoclassificado" ? "nc" : l.grupo;
    state.lanc = { params: { inicio: p.inicio, fim: p.fim, empresas: p.empresas, grupo: grupo, conta: l.tipo === "conta" ? (l.conta === null ? 0 : l.conta) : null, periodo }, offset: 0 };
    $("drawer-titulo").textContent = (l.codigo ? l.codigo + " " : "") + l.descricao;
    $("drawer-sub").textContent = "Carregando…";
    $("lanc").tHead.replaceChildren(el("tr", {}, ...["Data", "Emp.", "Origem", "Conta contrapartida", "Título", "Complemento", "Usuário"].map((h) => el("th", {}, h)), el("th", { class: "num" }, "Valor")));
    $("lanc").tBodies[0].replaceChildren();
    $("lanc-mais").hidden = true;
    abrirDrawer(true);
    await maisLancamentos();
  }

  async function maisLancamentos() {
    const s = state.lanc;
    try {
      const r = await api("lancamentos", Object.assign({}, s.params, { limite: PAGE, deslocamento: s.offset }));
      const rows = r.itens.map((i) => el("tr", {},
        el("td", {}, dataBR(i.dtpagamento)), el("td", {}, i.idempresa), el("td", {}, i.origemmovimento || ""),
        el("td", {}, (i.idctacontabil || "") + " " + (i.descrctacontabil || "")),
        el("td", {}, i.idtitulo ? i.idtitulo + (i.digitotitulo ? "/" + i.digitotitulo : "") : (i.idplanilha || "")),
        el("td", { class: "compl", title: i.complemento || "" }, i.complemento || ""), el("td", {}, i.nomeusuario || ""),
        el("td", { class: "num " + (i.tiponaturezalcto === "D" ? "neg" : "") }, money.format(i.valor) + " " + (i.tiponaturezalcto || ""))));
      $("lanc").tBodies[0].append(...rows);
      s.offset += r.itens.length;
      $("drawer-sub").textContent = r.total + " lançamentos · soma R$ " + money.format(r.soma) + " · exibindo " + s.offset;
      $("lanc-mais").hidden = s.offset >= r.total;
    } catch (e) { $("drawer-sub").textContent = "Erro: " + e.message; }
  }

  function abrirDrawer(on) {
    $("drawer").classList.toggle("open", on);
    $("drawer").setAttribute("aria-hidden", String(!on));
    $("scrim").hidden = !on;
  }

  // ---------------------------------------------------------------- CSV
  function exportarCsv() {
    if (!state.data) return;
    const { periodos, visao } = state.data;
    const cab = ["Descrição"].concat(periodos.map((p) => rotulo(p, visao)), visao === "total" ? [] : ["Total"]);
    const linhas = [cab];
    (function walk(ls, n) {
      ls.forEach((l) => {
        const nome = "  ".repeat(n) + (l.codigo ? l.codigo + " " : "") + l.descricao;
        const vals = periodos.map((p) => l.valores[p].toFixed(2).replace(".", ","));
        linhas.push([nome].concat(vals, visao === "total" ? [] : [l.total.toFixed(2).replace(".", ",")]));
        walk(l.children, n + 1);
      });
    })(state.data.linhas, 0);
    const csv = linhas.map((r) => r.map((c) => '"' + String(c).replace(/"/g, '""') + '"').join(";")).join("\r\n");
    const blob = new Blob(["﻿" + csv], { type: "text/csv;charset=utf-8" });
    const a = el("a", { href: URL.createObjectURL(blob), download: "dre_caixa_" + state.data.inicio + "_" + state.data.fim + ".csv" });
    document.body.append(a); a.click(); a.remove();
  }

  // ---------------------------------------------------------------- eventos
  $("filtros").addEventListener("submit", (e) => { e.preventDefault(); carregar(); });
  $("btn-expandir").addEventListener("click", () => { if (state.data) { state.aberto = new Set(todosIds(state.data.linhas, [])); renderTabela(); } });
  $("btn-recolher").addEventListener("click", () => { if (state.data) { state.aberto = new Set(); marcarTotaisAbertos(state.data.linhas); renderTabela(); } });
  $("btn-csv").addEventListener("click", exportarCsv);
  $("lanc-mais").addEventListener("click", maisLancamentos);
  $("drawer-fechar").addEventListener("click", () => abrirDrawer(false));
  $("scrim").addEventListener("click", () => abrirDrawer(false));
  document.addEventListener("keydown", (e) => { if (e.key === "Escape") abrirDrawer(false); });
  $("btn-tema").addEventListener("click", () => {
    const atual = document.documentElement.getAttribute("data-theme")
      || (window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
    const novo = atual === "dark" ? "light" : "dark";
    document.documentElement.setAttribute("data-theme", novo);
    try { localStorage.setItem("tema", novo); } catch (_) { /* ignora */ }
  });
  try { const t = localStorage.getItem("tema"); if (t) document.documentElement.setAttribute("data-theme", t); } catch (_) { /* ignora */ }

  iniciar();
})();
