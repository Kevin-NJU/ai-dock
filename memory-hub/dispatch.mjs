import fs from 'node:fs';
import os from 'node:os';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { applyRoute, buildEnv, resolveRoute, ROUTE_FALLBACK_WARNING } from '../scripts/codex-cli.mjs';

function reject(message, status = 400) {
  throw Object.assign(new Error(message), { status });
}

export function buildHandoffPrompt({ record, prompt, extraNote } = {}) {
  if (!record && !prompt?.trim()) reject('请提供记忆或接续指令');
  const lines = ['请先核实工作区现状，再执行下一步。仅修改任务明确授权的文件，全程无头验证。'];
  if (record) {
    lines.push('以下为历史记录，供核实参考。',
      '标题：' + (record.first_heading || record.title || record.name || '未命名'),
      '项目：' + (record.project || record.name || '未填写'),
      '状态：' + (record.status || '未填写'),
      '摘要：' + (record.summary || '未填写'),
      '下一步：' + (record.next_step || '待确认'),
      '正文：', record.content || '', '历史记录结束。');
  } else lines.push(prompt.trim());
  if (extraNote?.trim()) lines.push('补充要求：' + extraNote.trim());
  lines.push('完成后请通过agent-bridge的write_shared_memory写回项目进展或交接记录，注明作者、项目、状态、验证结果和下一步。');
  return lines.join('\n');
}

// 从文件尾逐块查找，按字节拼接跨块的JSON行，避免拆断UTF-8字符。
function* reverseLines(file) {
  const fd = fs.openSync(file, 'r');
  try {
    let position = fs.fstatSync(fd).size;
    const parts = [];
    while (position > 0) {
      const block = Buffer.allocUnsafe(Math.min(position, 65536));
      position -= block.length;
      if (fs.readSync(fd, block, 0, block.length, position) !== block.length) return;
      let end = block.length;
      while (end > 0) {
        const newline = block.lastIndexOf(10, end - 1);
        const line = block.subarray(newline + 1, end);
        if (newline < 0) {
          parts.push(line);
          break;
        }
        if (parts.length) {
          parts.push(line);
          yield Buffer.concat(parts.reverse()).toString();
          parts.length = 0;
        } else yield line.toString();
        end = newline;
      }
    }
    if (parts.length) yield Buffer.concat(parts.reverse()).toString();
  } finally { fs.closeSync(fd); }
}

export function resolveCodexEffort(sessionsDir = path.join(os.homedir(), '.codex', 'sessions'), maxFiles = 5) {
  try {
    const files = [];
    for (const entry of fs.readdirSync(sessionsDir, { recursive:true, withFileTypes:true })) {
      if (!entry.isFile() || !/^rollout-.*\.jsonl$/.test(entry.name)) continue;
      const file = path.join(entry.parentPath, entry.name);
      files.push({ file, time: fs.statSync(file).mtimeMs });
    }
    files.sort((a, b) => b.time - a.time);
    // 第三方通道的 rollout 里 rate_limits 全为 null，需回退到最近一条可用记录。
    for (const { file } of files.slice(0, maxFiles)) {
      for (const line of reverseLines(file)) {
        if (!/"rate_limits"\s*:/.test(line)) continue;
        let limits;
        try {
          const row = JSON.parse(line);
          limits = row.payload?.rate_limits ?? row.rate_limits;
        } catch { break; }
        const used = [limits?.primary?.used_percent, limits?.secondary?.used_percent];
        if (used.every(n => Number.isFinite(n) && n >= 0))
          return Math.max(...used) < 60 ? 'medium' : 'low';
        break;
      }
    }
  } catch { return 'low'; }
  return 'low';
}

function defaultNpmModules() {
  if (process.env.AMH_NPM_MODULES) return process.env.AMH_NPM_MODULES;
  const appData = process.env.APPDATA || path.join(os.homedir(), 'AppData', 'Roaming');
  return path.join(appData, 'npm', 'node_modules');
}

export function buildCliArgs({ target, cwd, effort, modulesDir = defaultNpmModules(), route = 'openai' }) {
  return target === 'codex'
    ? applyRoute([process.env.AMH_CODEX_SCRIPT || path.join(modulesDir, '@openai', 'codex', 'bin', 'codex.js'), 'exec',
      '-c', 'model_reasoning_effort=' + effort, '-s', 'workspace-write', '--skip-git-repo-check', '-C', cwd, '-'], route, 1)
    : [process.env.AMH_QODER_SCRIPT || path.join(modulesDir, '@qodercn-ai', 'qoderclicn', 'bundle', 'qoderclicn.js'), '-p', '-w', cwd,
      '-m', 'DeepSeek-V4-Pro', '--thinking', 'adaptive', '--reasoning-effort', 'high', '--permission-mode', 'auto'];
}

function runCli({ target, cwd, prompt, effort, route = 'openai', key = '' }) {
  const args = buildCliArgs({ target, cwd, effort, route });
  const child = spawn(process.execPath, args, { windowsHide:true, stdio:['pipe','pipe','pipe'], env: buildEnv(process.env, key) });
  child.stdin.end(prompt, 'utf8');
  return child;
}

const limit = 256 * 1024;
function append(job, text) {
  const bytes = Buffer.from(job.output + text);
  let start = Math.max(0, bytes.length - limit);
  while (start < bytes.length && (bytes[start] & 0xc0) === 0x80) start++;
  job.output = bytes.toString('utf8', start);
}

function summary({ prompt, output, exited, ...meta }) {
  return { ...meta, tail_output:Array.from(output.slice(-2400)).slice(-1200).join('') };
}

