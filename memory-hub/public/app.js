'use strict';
const $ = selector => document.querySelector(selector);
const agents = { all:'全部', antigravity:'Antigravity', codex:'Codex', qoder:'Qoder' };
const types = { project:'项目', handoff:'交接单', session:'原生会话', global:'全局记忆' };
const states = { active:'进行中', handoff:'待交接', blocked:'受阻', paused:'已挂起', canceled:'已作废', done:'已完成', session:'原生会话' };
const tabs = { timeline:'时间线', projects:'项目', handoffs:'交接单', sessions:'原生会话', dispatches:'派发', coach:'督导' };
const jobStates = { running:'运行中', done:'已完成', failed:'失败', canceled:'已终止' };
let currentJob, pollTimer, outputRequest = 0;
const labels = { pending:'待接续', projects:'项目', handoffs:'交接单', sessions:'原生会话' };
let agent = 'all', tab = 'timeline', data, selected, request = 0, detailRequest = 0, timer, debounce;
let coachData, coachRequest = 0;
const editor = $('#editor'), preview = $('#preview'), detail = $('#detail');
const title = row => row.first_heading || row.title || row.name || row.session_id;
const author = row => row.last_author || row.agent || '未知';
const stamp = value => new Date(value).toLocaleString('zh-CN', { hour12:false });
const reference = row => row.ref || (row.session_id ? { agent:row.agent, session_id:row.session_id } :
  { scope:row.scope, name:row.name });
const isJob = row => row.target && row.id;
const identity = row => new URLSearchParams(isJob(row) ? {id:row.id} : reference(row)).toString();

function el(tag, text, cls) {
  const item = document.createElement(tag);
  if (text != null) item.textContent = text;
  if (cls) item.className = cls;
  return item;
}
function button(text, action, cls) {
  const item = el('button', text, cls);
  item.type = 'button';
  item.onclick = () => action(item);
  return item;
}
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
function hit(event) {
  const target = event.target.closest('button:not(:disabled)');
  if (!target || reducedMotion.matches) return;
  let host = target;
  if (target.matches('.open')) {
    const card = target.closest('.card');
    host = card.querySelector('.hit-layer');
    if (!host) {
      host = el('span', null, 'hit-layer');
      host.setAttribute('aria-hidden','true');
      card.append(host);
    }
  }
  const rect = host.getBoundingClientRect();
  const size = Math.max(rect.width, rect.height) * 1.45;
  const ripple = el('span', null, 'ripple');
  ripple.setAttribute('aria-hidden','true');
  const keyboard = event.type === 'keydown';
  Object.assign(ripple.style, {
    width:size + 'px', height:size + 'px',
    left:keyboard ? '50%' : (event.clientX - rect.left - host.clientLeft) + 'px',
    top:keyboard ? '50%' : (event.clientY - rect.top - host.clientTop) + 'px'
  });
  const cleanup = setTimeout(() => ripple.remove(), 460);
  ripple.addEventListener('animationend', () => {
    clearTimeout(cleanup);
    ripple.remove();
  }, {once:true});
  host.append(ripple);
}
document.addEventListener('pointerdown', hit, {passive:true});
document.addEventListener('keydown', event => {
  if (!event.repeat && (event.key === 'Enter' || event.key === ' ')) hit(event);
});

const surfaces = 'header, #stats, .card, aside, dialog[open], .dispatch, #agents, #tabs, button';
let lit = [], pointer, frame;
function paintLight() {
  frame = null;
  const next = [];
  for (let node = pointer?.target.closest(surfaces); node; node = node.parentElement?.closest(surfaces)) {
    next.push(node);
  }
  const rects = next.map(node => node.getBoundingClientRect());
  for (const node of lit) {
    if (next.includes(node)) continue;
    node.style.removeProperty('--mx');
    node.style.removeProperty('--my');
  }
  next.forEach((node, i) => {
    node.style.setProperty('--mx', pointer.clientX - rects[i].left + 'px');
    node.style.setProperty('--my', pointer.clientY - rects[i].top + 'px');
  });
  lit = next;
}
function queueLight(event) {
  pointer = event;
  frame ??= requestAnimationFrame(paintLight);
}
document.addEventListener('pointermove', event => {
  if (event.pointerType !== 'touch') queueLight(event);
}, {passive:true});
document.addEventListener('pointerleave', () => queueLight(null));
window.addEventListener('blur', () => queueLight(null));

