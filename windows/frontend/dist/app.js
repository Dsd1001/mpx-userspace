let state = null;
let toastTimer = null;
let editing = '';
let tunnelEdited = false; // the tunnel form has changes that are not saved

const $ = (id) => document.getElementById(id);

function call(name, ...args) {
  const api = window.go?.main?.App;
  if (!api || typeof api[name] !== 'function') return Promise.reject(new Error('Windows 后端尚未就绪'));
  return api[name](...args);
}
function message(e) { return e?.message || String(e); }

function showToast(text, error = false) {
  const el = $('toast');
  el.textContent = text || (error ? '操作失败' : '已完成');
  el.classList.toggle('error', error);
  el.classList.remove('hidden');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.add('hidden'), 3600);
}

function size(value) {
  const n = Number(value || 0);
  if (n < 999500) return `${Math.round(n / 1000)} KB`;
  if (n < 999950000) return `${(n / 1e6).toFixed(1)} MB`;
  return `${(n / 1e9).toFixed(2)} GB`;
}
function speed(value) {
  const n = Number(value || 0);
  return n < 99500 ? [String(Math.round(n / 1000)), 'KB/s'] : [(n / 1e6).toFixed(1), 'MB/s'];
}
function esc(text) {
  return String(text ?? '').replace(/[&<>'"]/g, ch => ({'&':'&amp;','<':'&lt;','>':'&gt;',"'":'&#39;','"':'&quot;'}[ch]));
}
function since(stamp) {
  const at = Date.parse(String(stamp || '').replace(/\.\d+/, ''));
  if (Number.isNaN(at)) return '';
  const minutes = Math.floor((Date.now() - at) / 60000);
  if (minutes < 1) return '刚刚断开，';
  return minutes < 60 ? `${minutes} 分钟前断开，` : `${Math.floor(minutes / 60)} 小时前断开，`;
}
const modes = {auto:'Auto', aggregate:'Aggregate', protect:'Protect', weighted:'Weighted'};
const icons = {
  copy: '<svg viewBox="0 0 24 24"><rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V6a2 2 0 0 1 2-2h8"/></svg>',
  edit: '<svg viewBox="0 0 24 24"><path d="M4 20l1-4L16 5l3 3L8 19z"/></svg>',
  remove: '<svg viewBox="0 0 24 24"><path d="M5 7h14M10 7V4h4v3M7 7l1 13h8l1-13"/></svg>',
};
// Rewriting only what changed keeps focus and hover in place.
function html(el, text) { if (el.dataset.html !== text) { el.dataset.html = text; el.innerHTML = text; } }

async function refreshState() {
  try { applyState(await call('GetState')); } catch (e) { showToast(message(e), true); }
}

function applyState(next) {
  state = next;
  const tunnel = next.tunnel || {}, ev = next.event || {}, paths = (next.running && ev.path_stats) || [];
  const active = next.running || next.busy;
  $('statusText').textContent = next.running ? '运行中' : next.status || '已停止';
  $('statusDot').className = 'dot big ' + (next.running ? 'green' : next.busy ? 'orange' : next.problem ? 'red' : '');
  $('problemText').textContent = next.problem || '';
  $('problemText').classList.toggle('hidden', !next.problem);
  $('startStopBtn').textContent = active ? '停止' : '启动';
  $('startStopBtn').classList.toggle('primary', !active);
  $('startStopBtn').disabled = !active && !tunnel.configured;
  [$('downValue').textContent, $('downUnit').textContent] = speed(next.running && ev.down_rate);
  [$('upValue').textContent, $('upUnit').textContent] = speed(next.running && ev.up_rate);

  const up = paths.filter(p => p.connected).length;
  document.querySelectorAll('.online').forEach(el => html(el, paths.length
    ? `<i class="dot ${up === paths.length ? 'green' : up ? 'orange' : 'red'}"></i>${up}/${paths.length} 在线`
    : `<span class="muted">${next.busy ? '连接中' : '未连接'}</span>`));
  html($('tunnelLines'), paths.map(p => `<div><i class="dot ${p.connected ? 'green' : 'red'}"></i>线路 ${p.id}${p.connected ? `<span>${Math.round(p.rtt_ms)} ms</span>` : '<span class="red-text">离线</span>'}</div>`).join(''));

  renderLandings(next, tunnel, ev);
  renderLines(tunnel, ev, paths);
  renderSettings(next, tunnel, active);
  const log = (next.logs || []).join('\n') || '暂无日志';
  if ($('logView').textContent !== log) $('logView').textContent = log;
  $('copyLogsBtn').disabled = $('clearLogsBtn').disabled = !(next.logs || []).length;
}

function renderLandings(next, tunnel, ev) {
  const live = Object.fromEntries((ev.entries || []).map(e => [e.route, e]));
  const row = (e) => {
    const s = next.running && e.enabled ? live[e.route] : null, trouble = s?.last_error;
    const at = `data-route="${esc(e.route)}"`;
    return `<tr class="${e.enabled ? '' : 'off'}"><td><input type="checkbox" class="switch" ${at} aria-label="启用 ${esc(e.name)}" ${e.enabled ? 'checked' : ''}></td>
      <td><strong>${esc(e.name)}</strong>${e.address !== e.name ? `<small>${esc(e.address)}</small>` : ''}${trouble ? `<small class="warn" title="${esc(trouble)}">${esc(trouble)}</small>` : ''}</td>
      <td>${e.listen_port}</td><td>${s ? s.connections + (s.udp_flows || 0) : '—'}</td><td>${s ? size(s.sent + s.received) : '—'}</td>
      <td class="end"><button class="icon" data-act="edit" ${at} title="编辑" aria-label="编辑">${icons.edit}</button><button class="icon" data-act="remove" ${at} title="删除" aria-label="删除">${icons.remove}</button><button class="icon" data-act="copy" data-address="127.0.0.1:${e.listen_port}" title="复制 127.0.0.1:${e.listen_port}" aria-label="复制地址">${icons.copy}</button></td></tr>`;
  };
  const entries = tunnel.landings || [];
  $('addLocal').disabled = !tunnel.configured;
  html($('localList'), entries.length ? `<table><colgroup><col style="width:44px"><col><col style="width:90px"><col style="width:66px"><col style="width:96px"><col style="width:88px"></colgroup>
    <thead><tr><th></th><th>名称</th><th>本地端口</th><th>连接</th><th>已用流量</th><th></th></tr></thead><tbody>${entries.map(row).join('')}</tbody></table>`
    : !tunnel.configured ? '<div class="empty">还没有隧道 <button class="link" data-act="settings">去设置</button></div>'
    : $('localForm').classList.contains('hidden') ? '<div class="empty">还没有落地</div>' : '');
}

function renderLines(tunnel, ev, paths) {
  $('lineDetails').classList.toggle('hidden', !paths.length);
  if (!paths.length) { html($('lineList'), '<div class="empty">启动后显示每条线路</div>'); return; }
  html($('lineList'), `<table><colgroup><col style="width:92px"><col style="width:72px"><col><col style="width:90px"><col style="width:90px"><col style="width:44px"></colgroup>
    <thead><tr><th>线路</th><th>延迟</th><th>下载</th><th>上传</th><th>已用流量</th><th class="end">重连</th></tr></thead><tbody>${paths.map(p => {
    const limit = (tunnel.relays?.[p.id - 1]?.download_mbps || 0) * 1e6 / 8;
    const down = p.connected
      ? `<div class="usage"><span>${speed(p.down_rate).join(' ')}</span>${limit ? `<div><i style="width:${Math.min(100, p.down_rate / limit * 100).toFixed(1)}%"></i></div>` : ''}</div>`
      : `<span class="red-text">${since(p.disconnected_at)}正在重连</span>`;
    return `<tr><td><span class="line-name"><i class="dot ${p.connected ? 'green' : 'red'}"></i>线路 ${p.id}</span></td><td>${p.connected ? `${Math.round(p.rtt_ms)} ms` : '<span class="red-text">离线</span>'}</td>
      <td>${down}</td><td>${p.connected ? speed(p.up_rate).join(' ') : '—'}</td><td>${size(p.sent + p.received)}</td><td class="end">${Math.max(0, (p.carrier_connections || 1) - 1)}</td></tr>`;
  }).join('')}</tbody></table>`);
  const mode = ev.effective_scheduler_mode || tunnel.scheduler_mode;
  html($('detailGrid'), [['调度模式', modes[mode] || mode || '—'], ['当前连接', ev.connections || 0], ['重传', ev.retransmits || 0], ['等待确认', size(ev.pending_bytes)],
    ['发送队列', size(paths.reduce((n, p) => n + p.queue_bytes, 0))], ['重排缓存', size(ev.reorder_bytes)], ['重排峰值', size(ev.reorder_peak)], ['窗口等待', ev.window_waits || 0]]
    .map(([k, v]) => `<div><span>${k}</span>${esc(v)}</div>`).join(''));
}

function renderSettings(s, tunnel, active) {
  const settings = s.settings || {};
  if (!tunnelEdited) fillTunnel(tunnel);
  $('clearBtn').disabled = active || !tunnel.configured;
  $('exportBtn').disabled = !tunnel.configured;
  $('backgroundResident').checked = !!settings.background_resident;
  $('automaticUpdates').checked = !!settings.automatic_updates;
  $('versionText').textContent = s.version || '—';
  $('updateStatus').textContent = s.update?.status || '';
  $('installUpdateBtn').classList.toggle('hidden', !s.update?.available);
  $('installUpdateBtn').textContent = s.update?.version ? `安装 ${s.update.version}` : '安装更新';
}

// The rows are the form; nothing is kept elsewhere until it is saved.
function relayRow(relay = {}) {
  const el = document.createElement('div');
  el.className = 'relay';
  el.innerHTML = `<input class="grow" data-f="host" aria-label="中转机地址" spellcheck="false"><input data-f="port" type="number" min="1" max="65535" aria-label="端口">
    <input data-f="download_mbps" type="number" min="0" step="any" aria-label="下行 Mbps"><input data-f="upload_mbps" type="number" min="0" step="any" aria-label="上行 Mbps，可空">
    <button type="button" class="icon" title="删除" aria-label="删除这台中转机">${icons.remove}</button>`;
  el.querySelectorAll('input').forEach(i => { i.value = relay[i.dataset.f] ?? ''; });
  el.querySelector('button').addEventListener('click', () => { el.remove(); edited(); });
  $('relayRows').append(el);
  return el;
}
function fillTunnel(tunnel) {
  const shown = JSON.stringify([tunnel.configured, tunnel.scheduler_mode, tunnel.relays]);
  if ($('tunnelForm').dataset.shown === shown) return;
  $('tunnelForm').dataset.shown = shown;
  $('tunnelKey').value = '';
  $('tunnelKey').placeholder = tunnel.configured ? '已保存，填写新密钥可更换' : '64 位十六进制';
  $('tunnelMode').value = tunnel.scheduler_mode || 'auto';
  $('relayRows').replaceChildren();
  (tunnel.relays?.length ? tunnel.relays : [{}]).forEach(relayRow);
  countRelays();
}
function countRelays() { $('addRelay').classList.toggle('hidden', $('relayRows').children.length >= 8); }
function edited() { tunnelEdited = true; $('tunnelProblem').classList.add('hidden'); countRelays(); }
function resetTunnelForm() { tunnelEdited = false; delete $('tunnelForm').dataset.shown; $('tunnelProblem').classList.add('hidden'); }
function readRelays() {
  return [...$('relayRows').children].map(el => {
    const get = (f) => el.querySelector(`[data-f=${f}]`).value.trim();
    const relay = {host: get('host'), port: Number(get('port'))};
    for (const f of ['download_mbps', 'upload_mbps']) if (get(f)) relay[f] = Number(get(f));
    return relay;
  }).filter(r => r.host || r.port);
}

async function runAction(promise, ok) {
  try { const result = await promise; if (ok) showToast(ok); await refreshState(); return result; }
  catch (e) { showToast(message(e), true); await refreshState(); throw e; }
}
// An action whose error has already been shown.
const act = (promise, ok) => runAction(promise, ok).catch(() => {});

function showPage(name) {
  document.querySelectorAll('.page').forEach(p => p.classList.toggle('hidden', p.id !== name));
  document.querySelectorAll('.nav').forEach(b => { b.classList.toggle('on', b.dataset.page === name); if (b.dataset.page === name) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current'); });
}

function openForm(entry) {
  const used = (state.tunnel.landings || []).map(e => e.listen_port);
  let port = 1081; while (used.includes(port)) port++;
  const cut = entry ? entry.address.lastIndexOf(':') : 0;
  editing = entry?.route || '';
  $('localName').value = entry && entry.name !== entry.address ? entry.name : '';
  $('localPort').value = entry?.listen_port || port;
  $('localHost').value = entry ? entry.address.slice(0, cut).replace(/[[\]]/g, '') : '';
  $('localTarget').value = entry ? entry.address.slice(cut + 1) : '';
  $('saveLocal').textContent = entry ? '保存' : '添加';
  $('localProblem').classList.add('hidden');
  $('localForm').classList.remove('hidden');
  $('addLocal').classList.add('hidden');
  $(entry ? 'localName' : 'localHost').focus();
  applyState(state);
}
function closeForm() { $('localForm').classList.add('hidden'); $('addLocal').classList.remove('hidden'); applyState(state); }

function bind() {
  document.querySelectorAll('.nav').forEach(b => b.addEventListener('click', () => showPage(b.dataset.page)));
  $('startStopBtn').addEventListener('click', () => act(state?.running || state?.busy ? call('Stop') : call('Start')));

  $('home').addEventListener('change', e => { if (e.target.matches('.switch')) act(call('SetLandingEnabled', e.target.dataset.route, e.target.checked)); });
  $('home').addEventListener('click', e => {
    const b = e.target.closest('[data-act]');
    if (!b) return;
    const entry = (state.tunnel.landings || []).find(x => x.route === b.dataset.route);
    if (b.dataset.act === 'copy') navigator.clipboard.writeText(b.dataset.address).then(() => showToast('已复制 ' + b.dataset.address));
    else if (b.dataset.act === 'settings') showPage('settings');
    else if (entry && b.dataset.act === 'edit') openForm(entry);
    else if (entry && b.dataset.act === 'remove') { if (editing === entry.route) closeForm(); act(call('RemoveLanding', entry.route), '已删除 ' + entry.name); }
  });
  $('addLocal').addEventListener('click', () => openForm(null));
  $('cancelLocal').addEventListener('click', closeForm);
  $('localForm').addEventListener('submit', async e => {
    e.preventDefault();
    $('saveLocal').disabled = true;
    try {
      await call('SaveLanding', editing, $('localName').value, Number($('localPort').value), $('localHost').value, Number($('localTarget').value));
      await refreshState(); closeForm();
    } catch (err) { $('localProblem').textContent = message(err); $('localProblem').classList.remove('hidden'); }
    $('saveLocal').disabled = false;
  });

  $('tunnelForm').addEventListener('input', edited);
  $('addRelay').addEventListener('click', () => { const row = relayRow(); edited(); row.querySelector('input').focus(); });
  $('tunnelForm').addEventListener('submit', async e => {
    e.preventDefault();
    $('saveTunnel').disabled = true;
    try {
      await call('SaveTunnel', $('tunnelKey').value, $('tunnelMode').value, readRelays());
      resetTunnelForm(); showToast('隧道已保存');
    } catch (err) { $('tunnelProblem').textContent = message(err); $('tunnelProblem').classList.remove('hidden'); }
    $('saveTunnel').disabled = false;
    await refreshState();
  });
  $('importBtn').addEventListener('click', () => $('importFile').click());
  $('importFile').addEventListener('change', async e => {
    const file = e.target.files[0];
    if (!file) return;
    const text = await file.text();
    e.target.value = '';
    try { const done = await call('ImportTunnel', text); resetTunnelForm(); showToast(done); } catch (err) { showToast(message(err), true); }
    await refreshState();
  });
  $('exportBtn').addEventListener('click', () => call('ExportTunnel').then(saved => { if (saved) showToast('已导出。文件包含隧道密钥，请妥善保管'); }, e => showToast(message(e), true)));
  $('clearBtn').addEventListener('click', () => { resetTunnelForm(); act(call('ClearTunnel'), '隧道已清除'); });

  $('backgroundResident').addEventListener('change', e => act(call('SetBackgroundResident', e.target.checked)));
  $('automaticUpdates').addEventListener('change', e => act(call('SetAutomaticUpdates', e.target.checked)));
  $('checkUpdatesBtn').addEventListener('click', () => act(call('CheckForUpdates', true)));
  $('installUpdateBtn').addEventListener('click', () => call('InstallUpdate').catch(e => showToast(message(e), true)));
  $('doctorBtn').addEventListener('click', () => call('Doctor').then(m => showToast(m || '环境正常'), e => showToast(message(e), true)));

  $('copyLogsBtn').addEventListener('click', () => navigator.clipboard.writeText($('logView').textContent).then(() => showToast('日志已复制')));
  $('clearLogsBtn').addEventListener('click', () => act(call('ClearLogs')));
}

window.addEventListener('DOMContentLoaded', async () => {
  bind();
  if (window.runtime?.EventsOn) window.runtime.EventsOn('state', applyState);
  await refreshState();
});
