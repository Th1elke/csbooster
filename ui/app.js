'use strict';
// ------------------------------------------------------------------ util
const TOKEN = location.hash.slice(1);
history.replaceState(null, '', location.pathname);
const $ = (s, r = document) => r.querySelector(s);
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const fmtBytes = b => b >= 1073741824 ? (b / 1073741824).toFixed(2) + ' GB' : b >= 1048576 ? (b / 1048576).toFixed(1) + ' MB' : b >= 1024 ? Math.round(b / 1024) + ' KB' : b + ' B';

async function api(route, body) {
  const r = await fetch('/api/' + route, { method: 'POST', headers: { 'X-Token': TOKEN, 'Content-Type': 'application/json' }, body: JSON.stringify(body || {}) });
  let j = {}; try { j = await r.json(); } catch { }
  if (!r.ok) throw new Error(j.error || ('Erro ' + r.status));
  return j;
}
function toast(msg, kind = '') {
  const el = document.createElement('div'); el.className = 'toast ' + kind; el.textContent = msg;
  $('#toasts').appendChild(el); setTimeout(() => el.remove(), kind === 'err' ? 8000 : 4500);
}
function modal(html) { const m = $('#modal'); m.innerHTML = `<div class="box">${html}</div>`; m.classList.remove('hidden'); return m; }
function closeModal() { $('#modal').classList.add('hidden'); $('#modal').innerHTML = ''; }
function confirmBox(title, body, ok = 'Confirmar') {
  return new Promise(res => {
    const m = modal(`<h2>${esc(title)}</h2><div class="muted">${body}</div><div class="row mt" style="justify-content:flex-end"><button class="btn" id="c-no">Cancelar</button><button class="btn pri" id="c-yes">${esc(ok)}</button></div>`);
    $('#c-no', m).onclick = () => { closeModal(); res(false); }; $('#c-yes', m).onclick = () => { closeModal(); res(true); };
  });
}
async function busy(btn, fn) {
  const old = btn.innerHTML; btn.disabled = true; btn.innerHTML = '<span class="spinner"></span>' + old;
  try { return await fn(); } catch (e) { toast(e.message, 'err'); } finally { btn.disabled = false; btn.innerHTML = old; }
}


// ------------------------------------------------------------------ ícones (SVG inline, sem dependências)
const ICONS = {
  home: '<path d="M3 10.5 12 3l9 7.5V21H3z"/><path d="M9 21v-6h6v6"/>',
  pulse: '<path d="M3 12h4l3-8 4 16 3-8h4"/>',
  wrench: '<path d="M14.7 6.3a4 4 0 0 0-5.4 5.4L3 18l3 3 6.3-6.3a4 4 0 0 0 5.4-5.4l-2.4 2.4-2.6-.6-.6-2.6z"/>',
  monitor: '<rect x="3" y="4" width="18" height="12" rx="2"/><path d="M8 20h8M12 16v4"/>',
  shield: '<path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/><path d="m9 12 2 2 4-4"/>',
  sparkle: '<path d="M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8z"/><path d="M19 16v4M17 18h4"/>',
  gamepad: '<path d="M7 6h10a5 5 0 0 1 5 5v2a4 4 0 0 1-7 2.6L14 15h-4l-1 .6A4 4 0 0 1 2 13v-2a5 5 0 0 1 5-5z"/><path d="M7 10v3M5.5 11.5h3"/><path d="M15.5 10.5h.01M17.5 12.5h.01"/>',
  history: '<path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/><path d="M12 7v5l3 2"/>',
  toolbox: '<rect x="3" y="8" width="18" height="12" rx="2"/><path d="M9 8V5h6v3M3 13h18"/>',
  sliders: '<path d="M4 6h10M18 6h2M4 12h4M12 12h8M4 18h12M20 18h0"/><circle cx="16" cy="6" r="2"/><circle cx="10" cy="12" r="2"/><circle cx="18" cy="18" r="2"/>',
  bolt: '<path d="M13 2 4 14h7l-1 8 9-12h-7z"/>',
  trash: '<path d="M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3"/>',
  cpu: '<rect x="6" y="6" width="12" height="12" rx="2"/><rect x="9.5" y="9.5" width="5" height="5"/><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4"/>',
  gpu: '<rect x="2" y="6" width="18" height="11" rx="2"/><circle cx="11" cy="11.5" r="2.5"/><path d="M22 9v5M5 21h10"/>',
  ram: '<rect x="2" y="6" width="20" height="10" rx="1.5"/><path d="M6 10v2M10 10v2M14 10v2M18 10v2M6 16v3M10 16v3M14 16v3M18 16v3"/>',
  disk: '<rect x="3" y="14" width="18" height="6" rx="2"/><path d="M3 14l3-9h12l3 9"/><path d="M7 17h.01"/>',
  windows: '<rect x="3" y="3" width="8" height="8" rx="1"/><rect x="13" y="3" width="8" height="8" rx="1"/><rect x="3" y="13" width="8" height="8" rx="1"/><rect x="13" y="13" width="8" height="8" rx="1"/>',
  board: '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M8 8h3v3H8zM14 8h2M14 12h2M8 15h8"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
  chip: '<rect x="5" y="5" width="14" height="14" rx="2"/><path d="M9 9h6v6H9zM9 1v4M15 1v4M9 19v4M15 19v4M1 9h4M1 15h4M19 9h4M19 15h4"/>',
  lock: '<rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>',
  target: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="5"/><path d="M12 12h.01"/>',
  star: '<path d="m12 3 2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9z"/>',
  check: '<path d="m5 12 5 5 9-10"/>',
  x: '<path d="M6 6l12 12M18 6 6 18"/>',
  help: '<circle cx="12" cy="12" r="9"/><path d="M9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.7.4-1 .9-1 1.7M12 17h.01"/>',
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v6M12 7.5h.01"/>',
  alert: '<circle cx="12" cy="12" r="9"/><path d="M12 8v5M12 16.5h.01"/>',
  play: '<path d="M7 4v16l13-8z" fill="currentColor"/>',
};
const ic = n => `<svg class="i" viewBox="0 0 24 24" aria-hidden="true">${ICONS[n] || ''}</svg>`;