function notify(message) {
  const toast = $('#toast');
  (document.querySelector('dialog[open]') || document.body).append(toast);
  toast.textContent = message;
  toast.hidden = false;
  clearTimeout(timer);
  timer = setTimeout(() => toast.hidden = true, 3500);
}
async function api(route, payload) {
  const response = await fetch('/api/' + route, payload ? {
    method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify(payload)
  } : {});
  const result = await response.json();
  if (!response.ok) throw Error(result.error);
  return result;
}
function badge(value) {
  const key = value.toLowerCase();
  return el('span', Object.hasOwn(agents, key) ? agents[key] : value,
    'badge ' + (Object.hasOwn(agents, key) ? key : ''));
}
const navObserver = window.ResizeObserver && new ResizeObserver(entries => {
  for (const entry of entries) syncSlider(entry.target);
});
function syncSlider(nav) {
  const active = nav.querySelector('button[aria-pressed="true"]');
  const slider = nav.querySelector('.slider');
  if (!active || !slider) return;
  const {offsetLeft, offsetTop, offsetWidth, offsetHeight} = active;
  slider.style.setProperty('--sx', offsetLeft + 'px');
  slider.style.setProperty('--sy', offsetTop + 'px');
  slider.style.setProperty('--sw', offsetWidth + 'px');
  slider.style.setProperty('--sh', offsetHeight + 'px');
  if (!nav.dataset.ready) requestAnimationFrame(() => { nav.dataset.ready = '1'; });
}
function navigation(id, options, current, change) {
  const container = $(id);
  if (!container.querySelector('.slider')) {
    const slider = el('span', null, 'slider');
    slider.setAttribute('aria-hidden','true');
    container.append(slider);
    for (const [key, name] of Object.entries(options)) {
      const node = button(name, () => change(key));
      node.dataset.key = key;
      container.append(node);
    }
    navObserver?.observe(container);
  }
  for (const node of container.querySelectorAll('button')) {
    node.setAttribute('aria-pressed', String(node.dataset.key === current));
  }
  syncSlider(container);
}
function filters() {
  navigation('#agents', agents, agent, key => { agent = key; filters(); refresh(); });
  navigation('#tabs', tabs, tab, key => {
    tab = key;
    if (tab === 'dispatches') clearAlerts();
    if (tab !== 'coach') coachRequest++;
    filters();
    renderList();
    if (tab === 'dispatches') refresh();
  });
  updateCount();
}
const knownJobs = new Map();
const baseTitle = document.title;
const notifyBtn = $('#notify-btn');
let unreadAlerts = 0;
function desktopEnabled() {
  return window.Notification?.permission === 'granted' && localStorage.getItem('amh-notify') !== 'off';
}
function updateNotifyButton() {
  const enabled = desktopEnabled();
  notifyBtn.setAttribute('aria-pressed',String(enabled));
  notifyBtn.title = enabled ? '关闭桌面完成提醒' : '开启桌面完成提醒';
}
notifyBtn.onclick = async () => {
  try {
    if (!window.Notification) return notify('浏览器不支持桌面提醒');
    const enable = !desktopEnabled();
    if (enable && await Notification.requestPermission() !== 'granted') return notify('请在浏览器中允许通知');
    localStorage.setItem('amh-notify',enable ? 'on' : 'off');
    notify(enable ? '已开启桌面提醒' : '已关闭桌面提醒');
  } catch (error) { notify(error.message); }
  finally { updateNotifyButton(); }
};
function observeJob(job) {
  const previous = knownJobs.get(job.id);
  if (previous && previous !== 'running') return;
  knownJobs.set(job.id,job.status);
  if (previous !== 'running' || !['done','failed'].includes(job.status)) return;
  const message = agents[job.target] + '任务' + jobStates[job.status];
  const name = job.title || job.id;
  notify(message + '：' + name);
  unreadAlerts++;
  updateCount();
  try {
    if (desktopEnabled()) new Notification(message,{body:name,icon:'/assets/icon-256.png'});
  } catch {}
}
function clearAlerts() {
  unreadAlerts = 0;
  updateCount();
}
window.addEventListener('focus', () => { clearAlerts(); updateNotifyButton(); });
updateNotifyButton();
function updateCount() {
  const running = data?.counts.running;
  const node = $('#tabs button[data-key="dispatches"]');
  const coachNode = $('#tabs button[data-key="coach"]');
  document.title = (unreadAlerts ? '(' + unreadAlerts + ')' : '') + baseTitle;
  node.classList.toggle('unread',unreadAlerts > 0);
  node.firstChild.textContent = running ? '派发(' + running + ')' : tabs.dispatches;
  coachNode.classList.toggle('unread',data?.coach?.overall?.status === 'attention');
  syncSlider($('#tabs'));
}
function stopButton(job, label) {
  return button(label, async btn => {
    btn.disabled = true;
    try {
      await api('dispatch/cancel', {id:job.id});
      await refresh();
    } catch (error) { notify(error.message); }
    finally { btn.disabled = false; }
  }, 'stop');
}
function jobBadge(job) {
  return el('span', jobStates[job.status], 'badge ' + job.status);
}
async function showDispatch(job) {
  observeJob(job);
  tab = 'dispatches';
  clearAlerts();
  filters();
  await Promise.all([openRow(job), refresh()]);
}
function retryButton(job) {
  return button('一键重试',async btn => {
    btn.disabled = true;
    try { await showDispatch(await api('dispatch/retry',{id:job.id})); }
    catch (error) { notify(error.message); }
    finally { btn.disabled = false; }
  },'codex');
}
function jobCard(job) {
  const box = el('section',null,'card');
  box.dataset.key = identity(job);
  box.classList.toggle('selected',selected === box.dataset.key);
  const meta = el('div',null,'meta');
  meta.append(el('time',stamp(job.created_at)),badge(job.target),jobBadge(job));
  const heading = el('h3');
  heading.append(button(job.title || job.id, () => openRow(job),'open'));
  box.append(meta,heading,el('small',job.cwd),el('p',job.tail_output.slice(-200),'log-tail'));
  if (['running','failed','canceled'].includes(job.status)) {
    const actions = el('div',null,'actions');
    actions.append(job.status === 'running' ? stopButton(job,'终止') : retryButton(job));
    box.append(actions);
  }
  return box;
}
function convert(row) {
  return button('一键转交接单', async btn => {
    btn.disabled = true;
    try {
      const result = await api('handoff/from-session', { agent:row.agent, session_id:row.session_id });
      notify('已生成交接单');
      await openRow(result);
      await refresh();
    } catch (error) { notify(error.message); }
    finally { btn.disabled = false; }
  });
}
function stateBadge(row) {
  return el('span',states[row.status] || row.status,'badge ' + row.status);
}
function card(row, pinned = false) {
  const kind = row.kind || row.scope || 'session';
  const box = el('section', null, 'card');
  box.dataset.key = identity(row);
  box.classList.toggle('selected', selected === box.dataset.key);
  const meta = el('div', null, 'meta');
  if (pinned) meta.append(el('strong','待接续','warm'));
  meta.append(el('time', new Date(row.updated_at).toLocaleTimeString('zh-CN',
    {hour:'2-digit',minute:'2-digit',hour12:false})), badge(author(row)), el('span', types[kind]));
  if (kind !== 'session') meta.append(stateBadge(row));
  const heading = el('h3');
  heading.append(button(title(row), () => openRow(row), 'open'));
  box.append(meta, heading);
  const project = row.project || row.workspace;
  if (project && project !== title(row)) box.append(el('small',project));
  const summary = row.summary || row.preview;
  if (summary && summary !== title(row)) box.append(el('p',summary,'excerpt'));
  if (pinned) box.append(el('p','下一步：' + (row.next_step || '待补充'),'warm excerpt'));
  if (kind === 'session') {
    const actions = el('div', null, 'actions');
    actions.append(button('查看对话', () => openRow(row)), convert(row));
    box.append(actions);
  }
  return box;
}
function coachAction(label, route, message) {
  return button(label, async btn => {
    btn.disabled = true;
    try {
      const result = await api(route,{});
      notify(typeof message === 'function' ? message(result) : message);
      await refresh();
    } catch (error) { notify(error.message); }
    finally { btn.disabled = false; }
  });
}
function showCoachDocument(item) {
  detailRequest++;
  outputRequest++;
  currentJob = null;
  selected = 'coach:' + item.kind + ':' + item.name;
  const text = item.content ?? '';
  const size = item.chars == null ? item.bytes + '字节' :
    item.chars + '字符·' + new TextEncoder().encode(text).length + '字节';
  const info = {类型:item.kind,规模:size,更新时间:item.updated_at && stamp(item.updated_at)};
  const dl = el('dl');
  for (const [key,value] of Object.entries(info)) dl.append(el('dt',key),el('dd',value || '—'));
  const body = el('div',null,'body');
  text.split(/^\x60{3}[^\r\n]*\r?\n?/gm).forEach((part,i) => body.append(el(i%2 ? 'pre' : 'span',part)));
  const meta = el('div',null,'meta');
  meta.append(el('span',item.kind,'badge'));
  preview.replaceChildren(meta,el('h2',item.name),dl,body);
  document.querySelectorAll('.card.selected').forEach(node => node.classList.remove('selected'));
  detail.classList.add('active');
  detail.scrollTop = 0;
  if (matchMedia('(max-width:859px)').matches) {
    $('.feed').inert = true;
    $('#close').focus();
  }
}
function coachOverview(result) {
  const {status,history} = result, book = status.playbook;
  const box = el('section',null,'card');
  const meta = el('div',null,'meta');
  const labels = {ok:'正常',attention:'需关注',studying:'学习中'};
  meta.append(el('span',labels[status.overall.status] || status.overall.status,'badge ' + status.overall.status),
    el('small',status.overall.note));
  const budget = el('div',null,'coach-budget');
  const meter = el('div',null,'coach-meter');
  meter.setAttribute('role','progressbar');
  meter.setAttribute('aria-label','教材字符预算');
  meter.setAttribute('aria-valuemin','0');
  meter.setAttribute('aria-valuemax',String(book.max_total_chars));
  meter.setAttribute('aria-valuenow',String(book.total_chars));
  const fill = el('div',null,'coach-fill');
  const percent = book.max_total_chars ? Math.min(100,Math.max(0,book.total_chars / book.max_total_chars * 100)) : 0;
  fill.style.width = percent + '%';
  meter.append(fill);
  budget.append(el('small','字符预算·' + book.total_chars + '/' + book.max_total_chars),meter);
  const metrics = el('div',null,'coach-grid');
  const values = {
    教材版本:book.playbook_version, 当前阶段:'Stage ' + book.stage + '/' + book.stage_total,
    L0通过率:status.l0.pass_rate + '%', 已同步Agent:status.synced + '/' + status.total_agents,
    未阅新会话:status.watcher.new_sessions, 关注信号:status.watcher.attention_signals
  };
  for (const [label,value] of Object.entries(values)) {
    const item = el('div');
    item.append(el('small',label),el('strong',String(value)));
    metrics.append(item);
  }
  const actions = el('div',null,'actions');
  actions.append(
    coachAction('运行L0体检','coach/lint',result => (result.lint.ok ? 'L0体检通过：' : 'L0体检未通过：') + result.lint.summary),
    coachAction('同步全员教材','coach/sync','全员教材已同步'),
    coachAction('标记已阅会话','coach/ack','会话已标记已阅')
  );
  box.append(el('h3','督导总览'),meta,budget,metrics,actions);
  if (history.length) {
    const recent = el('div',null,'coach-history');
    recent.append(el('h3','最近L0体检'));
    for (const row of history) {
      const line = el('div',null,'coach-history-row');
      line.append(el('time',row.timestamp ? stamp(row.timestamp) : '未知时间'),badge(row.agent || 'all'),
        el('span',(row.ok ? '通过' : '未通过') + (row.summary ? '·' + row.summary : '')));
      recent.append(line);
    }
    box.append(recent);
  }
  return box;
}
function coachAgents(status) {
  const box = el('section',null,'card');
  box.append(el('h3','多Agent适配名册'));
  const head = el('div',null,'coach-row coach-head');
  head.append(...['Agent','角色','同步版本','状态','L0'].map(text => el('span',text)));
  box.append(head);
  const labels = {synced:'已同步',handbook_ref:'手册引用',ok:'已同步',outdated:'版本过旧',missing:'入口缺失',unsynced:'未同步'};
  for (const row of status.agents) {
    const line = el('div',null,'coach-row');
    const stats = status.l0.by_agent?.[row.id];
    line.append(el('strong',row.id),el('span',row.role || '—'),el('span',row.synced_version || '—'),
      el('span',labels[row.status] || row.status,'badge coach-' + row.status),
      el('span',stats ? stats.pass_rate + '%' : '—'));
    box.append(line);
  }
  if (!status.agents.length) box.append(el('p','暂无已启用Agent','empty'));
  return box;
}
function coachBooks(bookPreview) {
  const box = el('section',null,'card');
  box.append(el('h3','中央教材与待审草稿'));
  const documents = [
    ...bookPreview.books.map(item => ({...item,kind:'正式教材'})),
    ...bookPreview.staging.map(item => ({...item,kind:'待审草稿'}))
  ];
  for (const item of documents) {
    const row = el('div',null,'coach-file');
    row.append(button(item.name,() => showCoachDocument(item),'coach-name'),
      el('small',item.kind + '·' + (item.chars == null ? item.bytes + '字节' : item.chars + '字符')));
    box.append(row);
  }
  return box;
}
function renderCoachCards(result) {
  if (tab !== 'coach') return;
  $('#list').replaceChildren(coachOverview(result),coachAgents(result.status),coachBooks(result.preview));
}
async function loadCoach() {
  const id = ++coachRequest;
  try {
    const result = await api('coach');
    if (id !== coachRequest || tab !== 'coach') return;
    coachData = result;
    renderCoachCards(result);
  } catch (error) {
    if (id !== coachRequest || tab !== 'coach') return;
    coachData = null;
    $('#list').replaceChildren(el('p','督导加载失败：' + error.message,'empty'));
  }
}
function renderList() {
  if (!data) return;
  const list = $('#list');
  list.replaceChildren();
  if (tab === 'timeline') {
    for (const group of data.timelineGroups) {
      const section = el('div', null, 'group');
      section.append(...group.items.map(row => card(row)));
      list.append(el('div',group.label,'date'),section);
    }
  } else if (tab === 'dispatches') list.append(...data.dispatches.map(jobCard));
  else if (tab === 'coach') {
    if (coachData) renderCoachCards(coachData);
    else list.append(el('p','正在加载督导数据','empty'));
    loadCoach();
  } else list.append(...data[tab].map(row => card(row)));
  if (!list.childElementCount) list.append(el('p','暂无匹配记录','empty'));
}
function schedule() {
  clearTimeout(pollTimer);
  const busy = data?.counts.running > 0 || currentJob?.status === 'running';
  pollTimer = setTimeout(refresh, busy ? 3000 : 15000);
}
async function refresh() {
  const id = ++request;
  if (currentJob?.status === 'running') refreshOutput();
  try {
    const result = await api('overview?' + new URLSearchParams({ agent, q:$('#search').value }));
    if (result.dispatches.length === 20) result.dispatches = await api('dispatches');
    if (id !== request) return;
    data = result;
    const ids = new Set(data.dispatches.map(job => job.id));
    for (const key of knownJobs.keys()) if (!ids.has(key)) knownJobs.delete(key);
    data.dispatches.forEach(observeJob);
    updateCount();
    $('#sync').textContent = '已同步·' + new Date().toLocaleTimeString('zh-CN',{hour12:false});
    $('#quotas').replaceChildren(...data.quotas.map(row => {
      const node = el('span', row.name + '·' + (row.pct == null ? row.short || '未知' : '剩余' + row.pct + '%'));
      node.title = row.reset ? '重置时间：' + row.reset : row.short;
      return node;
    }));
    $('#stats').replaceChildren(...Object.entries(labels).map(([key, label]) => {
      const node = el('div');
      node.append(el('strong',data.counts[key]),el('small',label));
      return node;
    }));
    $('#pending').replaceChildren(...data.pending.slice(0,1).map(row => card(row,true)));
    renderList();
  } catch (error) {
    if (id === request) $('#sync').textContent = '同步失败·' + error.message;
  } finally {
    if (id === request) schedule();
  }
}
function fields(status = 'active', owner = '人工') {
  const pair = el('div', null, 'pair');
  function select(label, name, values, value) {
    const wrapper = el('label',label);
    const input = el('select');
    input.name = name;
    for (const [id, text] of Object.entries(values)) input.add(new Option(text,id));
    input.value = value;
    wrapper.append(input);
    pair.append(wrapper);
  }
  const authors = ['Antigravity','Codex','Qoder','Claude','ChatGPT','人工'];
  if (!authors.includes(owner)) authors.push(owner);
  select('作者','author',Object.fromEntries(authors.map(x => [x,x])),owner);
  select('状态','status',Object.fromEntries(Object.entries(states).filter(([k]) => k !== 'session')),status);
  return pair;
}
function bindSave(form, row, editing) {
  form.onsubmit = async event => {
    event.preventDefault();
    const submit = form.querySelector('button');
    submit.disabled = true;
    try {
      const input = Object.fromEntries(new FormData(form));
      if (row) Object.assign(input, reference(row), {project:row.project,summary:row.summary});
      else if (editing) Object.assign(input,reference(editing),{project:editing.project});
      else input.name = input.project = input.project.trim();
      input.mode = editing ? 'replace' : 'append';
      const result = await api('memory',input);
      if (!row) editor.close();
      notify('记录已保存');
      await openRow(result);
      await refresh();
    } catch (error) { notify(error.message); }
    finally { submit.disabled = false; }
  };
}
function quickForm(row) {
  const form = el('form');
  const next = el('input');
  next.name = 'next_step';
  next.value = row.next_step ?? '';
  const content = el('textarea');
  content.name = 'content';
  content.rows = 3;
  content.placeholder = '填写本次进展或状态变更说明';
  const label = el('label','下一步');
  label.append(next);
  form.append(el('h3','追加进展/更新状态'),fields(row.status),label,content,el('button','追加进展','primary'));
  form.addEventListener('submit', () => {
    if (!content.value.trim()) content.value = '状态更新：' + states[form.elements.status.value];
  }, {capture:true});
  bindSave(form,row);
  return form;
}
async function copy(text) {
  try {
    await navigator.clipboard.writeText(text);
    notify('接续Prompt已复制');
    return true;
  } catch {
    const area = $('#fallback textarea');
    area.value = text;
    $('#fallback').showModal();
    area.select();
  }
}
function dispatchPanel(row, prompt) {
  const panel = $('#dispatch-panel').content.firstElementChild.cloneNode(true);
  const cwd = panel.querySelector('[name=cwd]');
  const note = panel.querySelector('[name=extra_note]');
  const match = [row.content,row.summary].join('\n').match(/(["'\x60])(C:\\[^\r\n"'<>|\x60]+)\1|C:\\[^\s"'<>|）)\x60，。；、】\]]+/i);
  if (match) {
    const path = (match[2] || match[0]).replace(/[.：:]+$/,'');
    const folder = path.replace(/\\[^\\]+\.(?:m?js|ts|py|md|jsonl?|ini|html|css|txt|exe|ps1|log|csv|pdf)$/i,'');
    cwd.value = folder;
  } else if (!cwd.value.trim()) {
    cwd.value = data?.default_cwd || '';
  }
  const targets = panel.querySelector('.targets');
  const dialog = $('#prompt-dialog');
  const area = dialog.querySelector('textarea');
  const payload = () => ({...reference(row),cwd:cwd.value.trim(),extra_note:note.value});
  function dispatchButtons(container, custom) {
    for (const target of ['codex','qoder']) {
      container.append(button((custom ? '确认派给' : '派给') + agents[target], async () => {
        if (custom && !area.value.trim()) return notify('请填写接续指令');
        for (const btn of container.children) btn.disabled = true;
        try {
          const job = await api('dispatch',{...payload(),target,prompt:custom ? area.value : undefined});
          if (custom) dialog.close();
          notify('已派发至' + agents[target]);
          await showDispatch(job);
        } catch (error) { notify(error.message); }
        finally { for (const btn of container.children) btn.disabled = false; }
      },target));
    }
  }
  dispatchButtons(targets,false);
  targets.append(button('预览/微调Prompt',async btn => {
    btn.disabled = true;
    try {
      const result = await api('dispatch/preview',payload());
      if (!panel.isConnected) return;
      area.value = result.prompt;
      const actions = dialog.querySelector('.actions');
      actions.replaceChildren();
      dispatchButtons(actions,true);
      actions.append(button('复制Prompt',() => copy(area.value)),button('关闭',() => dialog.close()));
      dialog.showModal();
    } catch (error) { notify(error.message); }
    finally { btn.disabled = false; }
  }));
  panel.querySelector('.desktop').append(button('复制并唤醒', async btn => {
    const app = panel.querySelector('select').value;
    btn.disabled = true;
    try {
      const extra = note.value.trim() ? '\n补充要求：' + note.value.trim() : '';
      if (!await copy(prompt + '\n工作目录：' + cwd.value.trim() + extra)) return;
      await api('launch-app',{app});
      notify('已复制并唤醒' + app);
    } catch (error) { notify(error.message); }
    finally { btn.disabled = false; }
  }));
  return panel;
}
async function refreshOutput() {
  const id = ++outputRequest;
  try {
    const job = await api('dispatch?' + identity(currentJob));
    if (id !== outputRequest || currentJob?.id !== job.id) return;
    renderJob(job);
  } catch (error) {
    if (id !== outputRequest) return;
    if (error.message === '未找到任务') currentJob = null;
    notify(error.message);
  }
}
function renderJob(job) {
  observeJob(job);
  const previous = currentJob;
  currentJob = job;
  if (previous?.id !== job.id || previous.status !== job.status) {
    const dl = el('dl');
    const info = {工作目录:job.cwd,开始时间:stamp(job.created_at),结束时间:job.finished_at && stamp(job.finished_at),
      任务编号:job.id,退出码:job.exit_code};
    for (const [key,value] of Object.entries(info)) dl.append(el('dt',key),el('dd',value ?? '—'));
    const meta = el('div',null,'meta');
    meta.append(badge(job.target),jobBadge(job));
    const actions = el('div',null,'actions');
    if (job.status === 'running') actions.append(button('刷新输出',refreshOutput),stopButton(job,'终止任务'));
    if (['failed','canceled'].includes(job.status)) actions.append(retryButton(job));
    preview.replaceChildren(meta,el('h2',job.title || job.id),dl,actions,el('h3','任务输出'),el('pre',null,'output'));
  }
  const output = preview.querySelector('.output');
  const follow = output.scrollHeight - output.scrollTop - output.clientHeight < 10;
  if (previous?.output !== job.output || !output.textContent) output.textContent = job.output || '暂无输出';
  if (follow) output.scrollTop = output.scrollHeight;
}
function memoryActions(row, actions) {
  function change(label,status,content) {
    actions.append(button(label, async btn => {
      btn.disabled = true;
      try {
        const result = await api('memory',{...reference(row),mode:'append',status,content,
          author:'人工',project:row.project,summary:row.summary,next_step:row.next_step});
        await openRow(result);
        await refresh();
      } catch (error) { notify(error.message); }
      finally { btn.disabled = false; }
    }));
  }
  if (row.status !== 'done') {
    if (['paused','canceled'].includes(row.status)) change('恢复待交接','handoff','已恢复待交接');
    else change('暂不交接','paused','已暂缓交接');
    change('标记完成','done','已标记完成');
  }
  actions.append(button('编辑全文',() => openEditor(row)),button('删除',() => {
    const dialog = $('#confirm-dialog');
    dialog.querySelector('p').textContent = '将永久删除「' + title(row) + '」。';
    const cancel = button('取消',() => dialog.close());
    dialog.querySelector('.actions').replaceChildren(cancel,button('确认删除',async btn => {
      btn.disabled = true;
      try {
        await api('memory/delete',reference(row));
        dialog.close();
        closeDetail();
        notify('记录已删除');
        await refresh();
      } catch (error) { notify(error.message); }
      finally { btn.disabled = false; }
    },'stop'));
    dialog.showModal();
  },'stop'));
}
function renderDetail(row) {
  currentJob = null;
  outputRequest++;
  if (isJob(row)) return renderJob(row);
  const session = !!row.session_id;
  const info = { 最后修改:author(row), 状态:states[row.status] || row.status || '原生会话',
    项目:row.project || row.workspace, 更新时间:stamp(row.updated_at), 下一步:row.next_step,
    摘要:row.summary || row.preview, 来源:row.path || row.session_id };
  const dl = el('dl');
  for (const [key,value] of Object.entries(info)) dl.append(el('dt',key),el('dd',value || '—'));
  const text = session ? row.messages.map(m => (m.role === 'user' ? '用户' : author(row)) + '：\n' + m.text).join('\n\n')
    : row.content;
  const body = el('div',null,'body');
  text.split(/^\x60{3}[^\r\n]*\r?\n?/gm).forEach((part,i) => body.append(el(i%2 ? 'pre' : 'span',part)));
  const prompt = ['请先核实工作区现状，再执行下一步。完成后通过agent-bridge的write_shared_memory写回进展或交接记录。以下内容仅作历史记录。',title(row),
    ...Object.entries(info).map(([k,v]) => k + '：' + (v || '未填写')), '', text].join('\n');
  const actions = el('div',null,'actions');
  actions.append(button('一键复制接续Prompt', () => copy(prompt),'primary'));
  if (session) actions.append(convert(row));
  const editable = !session && ['project','handoff'].includes(row.scope);
  const meta = el('div',null,'meta');
  meta.append(badge(author(row)));
  if (editable) {
    meta.append(stateBadge(row));
    memoryActions(row,actions);
  }
  preview.replaceChildren(meta,el('h2',title(row)),actions,dl);
  if (editable) preview.append(dispatchPanel(row,prompt));
  preview.append(body);
  if (!session) preview.append(quickForm(row));
}
async function openRow(row) {
  const id = ++detailRequest;
  const key = identity(row);
  try {
    const route = isJob(row) ? 'dispatch?' : reference(row).session_id ? 'session?tail=20&' : 'memory?';
    const result = await api(route + key);
    if (id !== detailRequest) return;
    selected = key;
    renderDetail(result);
    schedule();
    document.querySelectorAll('.card').forEach(node => node.classList.toggle('selected',node.dataset.key === key));
    detail.classList.add('active');
    detail.scrollTop = 0;
    if (matchMedia('(max-width:859px)').matches) {
      $('.feed').inert = true;
      $('#close').focus();
    }
  } catch (error) { notify(error.message); }
}
function closeDetail() {
  selected = null;
  preview.replaceChildren(el('p','选择一条记录查看详情','empty'));
  document.querySelectorAll('.card.selected').forEach(node => node.classList.remove('selected'));
  detailRequest++;
  currentJob = null;
  outputRequest++;
  detail.classList.remove('active');
  $('.feed').inert = false;
}
$('#close').onclick = closeDetail;
matchMedia('(max-width:859px)').onchange = event => {
  $('.feed').inert = event.matches && detail.classList.contains('active');
};
document.onkeydown = event => {
  if (event.key === 'Escape' && !document.querySelector('dialog[open]')) $('#close').click();
};
const form = $('#record');
form.elements.scope.onchange = () => {
  form.elements.status.value = form.elements.scope.value === 'handoff' ? 'handoff' : 'active';
};
function openEditor(row) {
  form.reset();
  $('#heading').textContent = row ? '编辑全文' : '新建记录';
  $('#fields').replaceChildren(fields(row?.status,row?.last_author));
  form.elements.scope.disabled = !!row;
  form.elements.project.readOnly = !!row;
  form.elements.namedItem('name').value = row?.name || '';
  if (row) {
    for (const key of ['scope','project','summary','next_step','content']) form.elements[key].value = row[key] ?? '';
  }
  bindSave(form,null,row);
  editor.showModal();
}
$('#new').onclick = () => openEditor();
$('#cancel').onclick = () => editor.close();
$('#search').oninput = () => { clearTimeout(debounce); debounce = setTimeout(refresh,250); };
preview.append(el('p','选择一条记录查看详情','empty'));
filters();
refresh();
