import fs from 'node:fs';
import { randomUUID } from 'node:crypto';
import http from 'node:http';
import { readFile } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { once } from 'node:events';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { buildHandoffPrompt, createDispatcher, launchDesktopApp, validateApp } from './dispatch.mjs';
import { logLine } from './log.mjs';

const runFile = promisify(execFile);

const lib = process.env.AMH_BRIDGE_LIB ? pathToFileURL(path.resolve(process.env.AMH_BRIDGE_LIB) + path.sep) : new URL('./bridge/lib/', import.meta.url);
const { listSharedMemory, getTimeline, readSharedMemory, writeSharedMemory, deleteSharedMemory, createHandoffFromSession } =
  await import(new URL('memory.mjs', lib));
const { listRecentSessions, readSession } = await import(new URL('sessions.mjs', lib));
const coachDir = process.env.AMH_COACH_DIR || path.join(os.homedir(), '.agents', 'coach');
let coach = null, coachLint = null;
try {
  if (fs.existsSync(coachDir)) {
    coach = await import(pathToFileURL(path.join(coachDir, 'coach-monitor.mjs')));
    coachLint = await import(pathToFileURL(path.join(coachDir, 'lint-delivery.mjs')));
  }
} catch {
  coach = null;
  coachLint = null;
}
const defaultQuota = fileURLToPath(new URL('../data/quota-cache.ini', import.meta.url));
const defaultCache = fileURLToPath(new URL('../data/memory-cache.ini', import.meta.url));
const defaultAppsIni = fileURLToPath(new URL('../data/apps.ini', import.meta.url));
const defaultCwd = process.env.AMH_DEFAULT_CWD || os.homedir();
const local = '127.0.0.1';
const assets = new Map([
  ['/', ['index.html', 'text/html; charset=utf-8']],
  ['/memory-hub', ['index.html', 'text/html; charset=utf-8']],
  ['/memory-hub/', ['index.html', 'text/html; charset=utf-8']],
  ['/assets/app.css', ['app.css', 'text/css; charset=utf-8']],
  ['/assets/app.js', ['app.js', 'text/javascript; charset=utf-8']],
  ['/assets/icon-256.png', ['icon-256.png', 'image/png']],
  ['/favicon.ico', ['favicon.ico', 'image/x-icon']],
  ['/manifest.webmanifest', ['manifest.webmanifest', 'application/manifest+json; charset=utf-8']],
]);

function isPending(row) {
  return !['done', 'paused', 'canceled'].includes(row.status) &&
    (['handoff', 'blocked'].includes(row.status) || row.next_step);
}

function jobCounts(jobs) {
  return {
    running: jobs.filter(job => job.status === 'running').length,
    failed: jobs.filter(job => job.status === 'failed').length,
  };
}