// ------------------------------------------------------------------ estado
const S = { cfg: {}, tweaks: [], states: {}, cs2: {}, admin: false, page: 'inicio', unlocked: false, filter: 'Todas', search: '', analysis: null, hw: null, scan: null };
let liveTimer = null; let navId = 0;

const NAV = [
  ['APLICATIVO', [['inicio', 'home', 'Início'], ['analise', 'pulse', 'Análise do PC', 'NOVO']]],
  ['OTIMIZAÇÕES', [['ajustes', 'wrench', 'Ajustes'], ['hardware', 'monitor', 'Hardware'], ['bios', 'shield', 'BIOS'], ['limpeza', 'sparkle', 'Limpeza'], ['jogos', 'gamepad', 'Jogos']]],
  ['DIVERSOS', [['restaurar', 'history', 'Restaurar'], ['utilitarios', 'toolbox', 'Utilitários'], ['config', 'sliders', 'Configurações']]],
];
function renderSide() {
  $('#side').innerHTML = `<div class="brand"><div class="logo">CS</div><div><b>CS2 BOOSTER</b><small>${esc(S.cfg.userName ? 'Olá, ' + S.cfg.userName : 'Pro')}</small></div></div>` +
    NAV.map(([t, items]) => `<div class="navgroup"><div class="navtitle">${t}</div>${items.map(([id, icn, name, badge]) =>
      `<button class="nav ${S.page === id ? 'active' : ''}" data-go="${id}"><span class="ic">${ic(icn)}</span>${name}${badge ? `<span class="badge-new">${badge}</span>` : ''}</button>`).join('')}</div>`).join('') +
    `<div class="sidefoot"><span class="dot ${S.admin ? '' : 'bad'}"></span>${S.admin ? 'Modo administrador' : 'Sem administrador (algumas ações falham)'}<br>
     <span class="dot ${S.cs2.found ? '' : 'bad'}"></span>${S.cs2.found ? 'CS2 encontrado' : 'CS2 não encontrado'}</div>`;
}
function go(p) { S.page = p; navId++; renderSide(); clearInterval(liveTimer); liveTimer = null; render(); $('#main').scrollTop = 0; }

// ------------------------------------------------------------------ ajustes (cards)
const tw = id => S.tweaks.find(t => t.id === id);
const isOn = id => !!(S.states[id] && S.states[id].on);
const packTweaks = () => S.tweaks.filter(t => t.pack && (S.states[t.id] ? S.states[t.id].avail : true));

function tweakCard(t) {
  const st = S.states[t.id] || {}; const on = !!st.on; const un = st.avail === false;
  const stateTxt = un ? 'CS2 não encontrado' : on ? (st.tracked ? '● Ligado' : '● Ligado (já era assim)') : '○ Desligado';
  return `<div class="card tweak ${on ? 'on' : ''} ${un ? 'unavail' : ''}">
    <div class="tags"><span class="tag">${esc(t.cat)}</span>${t.adv ? '<span class="tag adv">Avançado</span>' : `<span class="tag safe">${ic('check')} Seguro</span>`}${t.pack ? `<span class="tag star">${ic('star')}</span>` : ''}${t.reboot ? '<span class="tag rb">Reiniciar</span>' : ''}</div>
    <h3>${esc(t.name)}</h3><p>${esc(t.desc)}</p>
    <div class="foot"><span class="st ${on ? 'on' : ''}">${stateTxt}</span><button class="sw ${on ? 'on' : ''}" data-tweak="${t.id}" ${un ? 'disabled' : ''} title="Ligar/desligar"></button></div></div>`;
}
async function toggleTweak(id, btn) {
  const want = !isOn(id); btn.disabled = true;
  try {
    const r = await api('tweak', { id, on: want }); S.states = r.states;
    toast((tw(id).name) + (want ? ' ligado.' : ' desligado.') + (r.reboot ? ' Reinicie o PC para valer.' : ''), r.reboot ? 'warn' : '');
  } catch (e) { toast(e.message, 'err'); }
  render();
}
async function refreshStates() { S.states = (await api('states')).states; }

