"use strict";
(function () {
  const $ = (id) => document.getElementById(id);
  const nf = new Intl.NumberFormat("pt-BR");
  const state = { baseId: null, status: null, timer: null, tokenOk: false, anteriorRodando: false, abertos: new Set(), conexoes: [] };

  // ------------------------------------------------------------------ utilidades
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

  function token() { try { return sessionStorage.getItem("dre_token") || ""; } catch (_) { return ""; } }
  function guardarToken(t) { try { if (t) sessionStorage.setItem("dre_token", t); else sessionStorage.removeItem("dre_token"); } catch (_) { /* ignora */ } }

  async function api(path, params, opts) {
    const qs = new URLSearchParams();
    for (const [k, v] of Object.entries(params || {})) if (v !== null && v !== undefined && v !== "") qs.set(k, v);
    const o = Object.assign({ headers: {} }, opts || {});
    if (path.startsWith("admin/")) o.headers["X-Admin-Token"] = token();
    if (o.body && typeof o.body !== "string") { o.headers["Content-Type"] = "application/json"; o.body = JSON.stringify(o.body); }
    const r = await fetch("/api/" + path + (qs.toString() ? "?" + qs : ""), o);
    let corpo = null;
    try { corpo = await r.json(); } catch (_) { /* sem corpo */ }
    if (!r.ok) {
      let msg = (corpo && corpo.detail) || r.statusText;
      if (Array.isArray(msg)) msg = msg.map((m) => m.msg).join("; ");
      const e = new Error(msg); e.status = r.status; throw e;
    }
    return corpo;
  }

  const dataBR = (iso) => (iso ? String(iso).slice(0, 10).split("-").reverse().join("/") : "–");
  const dataHora = (iso) => (iso ? new Date(iso).toLocaleString("pt-BR", { dateStyle: "short", timeStyle: "medium" }) : "–");
  function dur(ms) {
    if (!isFinite(ms) || ms < 0) return "–";
    const s = Math.round(ms / 1000), h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), x = s % 60;
    const p = (n) => String(n).padStart(2, "0");
    return h ? h + ":" + p(m) + ":" + p(x) : p(m) + ":" + p(x);
  }
  const iso = (d) => d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
  const ROTULO = { ok: "Concluída", erro: "Erro", executando: "Executando", cancelada: "Cancelada", interrompida: "Interrompida" };
  const chip = (st) => el("span", { class: "chip " + st }, ROTULO[st] || st);

  function aviso(msg, tipo) {
    const a = $("aviso");
    a.hidden = !msg;
    a.textContent = msg || "";
    a.style.background = tipo === "erro" ? "var(--err-bg)" : tipo === "ok" ? "var(--ok-bg)" : "";
    a.style.color = tipo === "erro" ? "var(--err)" : tipo === "ok" ? "var(--ok)" : "";
  }
  const erro = (e) => aviso("Erro: " + e.message, "erro");

  function humanoCron(c) {
    const m = /^(\d+) (\d+) \* \* \*$/.exec(c || "");
    return m ? "Diária às " + m[2].padStart(2, "0") + ":" + m[1].padStart(2, "0") : c;
  }

  // ------------------------------------------------------------------ token e abas
  function aplicarToken(ok, msg) {
    state.tokenOk = ok;
    $("token-msg").textContent = msg;
    for (const id of ["btn-carga", "btn-cancelar", "btn-nova"]) { const b = $(id); if (b) b.disabled = !ok; }
    if (!$("painel-conexoes").hidden) carregarConexoes();
  }

  async function verificarToken(silencioso) {
    if (!token()) { aplicarToken(false, "Informe o token para iniciar cargas e gerir conexões."); return; }
    try { await api("admin/verificar"); aplicarToken(true, "Autenticado nesta aba."); }
    catch (e) { guardarToken(""); aplicarToken(false, silencioso ? "Informe o token para iniciar cargas e gerir conexões." : "Token recusado: " + e.message); }
  }

  function aba(nome) {
    for (const [id, painel] of [["tab-carga", "painel-carga"], ["tab-conexoes", "painel-conexoes"]]) {
      const ativa = (id === "tab-" + nome);
      $(id).setAttribute("aria-selected", String(ativa));
      $(painel).hidden = !ativa;
    }
    if (nome === "conexoes") carregarConexoes(); else { atualizar(); carregarCobertura(); }
  }

  // ------------------------------------------------------------------ painel de carga
  async function carregarBases() {
    const bases = await api("bases");
    const sel = $("sel-base");
    const atual = state.baseId || (bases.find((b) => b.ativa) || bases[0] || {}).id;
    sel.replaceChildren(...bases.map((b) => el("option", { value: b.id }, b.nome + (b.ativa ? " (ativa)" : ""))));
    if (atual) { sel.value = String(atual); state.baseId = atual; }
  }

  async function atualizar() {
    clearTimeout(state.timer);
    if (!state.baseId) return;
    try {
      const s = await api("etl/status", { conexao_id: state.baseId });
      state.status = s;
      renderCards(s); renderProgresso(s); renderHistorico(s); renderEstimativa();
      const rodando = !!s.em_execucao;
      const live = $("live");
      live.className = "live" + (rodando ? " on" : "");
      live.textContent = rodando ? "Atualizando a cada 2 s" : "Atualiza a cada 10 s";
      if (state.anteriorRodando && !rodando) {              // acabou de terminar
        const ult = s.execucoes[0];
        if (ult) aviso("Carga #" + ult.id + ": " + (ROTULO[ult.status] || ult.status).toLowerCase() + " — " + nf.format(ult.linhas) + " linhas." + (ult.mensagem ? " " + ult.mensagem : ""), ult.status === "ok" ? "ok" : "erro");
        carregarCobertura();
      }
      state.anteriorRodando = rodando;
      state.timer = setTimeout(atualizar, rodando ? 2000 : 10000);
    } catch (e) { erro(e); state.timer = setTimeout(atualizar, 10000); }
  }

  function card(titulo, valor, sub) {
    return el("div", { class: "card" }, el("small", {}, titulo), el("strong", {}, valor), sub ? el("span", {}, sub) : null);
  }

  function renderCards(s) {
    const ult = s.execucoes[0];
    const rodando = !!s.em_execucao;
    let sub = "";
    if (!rodando && ult) sub = "Última: " + (ROTULO[ult.status] || ult.status).toLowerCase() + " (#" + ult.id + ")";
    const okdur = s.execucoes.find((e) => e.status === "ok" && e.fim_em);
    $("cards").replaceChildren(
      card("Situação", rodando ? "Executando" : "Ociosa", sub || (rodando ? "Carga #" + s.em_execucao.id : "Nenhuma carga ainda")),
      card("Última carga concluída", s.dados.ultima_ok ? dataHora(s.dados.ultima_ok) : "Nunca", okdur ? "Duração " + dur(Date.parse(okdur.fim_em) - Date.parse(okdur.iniciado_em)) : ""),
      card("Dados no PostgreSQL", nf.format(s.dados.linhas) + " linhas", s.dados.dados_de ? dataBR(s.dados.dados_de) + " a " + dataBR(s.dados.dados_ate) : "Sem dados"),
      card("Carga automática", s.agendada ? humanoCron(s.agendamento) : "Desligada", s.agendada ? "Reprocessa os últimos " + s.janela_agendada_dias + " dias" : "Esta base não está na carga automática"),
      card("Base", s.base.nome, "Banco PostgreSQL: " + s.base.pg_database + (s.base.ativa ? " · ativa" : "")));
  }

  function renderProgresso(s) {
    const e = s.em_execucao;
    $("progresso").hidden = !e;
    if (!e) return;
    const total = e.janelas_total || 0;
    const barra = $("prog-barra");
    const decorrido = Date.now() - Date.parse(e.iniciado_em);
    barra.classList.toggle("indef", total === 0);
    const pct = total ? Math.min(100, Math.round((e.janelas / total) * 100)) : 0;
    $("prog-preench").style.width = pct + "%";
    barra.setAttribute("aria-valuenow", String(pct));
    $("prog-titulo").textContent = "Carga #" + e.id + " em andamento · " + dataBR(e.inicio) + " a " + dataBR(e.fim) + " · " + pct + "%";
    const porJanela = e.janelas > 0 ? decorrido / e.janelas : (s.segundos_por_janela || 6) * 1000;
    const restante = Math.max(0, total - e.janelas) * porJanela;
    const partes = [];
    if (!e.dt_atual && e.janelas === 0) partes.push("Preparando" + (e.com_config ? " (copiando a configuração da DRE)" : "") + "…");
    else partes.push("Janela " + Math.min(total, e.janelas + 1) + " de " + total + (e.dt_atual ? " · processando " + dataBR(e.dt_atual) : ""));
    partes.push(nf.format(e.linhas) + " linhas gravadas");
    partes.push("decorrido " + dur(decorrido));
    if (total) partes.push("restante ≈ " + dur(restante));
    if (e.cancelar) partes.push("cancelamento solicitado: termina na janela atual");
    $("prog-detalhe").textContent = partes.join(" · ");
    $("btn-cancelar").disabled = !state.tokenOk || e.cancelar;
  }

  function renderHistorico(s) {
    const tb = $("hist").tBodies[0];
    const linhas = [];
    for (const e of s.execucoes) {
      const fimMs = e.fim_em ? Date.parse(e.fim_em) : Date.now();
      linhas.push(el("tr", { class: "clic", onclick: () => alternarDetalhe(e) },
        el("td", {}, e.id), el("td", {}, e.tipo === "agendado" ? "Agendada" : "Manual"),
        el("td", {}, dataBR(e.inicio) + " a " + dataBR(e.fim)), el("td", {}, chip(e.status)),
        el("td", { class: "num" }, e.janelas + (e.janelas_total ? " / " + e.janelas_total : "")),
        el("td", { class: "num" }, nf.format(e.linhas)), el("td", {}, dataHora(e.iniciado_em)),
        el("td", { class: "num" }, dur(fimMs - Date.parse(e.iniciado_em)))));
      if (state.abertos.has(e.id)) linhas.push(el("tr", { "data-det": e.id }, el("td", { class: "sub", colspan: 8 }, "Carregando…")));
    }
    if (!linhas.length) linhas.push(el("tr", {}, el("td", { colspan: 8, class: "muted" }, "Nenhuma carga registrada nesta base.")));
    tb.replaceChildren(...linhas);
    state.abertos.forEach((id) => carregarDetalhe(id, s.execucoes.find((x) => x.id === id)));
  }

  function alternarDetalhe(e) {
    if (state.abertos.has(e.id)) state.abertos.delete(e.id); else state.abertos.add(e.id);
    renderHistorico(state.status);
  }

  async function carregarDetalhe(id, e) {
    const cel = document.querySelector('tr[data-det="' + id + '"] td');
    if (!cel) return;
    try {
      const r = await api("etl/execucoes/" + id + "/janelas", { conexao_id: state.baseId });
      const tab = el("table", {}, el("thead", {}, el("tr", {}, el("th", {}, "Janela"), el("th", { class: "num" }, "Linhas"), el("th", { class: "num" }, "Segundos"))),
        el("tbody", {}, r.janelas.map((j) => el("tr", {}, el("td", {}, j.dtini === j.dtfim ? dataBR(j.dtini) : dataBR(j.dtini) + " a " + dataBR(j.dtfim)),
          el("td", { class: "num" }, nf.format(j.linhas)), el("td", { class: "num" }, Number(j.segundos).toFixed(1))))));
      cel.replaceChildren(e && e.mensagem ? el("p", {}, e.mensagem) : null, r.janelas.length ? tab : el("span", { class: "muted" }, "Sem janelas concluídas."));
    } catch (err) { cel.textContent = "Erro: " + err.message; }
  }

  async function carregarCobertura() {
    if (!state.baseId) return;
    try {
      const r = await api("etl/cobertura", { conexao_id: state.baseId });
      const tb = $("cob").tBodies[0];
      const linhas = r.meses.map((m) => {
        const pct = m.dias_mes ? Math.round((m.dias_com_dados / m.dias_mes) * 100) : 0;
        const cls = m.dias_com_dados === 0 ? " vazio" : pct < 90 ? " parcial" : "";
        return el("tr", {}, el("td", {}, m.mes.split("-").reverse().join("/")),
          el("td", {}, el("div", { class: "cov" }, el("div", { class: "barra" + cls }, el("span", { style: "width:" + pct + "%" })), el("small", {}, m.dias_com_dados + " de " + m.dias_mes + " dias"))),
          el("td", { class: "num" }, nf.format(m.linhas)), el("td", { class: "num" }, m.dias_divergentes ? m.dias_divergentes : "–"));
      });
      if (!linhas.length) linhas.push(el("tr", {}, el("td", { colspan: 4, class: "muted" }, "Sem dados carregados.")));
      tb.replaceChildren(...linhas.reverse());
    } catch (e) { erro(e); }
  }

  function renderEstimativa() {
    const a = $("c-inicio").value, b = $("c-fim").value, s = state.status;
    if (!a || !b || b < a || !s) { $("estimativa").textContent = ""; return; }
    const dias = Math.round((Date.parse(b) - Date.parse(a)) / 86400000) + 1;
    const chunk = s.chunk_dias || 1, janelas = Math.ceil(dias / chunk);
    const seg = s.segundos_por_janela || 6;
    $("estimativa").textContent = dias + " dias · " + janelas + " janelas · estimativa ≈ " + dur(janelas * seg * 1000) +
      (s.segundos_por_janela ? " (média de " + seg.toFixed(1) + " s por janela nas últimas cargas)" : " (sem histórico: assumindo 6 s por janela)");
  }

  function atalho(nome) {
    const h = new Date(); h.setHours(12);
    let a = new Date(h), b = new Date(h);
    if (nome === "ontem") { a.setDate(a.getDate() - 1); b = new Date(a); }
    else if (nome === "7") { a.setDate(a.getDate() - 6); }
    else if (nome === "mes") { a = new Date(h.getFullYear(), h.getMonth(), 1, 12); }
    else if (nome === "mesant") { a = new Date(h.getFullYear(), h.getMonth() - 1, 1, 12); b = new Date(h.getFullYear(), h.getMonth(), 0, 12); }
    else if (nome === "ano") { a = new Date(h.getFullYear(), 0, 1, 12); }
    $("c-inicio").value = iso(a); $("c-fim").value = iso(b);
    renderEstimativa();
  }

  async function iniciarCarga(ev) {
    ev.preventDefault();
    if (!state.tokenOk) { aviso("Informe o token de administração para iniciar uma carga.", "erro"); return; }
    $("btn-carga").disabled = true;
    try {
      const r = await api("admin/carga", null, { method: "POST", body: { inicio: $("c-inicio").value, fim: $("c-fim").value, config: $("c-config").checked, conexao_id: state.baseId } });
      aviso(r.mensagem, "ok");
      state.anteriorRodando = true;
      setTimeout(atualizar, 800);
    } catch (e) { erro(e); }
    finally { $("btn-carga").disabled = !state.tokenOk; }
  }

  async function cancelarCarga() {
    if (!confirm("Cancelar a carga em andamento? A janela atual termina e as seguintes não são carregadas.")) return;
    try { const r = await api("admin/carga/cancelar", null, { method: "POST", body: { conexao_id: state.baseId } }); aviso(r.mensagem, "ok"); atualizar(); }
    catch (e) { erro(e); }
  }

  // ------------------------------------------------------------------ conexoes
  async function carregarConexoes() {
    const tb = $("tab-con").tBodies[0];
    if (!state.tokenOk) { tb.replaceChildren(el("tr", {}, el("td", { colspan: 6, class: "muted" }, "Informe o token de administração para ver e gerir as conexões."))); return; }
    try {
      state.conexoes = await api("admin/conexoes");
      tb.replaceChildren(...state.conexoes.map((c) => el("tr", {},
        el("td", {}, c.nome), el("td", {}, c.db2_host + ":" + c.db2_port + " / " + c.db2_database + " · " + c.db2_user),
        el("td", {}, c.pg_database), el("td", {}, c.agendar ? "Sim" : "Não"),
        el("td", {}, c.ativa ? el("span", { class: "chip ativa" }, "Ativa") : ""),
        el("td", { class: "num" },
          c.ativa ? null : el("button", { class: "btn small", type: "button", onclick: () => ativar(c) }, "Ativar"), " ",
          el("button", { class: "btn small", type: "button", onclick: () => abrirDialogo(c) }, "Editar"), " ",
          c.ativa ? null : el("button", { class: "btn small danger", type: "button", onclick: () => excluir(c) }, "Excluir")))));
      if (!state.conexoes.length) tb.replaceChildren(el("tr", {}, el("td", { colspan: 6, class: "muted" }, "Nenhuma conexão cadastrada. Use “Nova conexão”.")));
    } catch (e) { erro(e); }
  }

  async function ativar(c) {
    try {
      const r = await api("admin/conexoes/" + c.id + "/ativar", null, { method: "POST" });
      aviso(r.mensagem + " A página da DRE passa a mostrar esta base.", "ok");
      state.baseId = c.id; await carregarBases(); await carregarConexoes();
    } catch (e) { erro(e); }
  }

  async function excluir(c) {
    if (!confirm("Remover a conexão “" + c.nome + "”?\nO banco PostgreSQL “" + c.pg_database + "” e seus dados NÃO são apagados.")) return;
    try { const r = await api("admin/conexoes/" + c.id, null, { method: "DELETE" }); aviso(r.mensagem, "ok"); await carregarBases(); await carregarConexoes(); }
    catch (e) { erro(e); }
  }

  let editando = null;
  function abrirDialogo(c) {
    editando = c || null;
    $("dlg-titulo").textContent = c ? "Editar conexão" : "Nova conexão";
    $("f-nome").value = c ? c.nome : ""; $("f-host").value = c ? c.db2_host : ""; $("f-porta").value = c ? c.db2_port : 50000;
    $("f-db2").value = c ? c.db2_database : ""; $("f-user").value = c ? c.db2_user : ""; $("f-senha").value = "";
    $("f-senha").required = !c;
    $("f-senha-dica").textContent = c ? "Deixe em branco para manter a senha atual." : "";
    $("f-pg").value = c ? c.pg_database : ""; $("f-pg").disabled = !!c;
    $("f-agendar").checked = c ? c.agendar : true;
    $("teste-res").hidden = true;
    $("dlg").showModal();
  }

  function dadosForm() {
    return { nome: $("f-nome").value.trim(), db2_host: $("f-host").value.trim(), db2_port: parseInt($("f-porta").value, 10) || 0,
      db2_database: $("f-db2").value.trim(), db2_user: $("f-user").value.trim(), db2_password: $("f-senha").value || null,
      pg_database: $("f-pg").value.trim().toLowerCase(), agendar: $("f-agendar").checked };
  }

  async function testarConexao() {
    const box = $("teste-res");
    box.hidden = false; box.replaceChildren(el("div", {}, "Testando…"));
    try {
      const body = Object.assign(dadosForm(), editando ? { id: editando.id } : {});
      const r = await api("admin/conexoes/testar", null, { method: "POST", body });
      box.replaceChildren(el("div", { class: r.db2.ok ? "ok" : "falha" }, "DB2: " + r.db2.mensagem), el("div", { class: r.pg.ok ? "ok" : "falha" }, "PostgreSQL: " + r.pg.mensagem));
    } catch (e) { box.replaceChildren(el("div", { class: "falha" }, e.message)); }
  }

  async function salvarConexao(ev) {
    ev.preventDefault();
    try {
      const body = dadosForm();
      if (editando) await api("admin/conexoes/" + editando.id, null, { method: "PUT", body });
      else await api("admin/conexoes", null, { method: "POST", body });
      $("dlg").close();
      aviso("Conexão salva.", "ok");
      await carregarBases(); await carregarConexoes();
    } catch (e) { const box = $("teste-res"); box.hidden = false; box.replaceChildren(el("div", { class: "falha" }, e.message)); }
  }

  // ------------------------------------------------------------------ eventos
  $("token-form").addEventListener("submit", async (ev) => { ev.preventDefault(); guardarToken($("token").value); $("token").value = ""; await verificarToken(false); });
  $("tab-carga").addEventListener("click", () => aba("carga"));
  $("tab-conexoes").addEventListener("click", () => aba("conexoes"));
  $("sel-base").addEventListener("change", (e) => { state.baseId = parseInt(e.target.value, 10); state.anteriorRodando = false; state.abertos.clear(); atualizar(); carregarCobertura(); });
  $("form-carga").addEventListener("submit", iniciarCarga);
  $("btn-cancelar").addEventListener("click", cancelarCarga);
  for (const id of ["c-inicio", "c-fim"]) $(id).addEventListener("change", renderEstimativa);
  document.querySelectorAll("[data-atalho]").forEach((b) => b.addEventListener("click", () => atalho(b.dataset.atalho)));
  $("btn-nova").addEventListener("click", () => abrirDialogo(null));
  $("btn-testar").addEventListener("click", testarConexao);
  $("form-con").addEventListener("submit", salvarConexao);
  $("btn-cancelar-dlg").addEventListener("click", () => $("dlg").close());
  $("btn-tema").addEventListener("click", () => {
    const atual = document.documentElement.getAttribute("data-theme") || (window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
    const novo = atual === "dark" ? "light" : "dark";
    document.documentElement.setAttribute("data-theme", novo);
    try { localStorage.setItem("tema", novo); } catch (_) { /* ignora */ }
  });
  try { const t = localStorage.getItem("tema"); if (t) document.documentElement.setAttribute("data-theme", t); } catch (_) { /* ignora */ }

  (async function iniciar() {
    $("c-fim").max = iso(new Date());
    atalho("7");
    aplicarToken(false, "Informe o token para iniciar cargas e gerir conexões.");
    try { await carregarBases(); } catch (e) { erro(e); }
    await verificarToken(true);
    atualizar(); carregarCobertura();
  })();
})();