async function quotas(file) {
  try {
    const bytes = await readFile(file);
    const ini = new TextDecoder(bytes[0] === 255 ? 'utf-16le' : 'utf-8', { fatal: true }).decode(bytes);
    const sections = new Map();
    let current;
    for (const raw of ini.split(/\r?\n/)) {
      const line = raw.trim();
      if (!line || /^[;#]/.test(line)) continue;
      const header = line.match(/^\[([^\]]+)\]$/);
      if (header) {
        current = Object.create(null);
        sections.set(header[1].trim(), current);
      } else {
        const split = line.indexOf('=');
        if (split < 1) return [];
        if (current) current[line.slice(0, split).trim().toLowerCase()] = line.slice(split + 1).trim();
      }
    }
    return [...sections].filter(([name, row]) => Object.keys(row).length &&
      (/^(codex|antigravity)$/i.test(name) || 'short' in row))
      .map(([name, row]) => {
        const pct = Number.parseFloat(row.pct ?? row.short?.match(/(\d+(?:\.\d+)?)%/)?.[1]);
        return { name, ok: /^(1|true|yes|ok)$/i.test(row.ok ?? String(!!row.short)),
          short: row.short ?? '', pct: Number.isFinite(pct) ? pct : null,
          reset: row.reset ?? '', updated_at: row.updated_at ?? '' };
      });
  } catch { return []; }
}

function localDate(date) {
  return [date.getFullYear(), date.getMonth() + 1, date.getDate()]
    .map(n => String(n).padStart(2, '0')).join('-');
}

async function overview({ q = '', agent = 'all' }, file, dispatcher, coachStatus = null) {
  agent = agent.toLowerCase() || 'all';
  const words = q.toLowerCase().split(/\s+/).filter(Boolean);
  function matches(row) {
    const value = [row.title, row.first_heading, row.name, row.ref?.name, row.project,
      row.summary, row.preview, row.next_step, row.last_author, row.agent, row.workspace].join('\n').toLowerCase();
    return words.every(word => value.includes(word));
  }
  const memory = listSharedMemory({ scope: 'all', limit: 60 })
    .filter(row => (agent === 'all' || row.last_author.toLowerCase() === agent) && matches(row));
  const projects = memory.filter(row => row.scope === 'project');
  const handoffs = memory.filter(row => row.scope === 'handoff');
  const timeline = getTimeline({ limit: 60, agent, include_sessions: true }).filter(matches);
  const sessions = listRecentSessions({ agent, limit: 24 }).filter(matches);
  const now = new Date();
  const today = localDate(now);
  now.setDate(now.getDate() - 1);
  const yesterday = localDate(now);
  const groups = Object.groupBy(timeline, row => row.date || localDate(new Date(row.updated_at)));
  const timelineGroups = Object.keys(groups).sort().reverse().map(date => ({
    date, label: date === today ? '今天' : date === yesterday ? '昨天' : date,
    items: groups[date].sort((a, b) => b.updated_at.localeCompare(a.updated_at)),
  }));
  const pending = memory.filter(isPending);
  const quotaRows = await quotas(file);
  const jobs = dispatcher.list();
  return { default_cwd: defaultCwd, projects, handoffs, timelineGroups, sessions, quotas:quotaRows, pending, dispatches:jobs.slice(0,20),
    counts: { projects: projects.length, handoffs: handoffs.length, sessions: sessions.length, pending: pending.length,
      ...jobCounts(jobs) }, coach:coachStatus };
}

function check(condition, message, status = 400) {
  if (!condition) throw Object.assign(new Error(message), { status });
}

function checkLocal(req) {
  const host = /^(?:localhost|127\.0\.0\.1)(?::(\d{1,5}))?$/i.exec(req.headers.host);
  check(host && Number(host[1] ?? 0) <= 65535, '拒绝外部主机', 403);
  for (const key of ['origin', 'referer']) {
    const value = req.headers[key];
    if (value === undefined) continue;
    check(/^https?:\/\/(?:localhost|127\.0\.0\.1)(?::\d{1,5})?(?:\/|$)/i.test(value)
      && URL.canParse(value), '拒绝外部来源', 403);
  }
}

async function body(req) {
  check(/^application\/json(?:\s*;|$)/i.test(req.headers['content-type']), '请求格式须为JSON', 415);
  const max = 256 * 1024;
  check(!(Number(req.headers['content-length']) > max), '请求体过大', 413);
  let size = 0;
  const chunks = [];
  for await (const chunk of req.iterator({ destroyOnReturn: false })) {
    size += chunk.length;
    check(size <= max, '请求体过大', 413);
    chunks.push(chunk);
  }
  let data;
  try { data = JSON.parse(Buffer.concat(chunks).toString()); }
  catch { check(false, 'JSON格式错误'); }
  check(data && typeof data === 'object' && !Array.isArray(data), '需要JSON对象');
  for (const key of ['scope','name','content','author','summary','status','project','next_step','mode','agent','session_id',
    'target','cwd','prompt','extra_note','id','app']) {
    check(data[key] === undefined || typeof data[key] === 'string', '参数类型错误：' + key);
  }
  return data;
}

function errorStatus(error) {
  if (error.status) return error.status;
  if (error.code === 'ENOENT' || /^(Session not found|No handoff found|No recent session|not found)/i.test(error.message)) return 404;
  if (/^(Cannot delete|Invalid|Unknown tool|Choose one|Ambiguous|Symbolic links|Memory path)|must be/i.test(error.message)) return 400;
  return 500;
}

export function createServer({ port = Number(process.env.AMH_PORT ?? 47891), host = local,
  dispatchRunner, appLauncher, appsIniPath, sessionsDir,
  cacheFile = process.env.AMH_CACHE_FILE ?? defaultCache,
  quotaFile = process.env.AMH_QUOTA_FILE || defaultQuota,
  coachRoot = process.env.AMH_COACH_ROOT || path.join(os.homedir(), '.agents') } = {}) {
  const dispatcher = createDispatcher({ runner:dispatchRunner, sessionsDir, onChange:syncMemoryCache });
  const manifestFile = path.join(coachRoot, 'playbook', 'manifest.json');
  const coachAvailable = () => Boolean(coach && coachLint && fs.existsSync(manifestFile));
  function safeCoachStatus(jobs = dispatcher.list()) {
    if (!coachAvailable()) return null;
    try {
      return coach.collectCoachStatus({ root:coachRoot,
        studying:jobs.some(job => job.status === 'running' && /coach|playbook|staging/i.test(job.title || '')) });
    } catch { return null; }
  }
  function readCoachPreview() {
    const preview = coach.readPlaybookPreview({ root:coachRoot });
    const staging = path.join(coachRoot, 'playbook', 'staging');
    return { ...preview, staging:preview.staging.map(item => ({ ...item,
      content:fs.readFileSync(path.join(staging, item.name), 'utf8') })) };
  }
  function readCoachHistory() {
    try {
      const rows = JSON.parse(fs.readFileSync(path.join(coachRoot, 'coach', 'l0-history.json'), 'utf8'));
      return Array.isArray(rows) ? rows.slice(-10).reverse() : [];
    } catch (error) {
      if (error.code === 'ENOENT') return [];
      throw error;
    }
  }
  function syncMemoryCache() {
    if (!cacheFile) return;
    const temp = cacheFile + '.tmp.' + randomUUID();
    try {
      const memory = listSharedMemory({ scope:'all', limit:60 });
      const pending = memory.filter(isPending);
      const handoffs = memory.filter(row => row.scope === 'handoff');
      const latest = pending[0] ?? handoffs[0];
      const jobs = dispatcher.list();
      const meta = {
        ok:1, updated_at:new Date().toTimeString().slice(0,8),
        pending:pending.length, ...jobCounts(jobs), handoffs:handoffs.length,
        projects:memory.filter(row => row.scope === 'project').length,
        latest_title:latest?.first_heading || latest?.name,
        latest_author:latest?.last_author, latest_status:latest?.status, latest_next:latest?.next_step,
        latest_job_title:jobs[0]?.title, latest_job_target:jobs[0]?.target, latest_job_status:jobs[0]?.status,
      };
      const clean = value => Array.from(String(value ?? '').replace(/[\r\n\u2028\u2029\0]+/g,' ').trim()).slice(0,120).join('');
      const lines = Object.entries(meta).map(([key,value]) => key + '=' + clean(value));
      const coachStatus = safeCoachStatus(jobs);
      const coachSection = coachStatus ? '\r\n' + coach.formatCoachIniSection(coachStatus) : '';
      fs.writeFileSync(temp, ['[Meta]', ...lines, ''].join('\r\n') + coachSection, {flag:'wx', encoding:'utf8'});
      fs.renameSync(temp, cacheFile);
    } catch (error) {
      try { fs.rmSync(temp, {force:true}); } catch {}
      console.warn('记忆缓存同步失败', error.message);
    }
  }
  check(host === local, '仅允许本机监听');
  check(Number.isInteger(port) && port >= 0 && port <= 65535, '端口无效');
  const server = http.createServer(async (req, res) => {
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Content-Security-Policy', "default-src 'self'; frame-ancestors 'none'; base-uri 'none'; object-src 'none'");
    function json(data, status = 200) {
      res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify(data));
    }
    try {
      checkLocal(req);
      const [route, query] = req.url.split(/\?(.*)/s);
      const args = Object.fromEntries(new URLSearchParams(query));
      if (req.method === 'GET') {
        if (assets.has(route)) {
          const [file, type] = assets.get(route);
          const bytes = await readFile(new URL('./public/' + file, import.meta.url));
          res.writeHead(200, { 'Content-Type': type });
          return res.end(bytes);
        }
        if (route === '/api/health') return json({ ok: true, pid: process.pid,
          port: server.address().port, updated_at: new Date().toISOString() });
        if (route === '/api/overview') return json(await overview(args, quotaFile, dispatcher, safeCoachStatus()));
        if (route === '/api/coach') {
          check(coachAvailable(), '督导未启用', 404);
          const status = safeCoachStatus();
          check(status, '督导状态不可用', 404);
          return json({ ok:true, status, preview:readCoachPreview(), history:readCoachHistory() });
        }
        if (route === '/api/dispatches') return json(dispatcher.list());
        if (route === '/api/dispatch') {
          check(args.id?.trim(), '缺少任务编号');
          const job = dispatcher.get(args.id);
          check(job, '未找到任务', 404);
          return json(job);
        }
        if (route === '/api/memory') {
          check(args.scope, '缺少作用域');
          return json(readSharedMemory({ scope: args.scope, name: args.name }));
        }
        if (route === '/api/session') {
          check(args.agent && args.session_id, '缺少会话参数');
          const tail = args.tail || '20';
          check(/^\d+$/.test(tail) && Number.isSafeInteger(Number(tail)), 'tail必须为非负整数');
          return json(readSession({ agent: args.agent.toLowerCase(), session_id: args.session_id,
            tail: Number(tail), max_chars: 12000 }));
        }
      }
      if (req.method === 'POST' && route === '/api/coach/lint') {
        check(coachAvailable(), '督导未启用', 404);
        await body(req);
        const lint = coachLint.runQuickLint({ root:coachRoot, agent:'all', record:true,
          playbook:path.join(coachRoot, 'playbook'), history:path.join(coachRoot, 'coach', 'l0-history.json') });
        syncMemoryCache();
        return json({ ok:true, lint, status:safeCoachStatus() });
      }
      if (req.method === 'POST' && route === '/api/coach/sync') {
        check(coachAvailable(), '督导未启用', 404);
        await body(req);
        const { stdout: output } = await runFile(process.execPath,
          [path.join(coachRoot, 'adapters', 'sync-adapters.mjs'), 'sync'],
          { windowsHide:true, encoding:'utf8', signal:AbortSignal.timeout(15000) });
        syncMemoryCache();
        return json({ ok:true, output, status:safeCoachStatus() });
      }
      if (req.method === 'POST' && route === '/api/coach/ack') {
        check(coachAvailable(), '督导未启用', 404);
        await body(req);
        coach.ackWatchedSessions({ root:coachRoot });
        syncMemoryCache();
        return json({ ok:true, status:safeCoachStatus() });
      }
      if (req.method === 'POST' && route === '/api/dispatch/retry') {
        const { id } = await body(req);
        check(id?.trim(), '缺少任务编号');
        const job = dispatcher.retry(id);
        check(job, '未找到任务', 404);
        return json(job, 202);
      }
      if (req.method === 'POST' && ['/api/dispatch','/api/dispatch/preview'].includes(route)) {
        const data = await body(req);
        const { target, cwd = defaultCwd, scope, name } = data;
        const record = scope && name ? readSharedMemory({ scope, name }) : null;
        const preview = route === '/api/dispatch/preview';
        const prompt = !preview && record && data.prompt?.trim() ? data.prompt.trim()
          : buildHandoffPrompt({ record, prompt:data.prompt, extraNote:data.extra_note });
        if (preview) return json({ prompt });
        return json(dispatcher.start({ target, cwd, scope, name, prompt, project:record?.project,
          title:record?.first_heading || record?.title || name || data.prompt?.trim().split(/\r?\n/)[0].slice(0,80) }), 202);
      }
      if (req.method === 'POST' && route === '/api/dispatch/cancel') {
        const { id } = await body(req);
        const job = dispatcher.cancel(id);
        check(job, '未找到任务', 404);
        return json(job);
      }
      if (req.method === 'POST' && route === '/api/launch-app') {
        const { app } = await body(req);
        validateApp(app);
        if (appLauncher) await appLauncher(app);
        else await launchDesktopApp(app, appsIniPath ?? defaultAppsIni);
        return json({ ok:true, app });
      }
      if (req.method === 'POST' && route === '/api/memory') {
        const data = await body(req);
        check(data.scope && data.content?.trim(), '请填写作用域和正文');
        const result = writeSharedMemory(data);
        syncMemoryCache();
        return json(result);
      }
      if (req.method === 'POST' && route === '/api/memory/delete') {
        const { scope, name } = await body(req);
        check(scope && name, '请填写作用域和名称');
        const result = deleteSharedMemory({ scope, name });
        syncMemoryCache();
        return json(result);
      }
      if (req.method === 'POST' && route === '/api/handoff/from-session') {
        const data = await body(req);
        check(data.agent?.trim(), '请选择来源Agent');
        const result = createHandoffFromSession({ ...data, agent: data.agent.toLowerCase() });
        syncMemoryCache();
        return json(result);
      }
      json({ error: '未找到资源' }, 404);
    } catch (error) {
      req.resume();
      const status = errorStatus(error);
      if (status >= 500) {
        logLine('request ' + req.method + ' ' + req.url + ' failed: ' + (error.stack || error.message));
        return json({ error: '服务器内部错误' }, status);
      }
      json({ error: error.message }, status);
    }
  });
  server.once('listening', () => {
    syncMemoryCache();
    const timer = setInterval(syncMemoryCache, 10000);
    timer.unref();
    server.on('close', () => clearInterval(timer));
  });
  server.on('error', error => logLine('server error: ' + (error.code || '') + ' ' + error.message));
  return server.listen(port, host);
}