// ------------------------------------------------------------------ páginas
function gauge(score) {
  const v = score == null ? 0 : score; const col = v >= 80 ? 'var(--ok)' : v >= 50 ? 'var(--warn)' : 'var(--bad)';
  return `<svg class="gauge" viewBox="0 0 200 120"><path d="M20 105 A80 80 0 0 1 180 105" fill="none" stroke="var(--line)" stroke-width="18" stroke-linecap="round"/>
  <path d="M20 105 A80 80 0 0 1 180 105" fill="none" stroke="${col}" stroke-width="18" stroke-linecap="round" pathLength="100" stroke-dasharray="${v} 100"/>
  <text class="score" x="100" y="98" text-anchor="middle" style="fill:${col}">${score == null ? '—' : v}</text></svg>`;
}
const verdict = s => s == null ? 'Ainda não analisado' : s >= 80 ? 'Tudo certo' : s >= 50 ? 'Pede atenção' : 'Precisa de ajustes';

async function pageInicio() {
  const packN = packTweaks().length;
  $('#main').innerHTML = `<h1>${S.cfg.userName ? 'Olá, ' + esc(S.cfg.userName) : 'Início'}</h1><p class="sub">Visão geral do seu PC e atalhos de um clique.</p>
  <div class="grid g3">
    <div class="card hero o"><div class="ico">${ic('bolt')}</div><div class="big">Otimize com 1 clique</div><div><span class="pill">${packN} ajustes</span> <span class="muted small">Recomendados + Gaming</span></div><button class="btn pri" id="h-pack">Otimizar</button></div>
    <div class="card hero g"><div class="ico">${ic('trash')}</div><div class="big">Limpeza com 1 clique</div><div><span class="pill g">3 limpadores</span> <span class="muted small">Temporários, cache e RAM</span></div><button class="btn" id="h-clean">Limpar</button></div>
    <div class="card gcard"><div class="row" style="width:100%"><b>Saúde do PC</b><span class="sp"></span><span class="pill b">NOVO</span></div>${gauge(S.cfg.lastScore)}<div><b style="color:var(--acc)">${verdict(S.cfg.lastScore)}</b></div><div class="muted small">${S.cfg.lastScoreAt ? 'Hoje às ' + esc(S.cfg.lastScoreAt) : 'Rode a análise'}</div><button class="btn sm mt" data-go="analise">Analisar agora</button></div>
  </div>
  <div class="meters mt">
    <div class="meter m-cpu"><div class="fill" id="f-cpu"></div><span class="l">CPU</span><span class="v" id="v-cpu">—</span></div>
    <div class="meter m-gpu"><div class="fill" id="f-gpu"></div><span class="l">GPU</span><span class="v" id="v-gpu">—</span></div>
    <div class="meter m-ram"><div class="fill" id="f-ram"></div><span class="l">MEMÓRIA</span><span class="v" id="v-ram">—</span></div>
    <div class="meter m-dsk"><div class="fill" id="f-dsk"></div><span class="l">ARMAZENAMENTO</span><span class="v" id="v-dsk">—</span></div>
  </div>
  <div class="card mt"><div class="grid g4" id="hwbox"><span class="muted">Carregando hardware…</span></div></div>`;
  $('#h-pack').onclick = e => busy(e.target, async () => {
    const ok = await confirmBox('Otimizar com 1 clique', `Vai ligar os ${packN} ajustes recomendados que ainda estão desligados. Cada um pode ser desligado depois, e o valor original fica salvo.`, 'Otimizar');
    if (!ok) return;
    const r = await api('pack'); S.states = r.states;
    toast(`${r.applied.length} ajustes aplicados.` + (r.errors.length ? ' Falhas: ' + r.errors.join(' | ') : ''), r.errors.length ? 'warn' : ''); pageInicio();
  });
  $('#h-clean').onclick = () => go('limpeza');
  loadHw(); const tick = liveTick(l => setLive(l)); tick(); liveTimer = setInterval(tick, 2500);
}
function liveTick(cb) {
  let busyNow = false; const my = navId;
  return async () => { if (busyNow || my !== navId) return; busyNow = true; try { cb(await api('live')); } catch { } finally { busyNow = false; } };
}
function setLive(l) {
  const set = (k, pct, txt) => { const f = $('#f-' + k), v = $('#v-' + k); if (f) { f.style.width = (pct || 0) + '%'; v.textContent = txt; } };
  set('cpu', l.cpu, l.cpu == null ? '—' : l.cpu + '%'); set('ram', l.ramPct, l.ramPct + '%'); set('dsk', l.diskPct, l.diskPct + '%');
  l.gpu ? set('gpu', l.gpu.util, l.gpu.util + '%') : set('gpu', 0, 'n/d');
}
async function loadHw() {
  const nav = navId;
  try { if (!S.hw) S.hw = await api('hw'); } catch { return; }
  if (nav !== navId) return;
  const h = S.hw, box = $('#hwbox'); if (!box) return;
  const c = (i, l, v) => `<div class="hwcard"><div class="ico">${ic(i)}</div><div><small>${l}</small><b>${esc(v)}</b></div></div>`;
  box.innerHTML = c('cpu', 'CPU', `${h.cpu} (${h.cores}N/${h.threads}T)`) + c('gpu', 'GPU', (h.gpus || []).join(' / ') || '—') + c('ram', 'Memória', h.ramGB + ' GB') + c('disk', 'Armazenamento', h.disk || '—') + c('windows', 'Sistema', `${h.os} (build ${h.build})`) + c('board', 'Placa-mãe', h.board || '—') + c('clock', 'Ligado há', h.uptimeDays + ' dias') + c('chip', 'BIOS', `${h.biosVersion} ${h.biosDate}`);
}

