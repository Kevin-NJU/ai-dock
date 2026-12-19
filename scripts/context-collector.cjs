// UI copy rule: English-only for all user-facing strings.
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { randomUUID } = require('node:crypto');
const HEAD = 65536;
const MAX_HEAD = 262144;
const TAIL = 262144;
const LIMIT = 1048576;
const empty = { ok: false, hasTokens: false, tokens: 0, window: 0, pct: 0, tier: 0, model: '', detail: '', updatedAt: '' };

function clock(date) {
  const pad = (value) => String(value).padStart(2, '0');
  return `${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

function formatTokens(n) {
  if (n >= 1000000) return (n / 1000000).toFixed(n % 1000000 === 0 ? 0 : 1).replace(/\.0$/, '') + 'M';
  if (n >= 1000) return Math.round(n / 1000) + 'k';
  return String(Math.round(n));
}

function calcContextTier(tokens, pct) {
  const tokenTier = tokens >= 250000 ? 2 : tokens >= 150000 ? 1 : 0;
  const pctTier = pct >= 75 ? 2 : pct >= 50 ? 1 : 0;
  return Math.max(tokenTier, pctTier);
}

function percent(ratio) {
  return Math.min(100, Math.max(0, Math.round(ratio * 100)));
}

function result(file, timestamp, tokens, window, pct, model, detail, hasTokens = true) {
  const date = new Date(timestamp || file.mtimeMs);
  return { ok: true, hasTokens, tokens, window, pct, tier: calcContextTier(tokens, pct), model, detail,
    updatedAt: clock(Number.isFinite(date.getTime()) ? date : new Date(file.mtimeMs)) };
}

function readRange(filePath, select) {
  const fd = fs.openSync(filePath, 'r');
  try {
    const size = fs.fstatSync(fd).size;
    const [start, end] = select(size);
    const buffer = Buffer.alloc(end - start);
    let offset = 0;
    while (offset < buffer.length) {
      const count = fs.readSync(fd, buffer, offset, buffer.length - offset, start + offset);
      if (!count) break;
      offset += count;
    }
    return { lines: buffer.toString('utf8', 0, offset).split('\n'), start, end, size };
  } finally {
    fs.closeSync(fd);
  }
}

function readTailLines(filePath, initialBytes = TAIL, maxBytes = LIMIT) {
  const { lines, size } = readRange(filePath, (size) => [Math.max(0, size - Math.min(initialBytes, maxBytes) - 1), size]);
  const isFullFile = size <= Math.min(initialBytes, maxBytes);
  if (!isFullFile) lines.shift();
  return { lines, isFullFile };
}

function readHeadLines(filePath) {
  for (let bytes = HEAD; ; bytes *= 2) {
    const { lines, end, size } = readRange(filePath, (size) => [0, Math.min(bytes, size)]);
    if (end === size) return lines;
    if (lines.length === 1 && bytes < MAX_HEAD) continue;
    lines.pop();
    return lines;
  }
}

function parse(line) {
  try { return JSON.parse(line?.replace(/^\uFEFF/, '')); } catch { return null; }
}

function* records(lines) {
  for (let index = lines.length - 1; index >= 0; index--) {
    const record = parse(lines[index]);
    if (record && typeof record === 'object') yield record;
  }
}

function entries(dir) {
  try { return fs.readdirSync(dir, { withFileTypes: true }); } catch { return []; }
}

function stat(filePath) {
  try {
    const info = fs.statSync(filePath);
    if (info.isFile()) return { filePath, mtimeMs: info.mtimeMs };
  } catch {}
}

function byMtime(files) {
  return files.filter(Boolean).sort((left, right) => right.mtimeMs - left.mtimeMs || right.filePath.localeCompare(left.filePath));
}

function* jsonlFiles(dir, depth) {
  for (const entry of entries(dir).sort((left, right) => right.name.localeCompare(left.name))) {
    const child = path.join(dir, entry.name);
    if (entry.isDirectory() && depth > 0) yield* jsonlFiles(child, depth - 1);
    if (entry.isFile() && entry.name.endsWith('.jsonl')) yield child;
  }
}

function firstUsable(files, read) {
  for (const file of files) {
    if (!file) continue;
    try {
      const value = read(file);
      if (value) return value;
    } catch (error) {
      if (error.syscall === undefined) throw error;
    }
  }
  return { ...empty };
}

function inferAntigravityWindow() {
  return 1000000;
}

function readAntigravity(brainRoot = path.join(os.homedir(), '.gemini', 'antigravity', 'brain')) {
  const files = entries(brainRoot).filter((entry) => entry.isDirectory()).map((entry) =>
    stat(path.join(brainRoot, entry.name, '.system_generated', 'logs', 'transcript.jsonl')));
  return firstUsable(byMtime(files), (file) => {
    for (let bytes = TAIL; bytes <= LIMIT; bytes *= 2) {
      const { lines, isFullFile } = readTailLines(file.filePath, bytes);
      for (const record of records(lines)) {
        if (record.type === 'CHECKPOINT') return result(file, record.created_at, 0, 1000000, 0, 'Compacted', 'Fresh checkpoint');
        if (record.type !== 'PLANNER_RESPONSE') continue;
        const input = record.input_tokens || 0;
        const cache = record.cache_read_tokens || 0;
        const tokens = input + cache;
        if (!(tokens > 0)) continue;
        const window = inferAntigravityWindow(record.model);
        return result(file, record.created_at, tokens, window, percent(tokens / window), record.model || '',
          `In ${formatTokens(input)} · Cache ${formatTokens(cache)} · Out ${formatTokens(record.output_tokens || 0)}`);
      }
      if (isFullFile) break;
    }
  });
}

function findRecord(lines, predicate) {
  for (const record of records(lines)) if (predicate(record)) return record;
  return null;
}

function* codexFiles(root) {
  let count = 0;
  for (const file of jsonlFiles(root, 3)) {
    yield stat(file);
    if (++count === 100) break;
  }
}

function readCodex(sessionsRoot = path.join(os.homedir(), '.codex', 'sessions')) {
  const isModel = (record) => record.type === 'turn_context' && record.payload?.model;
  return firstUsable(codexFiles(sessionsRoot), (file) => {
    const head = readHeadLines(file.filePath);
    const meta = parse(head[0]);
    if (meta?.type !== 'session_meta' || meta.payload?.originator === 'codex_exec' || meta.payload?.source === 'exec') return;
    let usage;
    let model;
    for (const record of records(readTailLines(file.filePath, LIMIT).lines)) {
      if (!usage && record.type === 'event_msg' && record.payload?.type === 'token_count' && record.payload.info) usage = record;
      if (!model && isModel(record)) model = record;
      if (usage && model) break;
    }
    if (!usage) return;
    model ||= findRecord(head, isModel);
    const info = usage.payload.info;
    const last = info.last_token_usage || {};
    const total = info.total_token_usage || {};
    const tokens = last.input_tokens || 0;
    const window = info.model_context_window || 272000;
    return result(file, usage.timestamp, tokens, window, percent(tokens / window), model?.payload.model || '',
      `Cached ${formatTokens(last.cached_input_tokens || 0)} · Out ${formatTokens(last.output_tokens || 0)} · Total ${formatTokens(total.total_tokens || 0)}`);
  });
}

function readQoder(projectsRoot = path.join(os.homedir(), '.qoder-cn', 'projects')) {
  const files = byMtime(Array.from(jsonlFiles(projectsRoot, 1), stat)).slice(0, 60);
  const isConfig = (record) => record.type === 'runtime-config';
  return firstUsable(files, (file) => {
    const { lines, isFullFile } = readTailLines(file.filePath, LIMIT);
    let assistant;
    let config;
    for (const record of records(lines)) {
      const usage = record.message?.usage;
      if (!assistant && record.type === 'assistant' && usage && (Number.isFinite(usage.context_usage_ratio) || (usage.input_tokens || 0) > 0)) assistant = record;
      if (!config && isConfig(record)) config = record;
      if (assistant && config) break;
    }
    if (!assistant) return;
    if (!config && !isFullFile) config = findRecord(readHeadLines(file.filePath), isConfig);
    const { message } = assistant;
    const { usage } = message;
    const tokens = (usage.input_tokens || 0) + (usage.cache_read_input_tokens || 0);
    const window = config?.contextWindow > 0 ? config.contextWindow : 0;
    const pct = Number.isFinite(usage.context_usage_ratio) ? percent(usage.context_usage_ratio) : window > 0 ? Math.min(100, Math.round((tokens / window) * 100)) : 0;
    const model = message.model && message.model !== 'auto' ? message.model : config?.model || 'Auto';
    const credits = Number.isFinite(usage.credits) ? usage.credits.toFixed(2) + ' cr' : '';
    return result(file, assistant.timestamp, tokens, window, pct, model, `Model ${model} · ${credits ? 'Turn ' + credits : 'Context ratio'}`, tokens > 0);
  });
}

function serializeIni(results, now = new Date()) {
  const section = (name, fields) => [`[${name}]`, ...Object.entries(fields).map(([key, value]) =>
    `${key}=${String(value).replace(/[\r\n]/g, '')}`)].join('\n');
  const sections = [section('Meta', { updated_at: clock(now) })];
  for (const name of ['Codex', 'Antigravity', 'Qoder CN']) {
    const value = results[name] || empty;
    sections.push(section(name, {
      ok: Number(value.ok), has_tokens: Number(value.hasTokens), tokens: value.tokens, window: value.window,
      pct: value.pct, tier: value.tier, short: value.hasTokens ? formatTokens(value.tokens) : '',
      window_short: value.window > 0 ? formatTokens(value.window) : '', model: value.model,
      detail: value.detail, updated_at: value.updatedAt,
    }));
  }
  return sections.join('\n\n') + '\n';
}

function writeAtomic(output, content) {
  const temp = `${output}.${randomUUID()}.tmp`;
  try {
    fs.mkdirSync(path.dirname(output), { recursive: true });
    fs.writeFileSync(temp, content, { encoding: 'utf8', flag: 'wx' });
    fs.renameSync(temp, output);
  } finally {
    fs.rmSync(temp, { force: true });
  }
}

function selftest() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'context-collector-'));
  try {
    const expect = (actual, expected, label) => {
      if (JSON.stringify(actual) !== JSON.stringify(expected)) throw new Error(`${label}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
    };
    const local = (relative) => path.join(root, relative);
    const fixture = (relative, data) => {
      const file = local(relative);
      fs.mkdirSync(path.dirname(file), { recursive: true });
      fs.writeFileSync(file, data.map((record) => JSON.stringify(record)).join('\n') + '\n');
      return file;
    };
    const timestamp = new Date(2026, 0, 2, 3, 4).toISOString();
    const transcript = fixture('brain/chat/.system_generated/logs/transcript.jsonl', [
      { type: 'PLANNER_RESPONSE', model: 'Gemini', input_tokens: 120000, cache_read_tokens: 30000, output_tokens: 950, created_at: timestamp },
      { text: 'x'.repeat(300000) },
    ]);
    const anti = readAntigravity(local('brain'));
    expect([anti.tokens, anti.window, anti.pct, anti.tier, anti.detail, anti.updatedAt], [150000, 1000000, 15, 1, 'In 120k · Cache 30k · Out 950', '03:04'], 'Antigravity response');
    fs.appendFileSync(transcript, JSON.stringify({ type: 'CHECKPOINT', created_at: timestamp }) + '\n');
    const checkpoint = readAntigravity(local('brain'));
    expect([checkpoint.ok, checkpoint.hasTokens, checkpoint.tokens, checkpoint.pct, checkpoint.tier, checkpoint.model, checkpoint.detail],
      [true, true, 0, 0, 0, 'Compacted', 'Fresh checkpoint'], 'Antigravity checkpoint');

    const token = { type: 'event_msg', timestamp, payload: { type: 'token_count', info: { last_token_usage: { input_tokens: 130000, cached_input_tokens: 100000, output_tokens: 950 }, total_token_usage: { total_tokens: 1200000 } } } };
    const meta = (payload) => ({ type: 'session_meta', payload });
    const padding = { text: 'x'.repeat(LIMIT) };
    fixture('sessions/2026/01/04/rollout.jsonl', [meta({ originator: 'codex_exec' }), token]);
    fixture('sessions/2026/01/03/rollout.jsonl', [meta({ source: 'exec' }), token]);
    fixture('sessions/2026/01/02/rollout.jsonl', [meta({ originator: 'Codex Desktop', instructions: 'x'.repeat(70000) }),
      { type: 'turn_context', payload: { model: 'Codex Model' } }, padding, token]);
    const codex = readCodex(local('sessions'));
    expect(codex.ok, true, 'Codex Desktop with oversized session metadata');
    expect([codex.tokens, codex.window, codex.pct, codex.tier, codex.model, codex.detail, codex.updatedAt],
      [130000, 272000, 48, 0, 'Codex Model', 'Cached 100k · Out 950 · Total 1.2M', '03:04'], 'Codex interactive usage');

    fixture('projects/test/chat.jsonl', [{ type: 'runtime-config', contextWindow: 200000, model: 'Qoder\r\nModel=Test' }, padding,
      { type: 'assistant', timestamp, message: { model: 'auto', usage: { context_usage_ratio: 0.76, credits: 1.2 } } }]);
    const qoder = readQoder(local('projects'));
    expect([qoder.ok, qoder.hasTokens, qoder.tokens, qoder.window, qoder.pct, qoder.tier, qoder.model, qoder.detail],
      [true, false, 0, 200000, 76, 2, 'Qoder\r\nModel=Test', 'Model Qoder\r\nModel=Test · Turn 1.20 cr'], 'Qoder ratio and credits');
    expect([149000, 150000, 250000].map((tokens) => calcContextTier(tokens, 0)), [0, 1, 2], 'Token tiers');
    expect([49, 50, 75].map((pct) => calcContextTier(0, pct)), [0, 1, 2], 'Percentage tiers');
    expect([950, 43000, 1000000, 1200000].map(formatTokens), ['950', '43k', '1M', '1.2M'], 'Token format');

    const output = local('context-cache.ini');
    writeAtomic(output, 'previous cache');
    writeAtomic(output, serializeIni({ Codex: codex, Antigravity: checkpoint, 'Qoder CN': qoder }, new Date(timestamp)));
    const parsed = {};
    let fields;
    for (const line of fs.readFileSync(output, 'utf8').split('\n').filter(Boolean)) {
      if (line.startsWith('[')) fields = parsed[line.slice(1, -1)] = {};
      else {
        const split = line.indexOf('=');
        if (split < 0) throw new Error('Invalid INI line');
        fields[line.slice(0, split)] = line.slice(split + 1);
      }
    }
    expect(parsed, {
      Meta: { updated_at: '03:04' },
      Codex: { ok: '1', has_tokens: '1', tokens: '130000', window: '272000', pct: '48', tier: '0', short: '130k', window_short: '272k', model: 'Codex Model', detail: 'Cached 100k · Out 950 · Total 1.2M', updated_at: '03:04' },
      Antigravity: { ok: '1', has_tokens: '1', tokens: '0', window: '1000000', pct: '0', tier: '0', short: '0', window_short: '1M', model: 'Compacted', detail: 'Fresh checkpoint', updated_at: '03:04' },
      'Qoder CN': { ok: '1', has_tokens: '0', tokens: '0', window: '200000', pct: '76', tier: '2', short: '', window_short: '200k', model: 'QoderModel=Test', detail: 'Model QoderModel=Test · Turn 1.20 cr', updated_at: '03:04' },
    }, 'INI round-trip');
    expect(fs.readdirSync(root).filter((name) => name.endsWith('.tmp')), [], 'Atomic cleanup');
    expect(readAntigravity(local('missing')), empty, 'Missing logs');
  } finally {
    const resolved = path.resolve(root);
    if (path.dirname(resolved) === path.resolve(os.tmpdir()) && path.basename(resolved).startsWith('context-collector-')) {
      fs.rmSync(resolved, { recursive: true, force: true });
    }
  }
  console.log('PASS context collector selftest');
}

if (require.main === module) {
  const argument = process.argv[2];
  if (argument === '--selftest') selftest();
  else writeAtomic(argument || path.join(__dirname, '..', 'data', 'context-cache.ini'), serializeIni({
    Codex: readCodex(), Antigravity: readAntigravity(), 'Qoder CN': readQoder(),
  }));
}

module.exports = { clock, formatTokens, calcContextTier, readTailLines, readAntigravity, readCodex, readQoder, serializeIni };