export function createDispatcher({ runner = runCli, sessionsDir, maxJobs = 30, onChange,
  routeResolver = () => resolveRoute() } = {}) {
  function notifyChange() {
    try { onChange?.(); } catch {}
  }
  const jobs = new Map();
  const active = new Map();
  function trim() {
    if (jobs.size <= maxJobs) return;
    for (const [id, job] of jobs) {
      if (job.exited) jobs.delete(id);
      if (jobs.size <= maxJobs) break;
    }
  }
  function start({ target, cwd, prompt, title = '', project = '', scope = '', name = '' }) {
    if (!['codex','qoder'].includes(target)) reject('派发目标无效');
    let directory;
    try { directory = typeof cwd === 'string' && fs.statSync(cwd).isDirectory(); }
    catch { directory = false; }
    if (!directory) reject('工作目录无效');
    cwd = path.resolve(cwd);
    const key = cwd.toLowerCase();
    if (active.has(key)) {
      reject(active.get(key).job?.status === 'canceled'
        ? '该目录上一个任务仍在退出，请稍后再试' : '该目录已有派发任务正在运行', 409);
    }
    let id;
    do { id = randomUUID().slice(0, 8); } while (jobs.has(id));
    const job = { id, target, cwd, title, project, scope, name, prompt, status:'running', pid:null,
      exit_code:null, created_at:new Date().toISOString(), finished_at:null, output:'', exited:false };
    jobs.set(id, job);
    const slot = { job };
    active.set(key, slot);
    trim();
    notifyChange();
    function finish(status, code = null) {
      if (job.exited) return;
      job.exited = true;
      if (job.status === 'running') {
        job.status = status;
        job.finished_at = new Date().toISOString();
      }
      job.exit_code = code;
      if (active.get(key) === slot) active.delete(key);
      trim();
      notifyChange();
    }
    function fail(error) {
      append(job, error.message || String(error));
      finish('failed');
    }
    try {
      const effort = target === 'codex' ? resolveCodexEffort(sessionsDir) : 'high';
      const resolved = target === 'codex' ? routeResolver() : { route: 'openai', key: '', fallback: false };
      if (resolved.fallback) append(job, ROUTE_FALLBACK_WARNING + '\n');
      const child = slot.child = runner({ id, target, cwd, prompt, effort, route: resolved.route, key: resolved.key });
      job.pid = child.pid ?? null;
      child.on('error', fail);
      child.stdin?.on('error', error => append(job, error.message));
      child.on('close', code => finish(code === 0 ? 'done' : 'failed', code));
      for (const stream of [child.stdout, child.stderr]) {
        stream?.setEncoding?.('utf8');
        stream?.on('data', chunk => append(job, chunk));
        stream?.on('error', error => append(job, error.message));
      }
    } catch (error) { fail(error); }
    return summary(job);
  }
  function cancel(id) {
    const job = jobs.get(id);
    if (!job) return null;
    if (job.status !== 'running') return summary(job);
    const key = job.cwd.toLowerCase();
    const slot = active.get(key);
    const child = slot?.child;
    job.status = 'canceled';
    job.finished_at = new Date().toISOString();
    if (!child) {
      job.exited = true;
      if (slot && active.get(key) === slot) active.delete(key);
    } else {
      try { child.kill(); }
      catch (error) { append(job, error.message); }
    }
    trim();
    notifyChange();
    return summary(job);
  }
  function retry(id) {
    const job = jobs.get(id);
    if (!job) return null;
    if (job.status === 'running') reject('运行中的任务不可重试', 400);
    const { target, cwd, prompt, title, project, scope, name } = job;
    return start({ target, cwd, prompt, title, project, scope, name });
  }
  return { start, cancel, retry, list:() => [...jobs.values()].reverse().map(summary),
    get:id => jobs.has(id) ? { ...jobs.get(id) } : null };
}

export function validateApp(app) {
  if (!['Antigravity','Claude','ChatGPT','Gemini','Doubao','Codex','Qoder CN'].includes(app))
    reject('应用不在白名单中');
}

export function splitCommandLine(cmd) {
  if (/[\0\r\n]/.test(cmd)) reject('启动命令无效');
  const args = [];
  let quoted = false, token = '', started = false;
  for (let i = 0; i < cmd.length; i++) {
    if (!quoted && /\s/.test(cmd[i])) {
      if (started) args.push(token);
      started = false;
      token = '';
      continue;
    }
    started = true;
    // Windows中双引号前的反斜杠成对折叠，奇数个表示转义引号。
    const start = i;
    while (cmd[i] === '\\') i++;
    const count = i - start;
    if (cmd[i] === '"') {
      token += '\\'.repeat(Math.floor(count / 2));
      if (count % 2) token += '"';
      else quoted = !quoted;
    } else if (count) {
      token += '\\'.repeat(count);
      i--;
    } else token += cmd[i];
  }
  if (started) args.push(token);
  if (quoted || !args[0]) reject('启动命令无效');
  return args;
}

export async function launchDesktopApp(appName, appsIniPath = fileURLToPath(new URL('../data/apps.ini', import.meta.url))) {
  validateApp(appName);
  const ini = await fs.promises.readFile(appsIniPath, 'utf8');
  let section;
  for (const raw of ini.split(/\r?\n/)) {
    const line = raw.trim();
    if (line.startsWith('[')) section = line;
    if (section !== '[' + appName + ']') continue;
    const match = /^launch\s*=(.*)$/i.exec(line);
    if (!match) continue;
    const [exe, ...args] = splitCommandLine(match[1]);
    if (/^cmd(?:\.exe)?$/i.test(path.win32.basename(exe))) reject('启动命令无效');
    const child = spawn(exe, args, { detached:true, stdio:'ignore', windowsHide:false });
    await once(child, 'spawn');
    child.unref();
    return;
  }
  reject('缺少应用启动配置', 404);
}