async function pageAnalise() {
  const a = S.analysis;
  $('#main').innerHTML = `<h1>Análise do PC</h1><p class="sub">Faz 8 verificações, calcula uma nota e recomenda melhorias. Você escolhe o que aplicar.</p>
  <div class="row"><button class="btn pri" id="a-run">${a ? 'Analisar de novo' : 'Analisar agora'}</button></div>
  ${a ? `<div class="grid g2 mt"><div class="card gcard">${gauge(a.score)}<b style="color:var(--acc)">${verdict(a.score)}</b><div class="muted small">Hoje às ${esc(a.at)}</div></div>
  <div class="card list">${a.checks.map(c => `<div><span class="ck ${c.ok ? 'ok' : 'bad'}">${ic(c.ok ? 'check' : 'alert')}</span><div class="grow"><b>${esc(c.name)}</b><div class="muted small">${esc(c.detail)}</div></div>
    ${!c.ok && c.action.type !== 'none' ? `<button class="btn sm" data-act="${c.action.type}:${c.action.id}">${esc(c.action.label)}</button>` : ''}</div>`).join('')}</div></div>` : ''}`;
  $('#a-run').onclick = e => busy(e.target, async () => { S.analysis = await api('analysis'); S.cfg.lastScore = S.analysis.score; S.cfg.lastScoreAt = S.analysis.at; await refreshStates(); pageAnalise(); });
}

function tweakGrid(list) { return `<div class="grid gauto">${list.map(tweakCard).join('')}</div>`; }
function advancedBlock(list) {
  if (!list.length) return '';
  if (!S.unlocked) return `<div class="lock mt2"><b>${ic('lock')} Otimizações avançadas (${list.length})</b><p class="muted small">Mexem em partes sensíveis do sistema. Só libere se souber o que está fazendo; todas podem ser desligadas depois.</p><button class="btn danger" id="unlock">Liberar avançadas</button></div>`;
  return `<h2 class="mt2">Otimizações avançadas</h2>${tweakGrid(list)}`;
}
function bindUnlock() { const b = $('#unlock'); if (b) b.onclick = async () => { if (await confirmBox('Liberar avançadas', 'Esses ajustes mudam comportamento de baixo nível do Windows. O valor original é salvo e você pode desfazer, mas use com cuidado.', 'Liberar')) { S.unlocked = true; render(); } }; }

function pageAjustes() {
  const cats = ['Todas', ...new Set(S.tweaks.filter(t => !t.adv).map(t => t.cat))];
  const q = S.search.toLowerCase();
  const list = S.tweaks.filter(t => !t.adv && (S.filter === 'Todas' || t.cat === S.filter) && (!q || (t.name + t.desc).toLowerCase().includes(q)));
  $('#main').innerHTML = `<h1>Ajustes</h1><p class="sub">Ligue ou desligue cada ajuste quando quiser. A estrela marca os recomendados.</p>
  <div class="row" style="margin-bottom:12px"><input type="search" id="q" placeholder="Buscar ajuste…" value="${esc(S.search)}" style="min-width:240px"><span class="sp"></span>
  <button class="btn pri" id="pk">${ic('bolt')} Ligar recomendados</button></div>
  <div class="chips">${cats.map(c => `<button class="chip ${S.filter === c ? 'active' : ''}" data-chip="${esc(c)}">${esc(c)}</button>`).join('')}</div>
  ${list.length ? tweakGrid(list) : '<p class="muted">Nenhum ajuste encontrado.</p>'}${advancedBlock(S.tweaks.filter(t => t.adv && t.cat !== 'Hardware'))}`;
  $('#q').oninput = e => { S.search = e.target.value; const p = e.target.selectionStart; pageAjustes(); const n = $('#q'); n.focus(); n.setSelectionRange(p, p); };
  $('#pk').onclick = e => busy(e.target, async () => { const r = await api('pack'); S.states = r.states; toast(`${r.applied.length} ajustes ligados.`, r.errors.length ? 'warn' : ''); render(); });
  bindUnlock();
}

async function pageHardware() {
  $('#main').innerHTML = `<h1>Hardware</h1><p class="sub">Informações ao vivo e ajustes de GPU, CPU, mouse, teclado e disco.</p>
  <div class="meters" style="margin-bottom:16px"><div class="meter m-cpu"><div class="fill" id="f-cpu"></div><span class="l">CPU</span><span class="v" id="v-cpu">—</span></div>
  <div class="meter m-gpu"><div class="fill" id="f-gpu"></div><span class="l">GPU <span id="gt" class="muted"></span></span><span class="v" id="v-gpu">—</span></div>
  <div class="meter m-ram"><div class="fill" id="f-ram"></div><span class="l">MEMÓRIA</span><span class="v" id="v-ram">—</span></div>
  <div class="meter m-dsk"><div class="fill" id="f-dsk"></div><span class="l">DISCO</span><span class="v" id="v-dsk">—</span></div></div>
  ${tweakGrid(S.tweaks.filter(t => t.cat === 'Hardware' && !t.adv))}${advancedBlock(S.tweaks.filter(t => t.cat === 'Hardware' && t.adv))}`;
  bindUnlock();
  const tick = liveTick(l => { setLive(l); if (l.gpu && l.gpu.temp != null && $('#gt')) $('#gt').textContent = `${l.gpu.temp}°C · ${l.gpu.vramUsed}/${l.gpu.vramTotal} MB`; });
  tick(); liveTimer = setInterval(tick, 2500);
}

