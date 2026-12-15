import { listRecentSessions, readSession } from './sessions.mjs';
import fs from 'node:fs';
import path from 'node:path';
import { randomBytes } from 'node:crypto';
import { memoryDir } from './paths.mjs';
import { count, files, matches, snippets, tokens } from './common.mjs';

const folders = { global: '', project: 'projects', handoff: 'handoffs' };

export function sanitizeName(name) {
  if (typeof name !== 'string' || !name || name.length > 120 || /[^a-zA-Z0-9._\-\u4e00-\u9fff]/u.test(name) ||
      name.startsWith('.') || name.endsWith('.') || name.includes('..') || /\.tmp\./i.test(name) ||
      /^(?:con|prn|aux|nul|com[0-9]|lpt[0-9])(?:\.|$)/i.test(name)) {
    throw new Error('Invalid memory name');
  }
  return name;
}

function directory(scope) {
  if (!Object.hasOwn(folders, scope)) throw new Error('Invalid memory scope: ' + scope);
  const dir = path.join(memoryDir, folders[scope]);
  for (const candidate of new Set([memoryDir, dir])) checkLink(candidate);
  return dir;
}

function checkLink(file) {
  if (fs.lstatSync(file, { throwIfNoEntry: false })?.isSymbolicLink()) {
    throw new Error('Symbolic links are unsupported in shared memory: ' + file);
  }
}

function target(scope, name) {
  const dir = directory(scope);
  const file = path.resolve(dir, scope === 'global' ? 'GLOBAL.md' : sanitizeName(name) + '.md');
  validatePath(dir, file);
  return file;
}

function validatePath(dir, file) {
  const relative = path.relative(dir, file);
  if (!relative || relative === '..' || path.isAbsolute(relative) || relative.includes(path.sep)) {
    throw new Error('Memory path escapes its directory');
  }
  checkLink(file);
}

function stem(name) {
  return sanitizeName(sanitizeName(name).replace(/\.md$/i, ''));
}

function atomicWrite(file, content) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const temp = file + '.tmp.' + process.pid + '.' + randomBytes(8).toString('hex');
  let created = false;
  try {
    const fd = fs.openSync(temp, 'wx');
    created = true;
    try {
      fs.writeFileSync(fd, content, 'utf8');
    } finally {
      fs.closeSync(fd);
    }
    fs.renameSync(temp, file);
  } finally {
    if (created) fs.rmSync(temp, { force: true });
  }
}

function records(scope) {
  const scopes = scope === 'all' ? Object.keys(folders) : [scope];
  return scopes.flatMap(kind => {
    const dir = directory(kind);
    const candidates = kind === 'global'
      ? [target(kind)].filter(file => fs.existsSync(file))
      : files(dir, name => /\.md$/i.test(name) && !/\.tmp\./i.test(name));
    return candidates.map(file => ({ scope: kind, file, stat: fs.statSync(file) }));
  }).sort((a, b) => b.stat.mtimeMs - a.stat.mtimeMs);
}

function localDate(date) {
  if (Number.isNaN(date.getTime())) return '';
  return [date.getFullYear(), date.getMonth() + 1, date.getDate()]
    .map((n, i) => String(n).padStart(i ? 2 : 4, '0')).join('-');
}