if (import.meta.main) {
  const test = process.argv.includes('--selftest');
  const index = process.argv.indexOf('--port');
  const server = createServer({ cacheFile:test ? null : undefined,
    coachRoot:test ? path.join(os.tmpdir(), 'amh-no-coach-' + randomUUID()) : undefined,
    port:test ? 0 : index < 0 ? undefined : Number(process.argv[index + 1]) });
  process.on('uncaughtException', error => {
    logLine('uncaught: ' + (error?.stack || error));
    process.exit(1);
  });
  process.on('unhandledRejection', reason => logLine('unhandled rejection: ' + (reason?.stack || reason)));
  try {
    await once(server, 'listening');
  } catch (error) {
    logLine('startup failed: ' + error.message);
    console.error('memory-hub failed to start: ' + error.message);
    process.exit(1);
  }
  const base = 'http://' + local + ':' + server.address().port;
  if (!test) { logLine('listening ' + base); console.log('listening ' + base); }
  else {
    try {
      async function get(route, expected = 200) {
        const [response] = await once(http.get(base + route), 'response');
        response.setEncoding('utf8');
        let body = '';
        for await (const chunk of response) body += chunk;
        assert.equal(response.statusCode, expected, route);
        return body;
      }
      const health = JSON.parse(await get('/api/health'));
      assert.ok(health.ok && health.pid === process.pid && health.port === server.address().port);
      assert.match(await get('/'), /<title>共享记忆侧边栏<\/title>/);
      assert.match(await get('/memory-hub'), /<title>共享记忆侧边栏<\/title>/);
      const data = JSON.parse(await get('/api/overview'));
      for (const key of ['projects','handoffs','sessions','timelineGroups','quotas']) assert.ok(Array.isArray(data[key]));
      assert.ok(Number.isInteger(data.counts.pending));
      assert.deepEqual(data.dispatches, []);
      assert.equal(data.counts.running, 0);
      assert.equal(data.coach, null);
      assert.equal(JSON.parse(await get('/api/coach', 404)).error, '督导未启用');
    } finally { await new Promise(resolve => server.close(resolve)); }
    console.log('selftest passed');
  }
}