async function pageBios() {
  const nav = navId;
  $('#main').innerHTML = `<h1>BIOS</h1><p class="sub">Verificador de requisitos de segurança usados por anticheats (somente leitura: não altera nada).</p><div class="card"><span class="spinner"></span>Verificando…</div>`;
  const r = await api('bios'); if (nav !== navId) return; const h = r.hw;
  const lbl = { ok: ic('check'), bad: ic('x'), unknown: ic('help'), info: ic('info') };
  $('#main').innerHTML = `<h1>BIOS</h1><p class="sub">Verificador de requisitos de segurança usados por anticheats (somente leitura: não altera nada).</p>
  <div class="grid g2"><div class="card list">${r.checks.map(c => `<div><span class="ck ${c.state}">${lbl[c.state]}</span><div class="grow"><b>${esc(c.name)}</b><div class="muted small">${esc(c.value)}${c.state === 'bad' || c.state === 'unknown' ? ' · ' + esc(c.note) : ''}</div></div></div>`).join('')}</div>
  <div class="card"><h2>Placa-mãe e BIOS</h2><div class="list"><div><span class="grow muted">Placa-mãe</span><b>${esc(h.board)}</b></div><div><span class="grow muted">Versão da BIOS</span><b>${esc(h.biosVersion)}</b></div><div><span class="grow muted">Data da BIOS</span><b>${esc(h.biosDate)}</b></div><div><span class="grow muted">CPU</span><b>${esc(h.cpu)}</b></div><div><span class="grow muted">Memória</span><b>${h.ramGB} GB</b></div></div>
  <p class="muted small mt">Para mudar Secure Boot ou TPM é preciso entrar na BIOS (tecla Del ou F2 ao ligar). Este app não grava na BIOS.</p>
  <button class="btn" id="b-rb">Reiniciar para a BIOS…</button></div></div>`;
  $('#b-rb').onclick = async () => { if (await confirmBox('Reiniciar para a BIOS', 'O PC vai reiniciar e abrir a configuração de firmware. Salve seu trabalho antes.', 'Reiniciar agora')) toast('Use o menu Iniciar > Configurações > Sistema > Recuperação > Inicialização avançada. (Por segurança o app não reinicia o PC sozinho.)', 'warn'); };
}

async function pageLimpeza() {
  const sc = S.scan;
  $('#main').innerHTML = `<h1>Limpeza</h1><p class="sub">Apague lixo acumulado. Senhas e cookies nunca são tocados.</p>
  <div class="row"><button class="btn pri" id="l-scan">${sc ? 'Verificar de novo' : 'Verificar espaço'}</button></div>
  ${sc ? `<div class="card list mt">${sc.items.map(i => `<div><input type="checkbox" data-cl="${i.id}" ${i.bytes > 0 ? 'checked' : ''}><div class="grow">${esc(i.name)}</div><b>${fmtBytes(i.bytes)}</b></div>`).join('')}
  <div class="row"><b class="grow">Total: ${fmtBytes(sc.items.reduce((a, i) => a + i.bytes, 0))}</b><button class="btn pri" id="l-run">Limpar selecionados</button></div></div>` : ''}
  <h2 class="mt2">Memória RAM</h2><div class="card"><p class="muted">Libera a memória "em espera" que o Windows guarda em cache. Útil quando há stutter com pouca RAM livre.</p>
  <div class="row"><button class="btn" id="l-ram">Limpar RAM agora</button><span class="sp"></span><label class="muted">Automático (com o app aberto):</label>
  <select id="l-auto">${[[0, 'Desligado'], [15, 'A cada 15 min'], [30, 'A cada 30 min'], [60, 'A cada 1 h'], [120, 'A cada 2 h']].map(([v, t]) => `<option value="${v}" ${+S.cfg.autoRamMin === v ? 'selected' : ''}>${t}</option>`).join('')}</select></div></div>`;
  $('#l-scan').onclick = e => busy(e.target, async () => { S.scan = await api('clean/scan'); if (S.page === 'limpeza') pageLimpeza(); });
  const run = $('#l-run'); if (run) run.onclick = e => busy(e.target, async () => {
    const ids = [...document.querySelectorAll('[data-cl]:checked')].map(x => x.dataset.cl);
    if (!ids.length) return toast('Selecione algo para limpar.', 'warn');
    if (!await confirmBox('Limpar arquivos', 'Os arquivos selecionados serão apagados (a Lixeira é esvaziada de vez). Isso não tem como desfazer.', 'Limpar')) return;
    const r = await api('clean/run', { ids }); toast(fmtBytes(r.total) + ' liberados.'); S.scan = await api('clean/scan'); if (S.page === 'limpeza') pageLimpeza();
  });
  $('#l-ram').onclick = e => busy(e.target, async () => { const r = await api('ram'); toast(`RAM livre: ${r.beforeMB} MB → ${r.afterMB} MB`); });
  $('#l-auto').onchange = async e => { S.cfg.autoRamMin = +e.target.value; await api('config/set', { autoRamMin: S.cfg.autoRamMin }); setupAutoRam(); toast('Salvo.'); };
}
let ramTimer = null;
function setupAutoRam() { clearInterval(ramTimer); ramTimer = null; if (+S.cfg.autoRamMin > 0) ramTimer = setInterval(() => api('ram').catch(() => { }), S.cfg.autoRamMin * 60000); }