function metadata(scope, file, stat, content) {
  const name = path.basename(file).replace(/\.md$/i, '');
  const header = content.replace(/^\uFEFF/, '').replace(/^#[^\r\n]*\r?\n(?:\r?\n)?/, '')
    .split(/\r?\n\r?\n/, 1)[0];
  const fields = new Map();
  for (const [, key, value] of header.matchAll(/^(Author|Status|Project|Summary|Next):(.*)$/gm)) {
    fields.set(key.toLowerCase(), value.trim());
  }
  let latest = '';
  for (const match of content.matchAll(/<!-- updated: ([^\r\n]*?) -->/g)) latest = match[1];
  for (const part of latest.split(/ \| (?=(?:author|project|status|summary|next):)/).slice(1)) {
    const colon = part.indexOf(':');
    const value = part.slice(colon + 1).trim();
    fields.set(part.slice(0, colon), value.replaceAll('&#124;', '|').replaceAll('&amp;', '&'));
  }
  return {
    scope,
    name,
    path: file,
    date: localDate(stat.mtime),
    last_author: fields.get('author') || 'unknown',
    status: fields.get('status') || (scope === 'handoff' ? 'handoff' : 'active'),
    project: fields.get('project') || (scope === 'project' ? name : ''),
    summary: fields.get('summary') || '',
    next_step: fields.get('next') || '',
    updated_at: stat.mtime.toISOString(),
    size: stat.size,
    first_heading: content.match(/^#{1,6}[ \t]+(.+)$/m)?.[1].trim() ?? '',
  };
}

export function listSharedMemory({ scope = 'all', limit = 30 } = {}) {
  return records(scope).slice(0, count(limit, 'limit')).map(({ scope: kind, file, stat }) =>
    metadata(kind, file, stat, fs.readFileSync(file, 'utf8')));
}

export function readSharedMemory({ scope = 'global', name } = {}) {
  let file, stat;
  if (scope === 'handoff' && name === undefined) {
    const latest = records(scope)[0];
    if (!latest) throw new Error('No handoff found');
    ({ file, stat } = latest);
    sanitizeName(path.basename(file).replace(/\.md$/i, ''));
    validatePath(directory(scope), file);
  } else {
    file = target(scope, scope === 'global' ? undefined : stem(name));
  }
  const content = fs.readFileSync(file, 'utf8');
  return { ...metadata(scope, file, stat ?? fs.statSync(file), content), content };
}

function localStamp(date) {
  const pad = value => String(value).padStart(2, '0');
  return String(date.getFullYear()) + pad(date.getMonth() + 1) + pad(date.getDate()) + '-' +
    pad(date.getHours()) + pad(date.getMinutes()) + pad(date.getSeconds());
}

function oneLine(value) {
  return String(value).replace(/[\r\n]+/g, ' ').replaceAll('-->', '--&gt;');
}

export function writeSharedMemory(options = {}) {
  let { scope, name, content, mode, author = 'unknown', summary = '', project = '', status = '', next_step = '' } = options;
  if (typeof content !== 'string') throw new Error('content must be a string');
  mode ??= scope === 'handoff' ? 'replace' : 'append';
  if (mode !== 'append' && mode !== 'replace') throw new Error('Invalid memory write mode: ' + mode);
  const date = new Date();
  const updated = date.toISOString();
  author = oneLine(author);
  summary = oneLine(summary);
  project = oneLine(project).trim();
  status = oneLine(status);
  next_step = oneLine(next_step).trim();
  if (!['', 'active', 'handoff', 'blocked', 'paused', 'canceled', 'done'].includes(status)) throw new Error('Invalid status: ' + status);
  const editedHandoff = scope === 'handoff' && mode === 'replace' && content.trimStart().startsWith('# Handoff:');
  const extra = Object.entries({ project, status, next: next_step }).filter(([, value]) => value);
  if (scope === 'handoff') {
    name = stem(name === undefined ? 'handoff' : name);
    if (!/^\d{8}-\d{6}-/.test(name)) name = localStamp(date) + '-' + name;
  } else if (scope === 'project') {
    name = stem(name);
  }
  const file = target(scope, name);
  const append = mode === 'append' && fs.existsSync(file);
  if (scope === 'handoff' && !editedHandoff && !append) {
    content = '# Handoff: ' + name + '\n\nAuthor: ' + author + '\nUpdated: ' + updated +
      '\nSummary: ' + summary + extra.map(([key, value]) =>
        '\n' + key[0].toUpperCase() + key.slice(1) + ': ' + value).join('') + '\n\n' + content;
  }
  // 全文编辑时显式清空的字段应覆盖原始头部。
  const cleared = [];
  if (mode === 'replace') {
    if (options.project === '') cleared.push(['project', '']);
    if (options.status === '') cleared.push(['status', '']);
    if (options.summary === '') cleared.push(['summary', '']);
    if (options.next_step !== undefined && !next_step) cleared.push(['next', '']);
  }
  const hasMetadata = (author && author !== 'unknown') || summary || extra.length || cleared.length > 0;
  if (append || ((scope !== 'handoff' || editedHandoff) && hasMetadata)) {
    const fields = [['author', author], ...(summary ? [['summary', summary]] : []), ...extra, ...cleared];
    const note = '<!-- updated: ' + updated + fields.map(([key, value]) =>
      ' | ' + key + ': ' + value.replaceAll('&', '&amp;').replaceAll('|', '&#124;')).join('') + ' -->';
    content = append ? fs.readFileSync(file, 'utf8') + '\n\n---\n' + note + '\n' + content
      : content + '\n\n' + note;
  }
  atomicWrite(file, content);
  return metadata(scope, file, fs.statSync(file), content);
}

export function deleteSharedMemory({ scope, name } = {}) {
  if (scope !== 'project' && scope !== 'handoff') throw new Error('Cannot delete memory scope: ' + scope);
  name = stem(name);
  const file = target(scope, name);
  fs.unlinkSync(file);
  return { deleted: true, scope, name, path: file };
}

export function searchSharedMemory({ query, scope = 'all', limit = 20 } = {}) {
  const words = tokens(query);
  const cap = count(limit, 'limit');
  const result = [];
  for (const { scope: kind, file, stat } of records(scope)) {
    if (result.length >= cap) break;
    const content = fs.readFileSync(file, 'utf8');
    const info = metadata(kind, file, stat, content);
    if (matches(words, info.name + '\n' + content)) {
      result.push({ ...info, snippets: snippets(words, [...content.split(/\r?\n/), info.name]) });
    }
  }
  return result;
}

export function createHandoffFromSession({
  agent, session_id, project = '', status = 'handoff', next_step = '', summary = '', tail = 8,
} = {}) {
  if (!agent || agent === 'all') throw new Error('Choose one session agent');
  if (!session_id?.trim()) {
    session_id = listRecentSessions({ agent, limit: 1 })[0]?.session_id;
    if (!session_id) throw new Error('No recent session for ' + agent);
  }
  const session = readSession({ agent, session_id, tail, max_chars: 6000 });
  const { title, workspace, updated_at, messages } = session;
  project = oneLine(project).trim();
  const content = [
    '## 原会话', '', '- 标题：' + title, '- ID：' + session.session_id,
    '- 工作区：' + (workspace || '未知'), '- 更新时间：' + updated_at, '', '## 最近对话', '',
    ...messages.map(({ role, text }) => '> [' + role + ']' + text.replace(/\r?\n/g, '\n> ')),
  ].join('\n').replaceAll('<!--', '&lt;!--');
  return writeSharedMemory({
    scope: 'handoff', name: (project || agent) + '-handoff', author: agent, project,
    status: status || 'handoff', summary: summary || title || messages[0]?.text.slice(0, 120) || '',
    next_step, content,
  });
}

export function getTimeline({ limit = 40, agent = 'all', include_sessions = true } = {}) {
  limit = count(limit, 'limit');
  agent = agent.toLowerCase();
  const rows = listSharedMemory({ scope: 'all', limit })
    .filter(row => agent === 'all' || row.last_author.toLowerCase() === agent)
    .map(({ scope, name, date, updated_at, last_author, first_heading, project, status, summary, next_step }) => ({
      kind: scope, date, updated_at, agent: last_author, last_author, title: first_heading || name,
      project, status, summary, next_step, ref: { scope, name },
    }));
  if (include_sessions) {
    for (const session of listRecentSessions({ agent, limit: Math.min(limit, 30) })) {
      const { agent, session_id, title, workspace, updated_at, preview } = session;
      rows.push({
        kind: 'session', date: localDate(new Date(updated_at)), updated_at, agent, last_author: agent,
        title, project: workspace, status: 'session', summary: preview, next_step: '',
        ref: { agent, session_id, workspace },
      });
    }
  }
  return rows.sort((a, b) => b.updated_at.localeCompare(a.updated_at)).slice(0, limit);
}
