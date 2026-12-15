import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { antigravityDir, codexDir, qoderDirs } from './paths.mjs';
import { count, entries, files, matches, snippets, tokens } from './common.mjs';

const names = ['antigravity', 'codex', 'qoder'];
const injected = /^(?:# AGENTS\.md instructions|<(?:environment_context|permissions instructions|collaboration_mode|app-context|INSTRUCTIONS|turn_aborted)>)/;
const rolloutId = /([0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12})$/i;
const maxJsonlBytes = 32 * 1024 * 1024;

function agents(agent) {
  if (agent === 'all') return names;
  if (names.includes(agent)) return [agent];
  throw new Error('Invalid session agent: ' + agent);
}

function* jsonl(file) {
  let fd;
  let raw;
  try {
    fd = fs.openSync(file, 'r');
    const { size } = fs.fstatSync(fd);
    if (size > maxJsonlBytes) return;
    const buffer = Buffer.alloc(size);
    let offset = 0;
    while (offset < size) {
      const bytesRead = fs.readSync(fd, buffer, offset, size - offset, offset);
      if (!bytesRead) break;
      offset += bytesRead;
    }
    raw = buffer.toString('utf8', 0, offset).replace(/^\uFEFF/, '');
  } catch (error) {
    if (error.code === 'ENOENT') return;
    throw error;
  } finally {
    if (fd !== undefined) fs.closeSync(fd);
  }
  for (const line of raw.split('\n')) {
    if (!line.trim()) continue;
    let value;
    try {
      value = JSON.parse(line);
    } catch {
      continue; // A writer may have left a partial final record.
    }
    if (value && typeof value === 'object') yield value;
  }
}

function summaries(agent) {
  if (agent === 'codex') {
    return new Map(Array.from(jsonl(path.join(codexDir, 'session_index.jsonl')), row => [row.id, row]));
  }
  if (agent === 'antigravity') {
    let db;
    try {
      db = new DatabaseSync(path.join(antigravityDir, 'conversation_summaries.db'), { readOnly: true });
      const rows = db.prepare('SELECT conversation_id, title, preview, workspace_uris, last_modified_time FROM conversation_summaries').all();
      return new Map(rows.map(row => [row.conversation_id, row]));
    } catch {
      return new Map();
    } finally {
      db?.close();
    }
  }
  return new Map();
}

function candidates(agent) {
  let found;
  if (agent === 'antigravity') {
    const brain = path.join(antigravityDir, 'brain');
    found = entries(brain).filter(entry => entry.isDirectory()).map(entry => ({
      id: entry.name,
      file: path.join(brain, entry.name, '.system_generated', 'logs', 'transcript.jsonl'),
    }));
  } else if (agent === 'codex') {
    found = [
      ...files(path.join(codexDir, 'sessions'), name => /^rollout-.+\.jsonl$/.test(name), true),
      ...files(path.join(codexDir, 'archived_sessions'), name => name.endsWith('.jsonl')),
    ].map(file => {
      const base = path.basename(file, '.jsonl');
      return { file, id: base.match(rolloutId)?.[1] ?? base.replace(/^rollout-/, '') };
    });
  } else {
    found = qoderDirs.flatMap(dir => {
      const projects = path.join(dir, 'projects');
      return entries(projects).filter(entry => entry.isDirectory()).flatMap(({ name }) =>
        files(path.join(projects, name), file => file.endsWith('.jsonl')).map(file => ({
          file, id: path.basename(file, '.jsonl'), workspace: name,
        })));
    });
  }
  return found.flatMap(candidate => {
    const stat = fs.lstatSync(candidate.file, { throwIfNoEntry: false });
    return stat && !stat.isSymbolicLink() && stat.isFile() ? [{ ...candidate, stat }] : [];
  }).sort((a, b) => b.stat.mtimeMs - a.stat.mtimeMs);
}

function blocks(content, accepted) {
  return Array.isArray(content)
    ? content.filter(block => accepted.includes(block?.type) && typeof block.text === 'string')
      .map(block => block.text).join('\n')
    : '';
}

function str(value) {
  return typeof value === 'string' ? value.trim() : '';
}

function workspaceText(value) {
  if (typeof value === 'string') {
    try {
      const parsed = JSON.parse(value);
      if (Array.isArray(parsed)) return parsed.filter(item => typeof item === 'string').join(', ');
    } catch {
      // Plain workspace URIs can be stored directly.
    }
    return value;
  }
  return Array.isArray(value) ? value.filter(item => typeof item === 'string').join(', ') : '';
}

function iso(value) {
  if (value === undefined || value === null || value === '') return '';
  const numeric = typeof value === 'number' || /^\d{10,16}$/.test(value);
  let time;
  if (numeric) {
    time = Number(value);
    if (Math.abs(time) < 1e11) time *= 1000;
    else if (Math.abs(time) >= 1e14) time /= 1000;
  } else {
    time = Date.parse(value);
  }
  const date = new Date(time);
  return Number.isNaN(date.getTime()) ? '' : date.toISOString();
}

function parse(agent, candidate, index) {
  let sessionId = candidate.id;
  let workspace = candidate.workspace ?? '';
  let started;
  const messages = [];
  for (const row of jsonl(candidate.file)) {
    const payload = row.payload;
    let role;
    let text;
    if (agent === 'antigravity') {
      if (row.type === 'USER_INPUT' && typeof row.content === 'string') {
        role = 'user';
        text = row.content
          .replace(/<ADDITIONAL_METADATA>[\s\S]*?<\/ADDITIONAL_METADATA>/g, '')
          .replace(/<USER_SETTINGS_CHANGE>[\s\S]*?<\/USER_SETTINGS_CHANGE>/g, '')
          .replace(/<USER_REQUEST>([\s\S]*?)<\/USER_REQUEST>/g, '$1');
      } else if (row.type === 'PLANNER_RESPONSE' && typeof row.content === 'string') {
        role = 'assistant';
        text = row.content;
      }
    } else if (agent === 'codex') {
      if (row.type === 'session_meta') {
        sessionId = str(payload?.id) || str(payload?.session_id) || sessionId;
        workspace = str(payload?.cwd) || workspace;
        started = payload?.timestamp || row.timestamp;
      }
      if (row.type === 'response_item' && payload?.type === 'message') {
        role = payload.role;
        text = blocks(payload.content, [role === 'user' ? 'input_text' : 'output_text', 'text']);
        if (role === 'user' && injected.test(text.trim())) continue;
      }
    } else {
      if (row.type === 'workspace-directories') workspace = str(row.directories?.[0]) || workspace;
      role = row.type;
      const content = row.message?.content;
      text = typeof content === 'string' ? content : blocks(content, ['text']);
    }
    text = str(text);
    if (text && (role === 'user' || role === 'assistant')) {
      messages.push({ index: messages.length, role, timestamp: iso(row.timestamp ?? row.time ?? payload?.timestamp) || null, text });
    }
  }
  const info = index.get(sessionId) ?? {};
  const firstUser = messages.find(message => message.role === 'user')?.text ?? '';
  return {
    agent,
    session_id: sessionId,
    title: str(info.title ?? info.thread_name) || firstUser.split(/\r?\n/, 1)[0].slice(0, 80) || sessionId,
    workspace: workspaceText(info.workspace_uris) || workspace,
    updated_at: iso(info.updated_at ?? info.last_modified_time) ||
      messages.findLast(message => message.timestamp)?.timestamp || iso(started) || candidate.stat.mtime.toISOString(),
    preview: str(info.preview) || (firstUser || messages[0]?.text || '').slice(0, 240),
    messages,
  };
}

function* sessions(agent, cap) {
  for (const kind of agents(agent)) {
    const index = summaries(kind);
    const seen = new Set();
    for (const candidate of candidates(kind).slice(0, cap)) {
      const session = parse(kind, candidate, index);
      if (seen.has(session.session_id)) continue;
      seen.add(session.session_id);
      yield session;
    }
  }
}

function byUpdated(a, b) {
  return b.updated_at.localeCompare(a.updated_at);
}

export function listRecentSessions({ agent = 'all', project = '', limit = 15 } = {}) {
  const cap = count(limit, 'limit');
  const filter = project.toLowerCase();
  const result = [];
  for (const { messages, ...session } of sessions(agent, Math.max(cap * 4, 60))) {
    if (session.workspace.toLowerCase().includes(filter)) result.push(session);
  }
  return result.sort(byUpdated).slice(0, cap);
}

export function searchSessions({ query, agent = 'all', limit = 10, max_files_per_agent = 80 } = {}) {
  const words = tokens(query);
  const cap = count(limit, 'limit');
  const result = [];
  for (const { messages, ...session } of sessions(agent, count(max_files_per_agent, 'max_files_per_agent'))) {
    const lines = [session.title, session.workspace, ...messages.map(message => message.text)];
    if (matches(words, lines.join('\n'))) {
      result.push({ ...session, snippets: snippets(words, lines.flatMap(line => line.split(/\r?\n/))) });
    }
  }
  return result.sort(byUpdated).slice(0, cap);
}

function resolveSession(agent, id) {
  if (agent === 'all') throw new Error('Choose one session agent');
  agents(agent);
  if (typeof id !== 'string' || !id.trim()) throw new Error('session_id must be nonempty');
  const index = summaries(agent);
  const all = candidates(agent);
  const found = new Map();
  function scan(selected) {
    for (const candidate of selected) {
      const session = parse(agent, candidate, index);
      if (session.session_id === id) return session;
      if (session.session_id.startsWith(id) && !found.has(session.session_id)) found.set(session.session_id, session);
    }
  }
  const exact = scan(all.filter(candidate => candidate.id.startsWith(id)));
  if (exact) return exact;
  // Codex metadata can supply an ID that differs from the filename.
  if (!found.size && agent === 'codex') {
    const fallback = scan(all.filter(candidate => !candidate.id.startsWith(id)));
    if (fallback) return fallback;
  }
  if (!found.size) throw new Error('Session not found: ' + id);
  if (found.size > 1) throw new Error('Ambiguous session_id: ' + id + '. Candidates: ' + [...found.keys()].join(', '));
  return found.values().next().value;
}

export function readSession({ agent, session_id, tail = 30, offset, max_chars = 12000 } = {}) {
  const limit = count(tail, 'tail');
  let budget = count(max_chars, 'max_chars', 40000);
  const start = offset === undefined ? undefined : count(offset, 'offset');
  const { messages, ...session } = resolveSession(agent, session_id);
  const page = start === undefined ? messages.slice(Math.max(0, messages.length - limit)) : messages.slice(start, start + limit);
  const result = [];
  for (let position = 0; position < page.length && budget > 0; position++) {
    const message = page[start === undefined ? page.length - 1 - position : position];
    const text = message.text.length > budget ? message.text.slice(0, budget - 1).replace(/[\uD800-\uDBFF]$/, '') + '…' : message.text;
    result.push({ ...message, text });
    budget -= text.length;
  }
  if (start === undefined) result.reverse();
  return { ...session, messages: result };
}