async function pageJogos() {
  const nav = navId; const g = await api('games'); if (nav !== navId) return; const gm = S.cfg.gameMode && S.cfg.gameMode.on;
  const cs2t = S.tweaks.filter(t => t.id.startsWith('cs2-') || t.game);
  $('#main').innerHTML = `<h1>Jogos</h1><p class="sub">Modo Jogo, ajustes do CS2 e sua biblioteca da Steam.</p>
  <div class="card hero o" style="min-height:0;flex-direction:row;text-align:left;gap:18px"><div class="ico">${ic('target')}</div><div class="grow"><div class="big">Modo Jogo ${gm ? '<span class="pill g">LIGADO</span>' : ''}</div>
  <div class="muted small">Liga os ajustes de jogo, fecha apps da lista e limpa a RAM. Ao desligar, tudo que ele ligou volta como estava. Steam, CS2 e GamersClub nunca são fechados.</div></div>
  <button class="sw ${gm ? 'on' : ''}" id="gm" title="Modo Jogo"></button><button class="btn pri" id="gs" ${g.cs2.found ? '' : 'disabled'}>${ic('play')} Iniciar CS2</button></div>
  <h2 class="mt2">Ajustes para jogos</h2>${tweakGrid(cs2t)}
  <h2 class="mt2">Apps que o Modo Jogo fecha</h2><div class="card"><textarea id="apps" spellcheck="false"></textarea><div class="row mt"><button class="btn" id="apps-save">Salvar lista</button><span class="muted small">Um nome por linha, sem .exe. Linhas com # são ignoradas.</span></div></div>
  <h2 class="mt2">Biblioteca Steam (${g.games.length})</h2><div class="grid gauto">${g.games.map(x => `<div class="card row"><div class="hwcard grow"><div class="ico">${esc(x.name[0])}</div><b>${esc(x.name)}</b></div><button class="btn sm" data-launch="${esc(x.appid)}">Iniciar</button></div>`).join('') || '<p class="muted">Nenhum jogo encontrado.</p>'}</div>`;
  api('apps/get').then(r => { $('#apps').value = r.text; });
  $('#gm').onclick = async e => { const b = e.currentTarget; b.disabled = true; try {
    const want = !gm; if (want && !await confirmBox('Ligar Modo Jogo', 'Vai ligar os ajustes de jogo, fechar os apps da lista e limpar a RAM em espera.', 'Ligar')) { b.disabled = false; return; }
    const r = await api('gamemode', { on: want }); S.cfg.gameMode = { on: want, ids: [] }; await refreshStates();
    toast(want ? `Modo Jogo ligado. ${r.apps ? r.apps.closed.length + ' apps fechados.' : ''}` : 'Modo Jogo desligado.', r.notes && r.notes.length ? 'warn' : ''); if (r.notes && r.notes.length) toast(r.notes.join(' | '), 'warn');
  } catch (er) { toast(er.message, 'err'); } pageJogos(); };
  $('#gs').onclick = () => api('launch', { appid: '730' }).then(() => toast('Abrindo o CS2 pela Steam…')).catch(e => toast(e.message, 'err'));
  $('#apps-save').onclick = e => busy(e.target, async () => { await api('apps/set', { text: $('#apps').value }); toast('Lista salva.'); });
}

async function pageRestaurar() {
  const nav = navId; const r = await api('restore/list'); if (nav !== navId) return;
  $('#main').innerHTML = `<h1>Restaurar</h1><p class="sub">Desfaça ajustes um a um ou use um ponto de restauração do Windows.</p>
  <div class="grid g2"><div class="card"><h2>Ajustes aplicados por este app (${r.tracked.length})</h2><div class="list">${r.tracked.map(t => `<div><div class="grow">${esc(t.name)}</div><button class="btn sm" data-undo="${esc(t.id)}">Desfazer</button></div>`).join('') || '<p class="muted">Nada aplicado.</p>'}</div>
  ${r.tracked.length ? '<button class="btn danger mt" id="r-all">Desfazer tudo</button>' : ''}</div>
  <div class="card"><h2>Pontos de restauração</h2><div class="row"><button class="btn pri" id="r-new">Criar ponto agora</button><button class="btn" id="r-open">Abrir Restauração do Sistema</button></div>
  <div class="list mt">${r.points.map(p => `<div><div class="grow"><b>${esc(p.name)}</b></div><span class="muted small">${esc(p.date)}</span></div>`).join('') || '<p class="muted">Nenhum ponto encontrado (a proteção do sistema pode estar desligada).</p>'}</div>
  <p class="muted small">O Windows só permite 1 ponto novo a cada 24 h por padrão.</p></div></div>`;
  $('#r-new').onclick = e => busy(e.target, async () => { await api('restore/create'); toast('Ponto de restauração criado.'); pageRestaurar(); });
  $('#r-open').onclick = () => api('util', { action: 'open-restore' }).catch(e => toast(e.message, 'err'));
  const all = $('#r-all'); if (all) all.onclick = e => busy(e.target, async () => {
    if (!await confirmBox('Desfazer tudo', 'Todos os ajustes feitos por este app voltam ao valor original.', 'Desfazer tudo')) return;
    const x = await api('restore/undoall'); S.states = x.states; S.cfg.gameMode = { on: false, ids: [] }; toast(`${x.undone} ajustes desfeitos.` + (x.errors.length ? ' Falhas: ' + x.errors.join(' | ') : ''), x.errors.length ? 'warn' : ''); pageRestaurar();
  });
}

async function pageUtil() {
  const nav = navId; const p = await api('power/list'); if (nav !== navId) return;
  const U = (a, t, d) => `<div class="card"><b>${t}</b><p class="muted small">${d}</p><button class="btn sm" data-util="${a}">Executar</button></div>`;
  $('#main').innerHTML = `<h1>Utilitários</h1><p class="sub">Atalhos para ferramentas do Windows.</p>
  <h2>Plano de energia</h2><div class="card row"><select id="pw">${p.plans.map(x => `<option value="${esc(x.guid)}" ${x.active ? 'selected' : ''}>${esc(x.name)}</option>`).join('')}</select><button class="btn" id="pw-go">Trocar plano</button></div>
  <h2 class="mt2">Rede</h2><div class="grid g3">${U('flushdns', 'Limpar cache DNS', 'Resolve problemas de nomes e sites.')}${U('renew-ip', 'Renovar IP', 'Libera e renova o endereço IP (a internet cai por alguns segundos).')}${U('winsock', 'Redefinir rede (winsock)', 'Reinicie o PC depois.')}</div>
  <h2 class="mt2">Windows</h2><div class="grid g3">${U('restart-explorer', 'Reiniciar o Explorer', 'Corrige barra de tarefas travada.')}${U('restart-audio', 'Reiniciar serviço de áudio', 'Corrige som que sumiu.')}${U('open-cleanmgr', 'Limpeza de Disco', 'Abre o cleanmgr.')}${U('open-msinfo', 'Informações do Sistema', 'Abre o msinfo32.')}${U('open-startup', 'Programas na inicialização', 'Abre o Gerenciador de Tarefas.')}</div>
  <h2 class="mt2">Reparos</h2><div class="grid g3">${U('sfc', 'SFC /scannow', 'Verifica arquivos do Windows (abre uma janela).')}${U('dism', 'DISM RestoreHealth', 'Repara a imagem do Windows (abre uma janela).')}${U('chkdsk', 'CHKDSK (leitura)', 'Verifica o disco sem corrigir.')}</div>
  <h2 class="mt2">Apps pré-instalados</h2><div class="card"><p class="muted small">Escolha quais apps da lista segura remover. Para trazer de volta, reinstale pela Microsoft Store.</p><button class="btn" id="bl">Escolher apps para remover…</button></div>`;
  $('#pw-go').onclick = e => busy(e.target, async () => { await api('power/set', { guid: $('#pw').value }); await refreshStates(); toast('Plano trocado.'); });
  $('#bl').onclick = e => busy(e.target, async () => {
    const r = await api('bloat/list'); if (!r.items.length) return toast('Nenhum app da lista está instalado.');
    const m = modal(`<h2>Remover apps</h2><div class="list">${r.items.map(i => `<div><input type="checkbox" data-b="${esc(i.id)}"><div class="grow">${esc(i.name)}</div></div>`).join('')}</div><div class="row mt" style="justify-content:flex-end"><button class="btn" id="b-no">Cancelar</button><button class="btn danger" id="b-go">Remover selecionados</button></div>`);
    $('#b-no', m).onclick = closeModal; $('#b-go', m).onclick = async ev => { const ids = [...m.querySelectorAll('[data-b]:checked')].map(x => x.dataset.b); if (!ids.length) return;
      await busy(ev.target, async () => { const x = await api('bloat/remove', { ids }); closeModal(); toast(x.removed.length + ' apps removidos.'); }); };
  });
}

function pageConfig() {
  $('#main').innerHTML = `<h1>Configurações</h1><p class="sub">Personalização e arquivos do app.</p>
  <div class="grid g2"><div class="card"><h2>Perfil</h2><div class="row"><label class="muted">Nome</label><input type="text" id="c-name" value="${esc(S.cfg.userName)}" maxlength="30"></div>
  <div class="row mt"><label class="muted">Tema</label><select id="c-theme">${[['padrao', 'Padrão'], ['cs2', 'CS2'], ['valorant', 'Valorant']].map(([v, t]) => `<option value="${v}" ${S.cfg.theme === v ? 'selected' : ''}>${t}</option>`).join('')}</select></div>
  <div class="row mt"><button class="btn pri" id="c-save">Salvar</button></div></div>
  <div class="card"><h2>Modo Jogo</h2><div class="row"><div class="grow">Desligar o Modo Jogo sozinho quando o CS2 fechar<div class="muted small">Funciona com este app aberto (ele só confere se o processo cs2 existe, sem tocar nele).</div></div><button class="sw ${S.cfg.autoOffGame ? 'on' : ''}" id="c-auto"></button></div></div>
  <div class="card"><h2>Arquivos</h2><div class="row"><button class="btn" data-util="open-data">Abrir pasta de dados</button><button class="btn" id="c-log">Ver log</button></div></div></div>`;
  $('#c-save').onclick = e => busy(e.target, async () => { const r = await api('config/set', { userName: $('#c-name').value, theme: $('#c-theme').value }); S.cfg = r.config; applyTheme(); renderSide(); toast('Salvo.'); });
  $('#c-auto').onclick = async e => { S.cfg.autoOffGame = !S.cfg.autoOffGame; await api('config/set', { autoOffGame: S.cfg.autoOffGame }); e.currentTarget.classList.toggle('on', S.cfg.autoOffGame); };
  $('#c-log').onclick = async () => { const r = await api('log'); const m = modal(`<h2>Log</h2><pre class="log">${esc(r.lines.join('\n') || '(vazio)')}</pre><div class="row mt" style="justify-content:flex-end"><button class="btn" id="lg">Fechar</button></div>`); $('#lg', m).onclick = closeModal; };
}

const PAGES = { inicio: pageInicio, analise: pageAnalise, ajustes: pageAjustes, hardware: pageHardware, bios: pageBios, limpeza: pageLimpeza, jogos: pageJogos, restaurar: pageRestaurar, utilitarios: pageUtil, config: pageConfig };
function render() { Promise.resolve(PAGES[S.page]()).catch(e => { $('#main').innerHTML = `<div class="card"><b>Erro</b><p class="muted">${esc(e.message)}</p></div>`; }); }
function applyTheme() { document.documentElement.dataset.theme = S.cfg.theme || 'padrao'; }

// ------------------------------------------------------------------ eventos globais
document.addEventListener('click', async e => {
  const t = e.target.closest('[data-go],[data-tweak],[data-chip],[data-act],[data-util],[data-launch],[data-undo]'); if (!t) return;
  if (t.dataset.go) return go(t.dataset.go);
  if (t.dataset.tweak) return toggleTweak(t.dataset.tweak, t);
  if (t.dataset.chip) { S.filter = t.dataset.chip; return pageAjustes(); }
  if (t.dataset.launch) return api('launch', { appid: t.dataset.launch }).then(() => toast('Abrindo na Steam…')).catch(er => toast(er.message, 'err'));
  if (t.dataset.undo) return busy(t, async () => { await api('tweak', { id: t.dataset.undo, on: false }); await refreshStates(); toast('Desfeito.'); pageRestaurar(); });
  if (t.dataset.util) return busy(t, async () => { const r = await api('util', { action: t.dataset.util }); toast(r.message); });
  if (t.dataset.act) {
    const [type, id] = t.dataset.act.split(':');
    if (type === 'page') return go(id);
    if (type === 'util') return busy(t, async () => { await api('util', { action: id }); });
    if (type === 'tweak') return busy(t, async () => { const r = await api('tweak', { id, on: true }); S.states = r.states; toast('Aplicado.'); S.analysis = await api('analysis'); S.cfg.lastScore = S.analysis.score; pageAnalise(); });
  }
});

let fails = 0, pinging = false;
setInterval(async () => {
  if (pinging) return; pinging = true;
  try { const r = await api('ping'); fails = 0; if (r.gameModeEnded) { S.cfg.gameMode = { on: false, ids: [] }; await refreshStates(); toast('CS2 fechou: Modo Jogo desligado.'); if (S.page === 'jogos') render(); } }
  catch { if (++fails >= 3) $('#offline').classList.remove('hidden'); }
  finally { pinging = false; }
}, 3000);

(async function init() {
  try {
    const b = await api('bootstrap'); S.cfg = b.config; S.tweaks = b.tweaks; S.cs2 = b.cs2; S.admin = b.admin;
    applyTheme(); await refreshStates(); renderSide(); setupAutoRam(); render();
    if (!S.cfg.restoreAsked && S.admin) {
      setTimeout(async () => {
        if (await confirmBox('Criar ponto de restauração?', 'Recomendado antes de mexer no Windows: se algo der errado, você volta ao estado de agora. Leva alguns segundos.', 'Criar ponto')) {
          try { await api('restore/create'); toast('Ponto de restauração criado.'); } catch (e) { toast(e.message, 'err'); }
        } else { api('config/set', { restoreAsked: true }); }
        S.cfg.restoreAsked = true; api('restore/list').catch(() => { });
      }, 600);
    }
  } catch (e) { $('#main').innerHTML = `<div class="card"><h1>Não foi possível conectar</h1><p class="muted">${esc(e.message)}</p></div>`; }
})();
