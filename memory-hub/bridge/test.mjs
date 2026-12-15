import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';
import { mock } from 'node:test';

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'agent-bridge-'));
const fixture = {};
const originals = new Map();
for (const name of ['memory', 'antigravity', 'codex', 'qoder']) {
  fixture[name] = path.join(root, name);
  process.env['AGENT_BRIDGE_' + name.toUpperCase() + '_DIR'] = fixture[name];
}

function jsonl(agent, relative, rows) {
  const file = path.join(fixture[agent], relative);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, rows.map(row => JSON.stringify(row)).join('\n') + '\n{"incomplete":');
  originals.set(file, fs.readFileSync(file));
}

const codexMessage = (role, text) => ({
  type: 'response_item', payload: {
    type: 'message', role, content: [{ type: role === 'user' ? 'input_text' : 'output_text', text }],
  },
});

function seed() {
  jsonl('antigravity', 'brain/agy-001/.system_generated/logs/transcript.jsonl', [
    { type: 'USER_INPUT', content: '<ADDITIONAL_METADATA>\nmetadata-secret\n</ADDITIONAL_METADATA><USER_REQUEST>Alpha bridge</USER_REQUEST> @[Quote] retained<USER_SETTINGS_CHANGE>settings-secret</USER_SETTINGS_CHANGE>' },
    { type: 'PLANNER_RESPONSE', thinking: 'thinking-secret', tool_calls: [{}], content: ' ' },
    { type: 'GENERIC', content: 'generic-secret' },
    { type: 'PLANNER_RESPONSE', content: 'Visible answer' },
  ]);
  jsonl('antigravity', 'brain/agy-002-extra/.system_generated/logs/transcript.jsonl', [
    { type: 'USER_INPUT', content: 'Filesystem fallback' },
  ]);
  const dbPath = path.join(fixture.antigravity, 'conversation_summaries.db');
  const db = new DatabaseSync(dbPath);
  try {
    db.exec('CREATE TABLE conversation_summaries (conversation_id TEXT, title TEXT, preview TEXT, workspace_uris TEXT, last_modified_time TEXT)');
    db.prepare('INSERT INTO conversation_summaries VALUES (?, ?, ?, ?, ?)')
      .run('agy-001', 'Antigravity title', 'Antigravity preview', '["file:///Alpha"]', '2026-12-11T10:00:00Z');
  } finally {
    db.close();
  }
  originals.set(dbPath, fs.readFileSync(dbPath));

  jsonl('codex', 'session_index.jsonl', [
    { id: 'cx-001', thread_name: 'Codex title', updated_at: '2026-12-11T11:00:00Z' },
  ]);
  jsonl('codex', 'sessions/2026/12/rollout-fixture.jsonl', [
    { type: 'session_meta', payload: { id: 'cx-001', cwd: 'C:\\Alpha', timestamp: '2026-12-11T09:00:00Z' } },
    ...['# AGENTS.md instructions', '<environment_context>', '<permissions instructions>',
      '<collaboration_mode>', '<app-context>', '<INSTRUCTIONS>', '<turn_aborted>']
      .map(prefix => codexMessage('user', '  ' + prefix + '\ninjected-secret')),
    codexMessage('user', 'Alpha bridge'),
    codexMessage('assistant', 'answer '.repeat(9000)),
    codexMessage('user', 'Last message'),
  ]);
  jsonl('codex', 'archived_sessions/cx-002.jsonl', [
    { type: 'session_meta', payload: { session_id: 'cx-002' } },
    codexMessage('user', 'Archived question'),
  ]);

  jsonl('qoder', 'projects/fallback-slug/qo-001.jsonl', [
    { type: 'workspace-directories', directories: ['C:\\Alpha'] },
    { type: 'user', message: { content: [{ type: 'tool_result', text: 'tool-result-secret' }, { type: 'text', text: 'Qoder bridge\nSecond line' }] } },
    { type: 'assistant', message: { content: [{ type: 'tool_use', text: 'tool-use-secret' }, { type: 'thinking', text: 'thinking-secret' }, { type: 'text', text: 'Qoder answer' }] } },
    { type: 'user', message: { content: 'Plain string' } },
  ]);
  jsonl('qoder', 'projects/fallback-slug/qo-002.jsonl', [
    { type: 'user', message: { content: 'Slug fallback' } },
  ]);
}

function script(name) {
  return fileURLToPath(new URL(name, import.meta.url));
}

function completed(child) {
  return new Promise((resolve, reject) => {
    let stdout = '';
    let stderr = '';
    child.stdout.setEncoding('utf8').on('data', chunk => { stdout += chunk; });
    child.stderr.setEncoding('utf8').on('data', chunk => { stderr += chunk; });
    child.on('error', reject);
    child.on('close', code => resolve({ code, stdout, stderr }));
  });
}

async function testMcp() {
  const child = spawn(process.execPath, [script('mcp-server.mjs')], { windowsHide: true });
  const completion = completed(child);
  const calls = [
    ['list_recent_sessions', {}],
    ['search_sessions', { query: 'bridge' }],
    ['read_session', { agent: 'qoder', session_id: 'qo-001' }],
    ['list_shared_memory', {}],
    ['read_shared_memory', { scope: 'global' }],
    ['write_shared_memory', { scope: 'project', name: 'mcp', content: 'MCP test' }],
    ['search_shared_memory', { query: 'MCP test' }],
    ['get_timeline', { include_sessions: false }],
    ['handoff_from_session', { agent: 'qoder', session_id: 'qo-001', project: 'mcp' }],
  ];
  const request = (id, method, params) => JSON.stringify({ jsonrpc: '2.0', id, method, params });
  const init = request(1, 'initialize', { protocolVersion: '2025-03-26' });
  const invalidParams = [
    undefined, null, [], 'list_recent_sessions', {}, { name: 1 },
    ...[null, [], 1, 'args'].map(args => ({ name: 'list_recent_sessions', arguments: args })),
  ];
  child.stdin.write(init.slice(0, 13));
  await new Promise(resolve => setImmediate(resolve));
  child.stdin.end([
    init.slice(13), '', request(undefined, 'notifications/initialized'), request(2, 'tools/list'),
    ...calls.map(([name, args], index) => request(index + 3, 'tools/call', { name, arguments: args })),
    request(12, 'unknown_method'), request(13, 'tools/call', { name: 'read_session', arguments: {} }),
    request(14, 'ping'), '{broken',
    ...invalidParams.map((params, index) => request(index + 15, 'tools/call', params)),
    '',
  ].join('\n'));
  const { code, stdout, stderr } = await completion;
  assert.equal(code, 0, stderr);
  assert.ok(stdout.endsWith('\n'));
  const responses = stdout.slice(0, -1).split('\n').map(line => JSON.parse(line));
  assert.deepEqual(responses.map(row => row.id),
    [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, null, ...invalidParams.map((_, index) => index + 15)]);
  assert.ok(responses.every(row => row.jsonrpc === '2.0'));
  assert.deepEqual(responses[0].result, {
    protocolVersion: '2025-03-26', capabilities: { tools: {} }, serverInfo: { name: 'agent-bridge', version: '1.0.0' },
  });
  assert.deepEqual(responses[1].result.tools.map(item => item.name), calls.map(([name]) => name));
  assert.ok(responses[1].result.tools.every(tool => tool.inputSchema.type === 'object'));
  const values = responses.slice(2, 11).map(row => {
    assert.equal(row.result.isError, undefined);
    assert.equal(row.result.content[0].type, 'text');
    return JSON.parse(row.result.content[0].text);
  });
  assert.equal(values[2].messages[0].text, 'Qoder bridge\nSecond line');
  assert.equal(values[6][0].name, 'mcp');
  assert.ok(values[7].some(row => row.ref.name === 'mcp'));
  assert.ok(values[7].every(row => row.kind !== 'session'));
  assert.equal(values[8].summary, 'Qoder bridge');
  assert.equal(values[8].project, 'mcp');
  assert.equal(responses[11].error.code, -32601);
  assert.equal(responses[12].result.isError, true);
  assert.deepEqual(responses[13].result, {});
  assert.equal(responses[14].error.code, -32700);
  for (const response of responses.slice(15)) {
    assert.deepEqual(response.error, { code: -32602, message: 'Invalid params' });
  }
}

function cli(args, input) {
  const result = spawnSync(process.execPath, [script('cli.mjs'), ...args, '--json'], {
    input, encoding: 'utf8', windowsHide: true, timeout: 10000,
  });
  assert.equal(result.status, 0, result.error?.message ?? result.stderr);
  return JSON.parse(result.stdout);
}

try {
  seed();
  const { qoderDirs } = await import('./lib/paths.mjs');
  assert.deepEqual(qoderDirs, [fixture.qoder]);
  const home = path.join(root, 'home');
  const dirs = ['.qoder-cn', '.qoder'].map(dir => path.join(home, dir));
  for (const [i, dir] of dirs.entries()) {
    const folder = path.join(dir, 'projects', 'sample');
    fs.mkdirSync(folder, { recursive: true });
    for (const id of ['shared', 'unique-' + i]) {
      const file = path.join(folder, id + '.jsonl');
      fs.writeFileSync(file, JSON.stringify({ type: 'user', message: { content: 'copy-' + i } }));
      fs.utimesSync(file, 100 + i, 100 + i);
    }
  }
  const env = { ...process.env, USERPROFILE: home, HOME: home };
  delete env.AGENT_BRIDGE_QODER_DIR;
  const probe = spawnSync(process.execPath, ['--input-type=module', '-e', `
    import { qoderDirs } from './lib/paths.mjs';
    import { listRecentSessions, readSession } from './lib/sessions.mjs';
    const agent = 'qoder';
    console.log(JSON.stringify([qoderDirs, listRecentSessions({ agent }), readSession({ agent, session_id: 'shared' })]));
  `], { cwd: script('.'), env, windowsHide: true, encoding: 'utf8', timeout: 10000 });
  assert.equal(probe.status, 0, probe.stderr);
  const [defaults, copies, selected] = JSON.parse(probe.stdout);
  assert.deepEqual(defaults, dirs);
  assert.deepEqual(copies.map(row => row.session_id).sort(), ['shared', 'unique-0', 'unique-1']);
  assert.equal(copies.find(row => row.session_id === 'shared').title, 'copy-1');
  assert.equal(selected.title, 'copy-1');
  const { listRecentSessions, searchSessions, readSession } = await import('./lib/sessions.mjs');
  const { listSharedMemory, readSharedMemory, writeSharedMemory, deleteSharedMemory, searchSharedMemory, sanitizeName } = await import('./lib/memory.mjs');

  assert.equal(listRecentSessions().length, 6);
  assert.equal(listRecentSessions({ project: 'aLpHa' }).length, 3);
  assert.ok(listRecentSessions({ agent: 'codex', limit: 1 }).some(row => row.agent === 'codex'));
  assert.equal(listRecentSessions({ agent: 'antigravity' }).find(row => row.session_id === 'agy-001').title, 'Antigravity title');
  assert.equal(readSession({ agent: 'qoder', session_id: 'qo-002' }).workspace, 'fallback-slug');
  assert.equal(searchSessions({ query: 'ALPHA bridge' }).length, 3);
  assert.ok(searchSessions({ query: 'answer' }).every(row => row.snippets.length <= 3 &&
    row.snippets.every(snippet => snippet.length <= 242)));
  for (const query of ['metadata-secret', 'settings-secret', 'generic-secret', 'thinking-secret',
    'injected-secret', 'tool-use-secret', 'tool-result-secret']) {
    assert.deepEqual(searchSessions({ query }), [], query);
  }
  assert.deepEqual(readSession({ agent: 'antigravity', session_id: 'agy-001' }).messages.map(row => row.text),
    ['Alpha bridge @[Quote] retained', 'Visible answer']);
  assert.deepEqual(readSession({ agent: 'qoder', session_id: 'qo-001' }).messages.map(row => row.text),
    ['Qoder bridge\nSecond line', 'Qoder answer', 'Plain string']);
  assert.equal(readSession({ agent: 'codex', session_id: 'cx-001', tail: 1 }).messages[0].index, 2);
  const [clipped] = readSession({ agent: 'codex', session_id: 'cx-001', offset: 1, tail: 1, max_chars: 40 }).messages;
  assert.equal(clipped.index, 1);
  assert.equal(clipped.text.length, 40);
  assert.ok(clipped.text.endsWith('…'));
  assert.equal(readSession({ agent: 'codex', session_id: 'cx-001', offset: 1, tail: 1, max_chars: 50000 }).messages[0].text.length, 40000);
  assert.equal(readSession({ agent: 'codex', session_id: 'cx-002' }).session_id, 'cx-002');
  assert.equal(readSession({ agent: 'codex', session_id: 'cx-002' }).messages[0].text, 'Archived question');
  assert.equal(readSession({ agent: 'antigravity', session_id: 'agy-002' }).session_id, 'agy-002-extra');
  assert.throws(() => readSession({ agent: 'antigravity', session_id: 'agy-00' }), /Ambiguous.*agy-00[12].*agy-00[12]/);
  assert.throws(() => readSession({ agent: 'qoder', session_id: '../missing' }), /not found/);

  const logs = path.join(fixture.antigravity, 'brain', 'agy-linked', '.system_generated', 'logs');
  fs.mkdirSync(logs, { recursive: true });
  const link = path.join(logs, 'transcript.jsonl');
  const linkTarget = path.join(fixture.antigravity, 'brain', 'agy-001', '.system_generated', 'logs', 'transcript.jsonl');
  let lstatMock;
  try {
    fs.symlinkSync(linkTarget, link, 'file');
  } catch (error) {
    if (process.platform !== 'win32' || error.code !== 'EPERM') throw error;
    // Windows may require Developer Mode or elevated privileges for file symlinks.
    const lstat = fs.lstatSync;
    lstatMock = mock.method(fs, 'lstatSync', (file, options) => file === link
      ? { isSymbolicLink: () => true, isFile: () => false }
      : lstat(file, options));
  }
  try {
    assert.ok(!listRecentSessions({ agent: 'antigravity' }).some(row => row.session_id === 'agy-linked'));
    assert.throws(() => readSession({ agent: 'antigravity', session_id: 'agy-linked' }), /Session not found/);
  } finally {
    lstatMock?.mock.restore();
  }

  writeSharedMemory({ scope: 'global', content: '# Global' });
  writeSharedMemory({ scope: 'global', content: 'Global alpha', author: 'codex' });
  assert.match(readSharedMemory().content, /^# Global\n\n---\n<!-- updated: .* \| author: codex -->\nGlobal alpha$/);
  writeSharedMemory({ scope: 'project', name: '桥接.md', content: '# Alpha project' });
  assert.equal(readSharedMemory({ scope: 'project', name: '桥接' }).content, '# Alpha project');
  writeSharedMemory({ scope: 'project', name: '桥接', content: 'Bridge result', summary: 'tested' });
  assert.match(readSharedMemory({ scope: 'project', name: '桥接.md' }).content, /summary: tested -->\nBridge result$/);
  const old = writeSharedMemory({ scope: 'handoff', name: '20260101-000000-old', content: 'Old' });
  fs.utimesSync(old.path, new Date(0), new Date(0));
  const handoff = writeSharedMemory({ scope: 'handoff', author: 'qoder', summary: 'fixture', content: 'Next steps' });
  assert.match(handoff.name, /^\d{8}-\d{6}-handoff$/);
  assert.equal(readSharedMemory({ scope: 'handoff' }).name, handoff.name);
  assert.match(readSharedMemory({ scope: 'handoff' }).content, /^# Handoff: .*\n\nAuthor: qoder\nUpdated: .*\nSummary: fixture\n\nNext steps$/);
  fs.writeFileSync(path.join(fixture.memory, 'projects', 'wrong.tmp.123.md'), 'scratch');
  fs.writeFileSync(path.join(fixture.memory, 'projects', '.gitkeep'), '');
  fs.writeFileSync(path.join(fixture.memory, 'README.md'), 'House rules');
  assert.equal(listSharedMemory().length, 4);
  assert.equal(searchSharedMemory({ query: 'aLpHa RESULT' })[0].name, '桥接');
  for (const name of ['../evil', '..', 'a/b', 'a\\b', 'a:b', '', 'name\n', 'CON.md']) {
    assert.throws(() => writeSharedMemory({ scope: 'project', name, content: 'bad' }), /Invalid memory name/);
  }
  const maxName = 'a'.repeat(120);
  assert.equal(sanitizeName(maxName), maxName);
  for (const name of [maxName + 'a', '.hidden', 'trailing.']) {
    assert.throws(() => sanitizeName(name), /^Error: Invalid memory name$/);
  }

  await testMcp();
  assert.equal(cli(['sessions', 'list', '--agent', 'qoder', '--limit', '1']).length, 1);
  assert.equal(cli(['sessions', 'search', 'Alpha bridge']).length, 3);
  assert.equal(cli(['sessions', 'read', 'qoder', 'qo-001', '--tail', '1']).messages[0].index, 2);
  assert.equal(cli(['memory', 'write', '--scope', 'project', '--name', 'cli', '--stdin'], 'CLI test').name, 'cli');
  assert.equal(cli(['memory', 'read', '--scope', 'project', '--name', 'cli']).content, 'CLI test');
  assert.equal(cli(['memory', 'list', '--scope', 'project']).length, 3);
  assert.equal(cli(['memory', 'search', 'CLI test'])[0].name, 'cli');

  const { createHandoffFromSession, getTimeline } = await import('./lib/memory.mjs');
  const { callTool } = await import('./lib/tools.mjs');
  assert.throws(() => callTool('get_timeline', { include_sessions: 'false' }), /include_sessions/);
  assert.throws(() => getTimeline({ limit: -1 }), /limit/);
  assert.throws(() => writeSharedMemory({ scope: 'global', content: '', status: 'invalid' }), /status/);
  assert.equal(readSharedMemory({ scope: 'project', name: 'cli' }).project, 'cli');
  const info = { scope: 'project', name: 'structured' };
  const meta = writeSharedMemory({ ...info, content: '# Data', author: 'codex', project: 'Alpha',
    summary: 'test | status: done', status: 'blocked', next_step: 'fix\nnow' });
  const stamp = new Date(2025, 0, 2, 0, 5);
  fs.utimesSync(meta.path, stamp, stamp);
  const stored = readSharedMemory(info);
  assert.deepEqual([stored.last_author, stored.project, stored.summary, stored.status, stored.next_step, stored.date],
    ['codex', 'Alpha', 'test | status: done', 'blocked', 'fix now', '2025-01-02']);
  const changed = writeSharedMemory({ ...info, content: 'done', author: 'qoder', project: 'Beta',
    summary: 'passed', status: 'done', next_step: 'review' });
  assert.deepEqual([changed.last_author, changed.project, changed.summary, changed.status, changed.next_step],
    ['qoder', 'Beta', 'passed', 'done', 'review']);
  writeSharedMemory({ ...info, mode: 'replace', content: 'plain' });
  assert.equal(readSharedMemory(info).content, 'plain');
  const capture = createHandoffFromSession({ agent: 'qoder', session_id: 'qo-001', project: 'Alpha',
    status: 'blocked', next_step: 'retry', tail: 2 });
  const ref = { scope: 'handoff', name: capture.name };
  const body = readSharedMemory(ref).content;
  assert.match(body, /Summary: Qoder bridge\nProject: Alpha\nStatus: blocked\nNext: retry\n\n/);
  for (const part of ['qo-001', 'C:\\Alpha', '[assistant]Qoder answer', '[user]Plain string']) assert.ok(body.includes(part));
  assert.ok(!body.includes('Second line'));
  const appended = writeSharedMemory({ ...ref, mode: 'append', author: 'codex', status: 'done', content: 'ok' });
  assert.deepEqual([appended.last_author, appended.status, appended.project, appended.next_step, appended.summary],
    ['codex', 'done', 'Alpha', 'retry', 'Qoder bridge']);
  const latest = listRecentSessions({ agent: 'codex', limit: 1 })[0];
  const automatic = createHandoffFromSession({ agent: 'codex' });
  assert.equal(automatic.status, 'handoff');
  assert.ok(readSharedMemory({ scope: 'handoff', name: automatic.name }).content.includes(latest.session_id));
  const timeline = getTimeline();
  assert.deepEqual(new Set(timeline.map(row => row.kind)), new Set(['session', 'global', 'project', 'handoff']));
  assert.ok(timeline.every((row, i) => !i || row.updated_at <= timeline[i - 1].updated_at));
  assert.deepEqual(getTimeline({ limit: 2 }), timeline.slice(0, 2));
  assert.deepEqual(getTimeline({ agent: 'Codex' }), timeline.filter(row => row.agent === 'codex'));
  assert.deepEqual(getTimeline({ include_sessions: false }), timeline.filter(row => row.kind !== 'session'));
  const sessionRow = timeline.find(row => row.ref.session_id === 'cx-001');
  assert.deepEqual(sessionRow.ref, { agent: 'codex', session_id: 'cx-001', workspace: 'C:\\Alpha' });
  assert.match(sessionRow.date, /^\d{4}-\d{2}-\d{2}$/);
  assert.equal(cli(['memory', 'write', '--scope', 'global', '--mode', 'replace', '--content', 'ok',
    '--project', 'Beta', '--status', 'done', '--next-step', 'check']).next_step, 'check');
  assert.equal(cli(['handoff', 'capture', 'codex', '--session-id', 'cx-001', '--tail', '1']).summary, 'Codex title');
  assert.equal(cli(['handoff', 'capture', 'qoder', '--project', 'Auto']).project, 'Auto');
  assert.ok(cli(['timeline', 'list', '--include-sessions', 'true']).some(row => row.kind === 'session'));
  const memoryOnly = cli(['timeline', 'list', '--agent', 'qoder', '--include-sessions', 'false']);
  assert.ok(memoryOnly.length && memoryOnly.every(row => row.kind !== 'session' && row.agent === 'qoder'));

  const plainCli = (...args) => spawnSync(process.execPath, [script('cli.mjs'), ...args], {
    encoding: 'utf8', windowsHide: true, timeout: 10000,
  });
  const invalidFlag = plainCli('timeline', 'list', '--include-sessions', 'yes');
  assert.equal(invalidFlag.status, 1);
  assert.match(invalidFlag.stderr, /true or false/);
  const rendered = plainCli('handoff', 'capture', 'qoder', '--session-id', 'qo-001',
    '--project', 'Rendered', '--next-step', 'verify');
  assert.equal(rendered.status, 0, rendered.stderr);
  assert.match(rendered.stdout, /Rendered-handoff\.md/);
  assert.match(rendered.stdout, /Next: verify/);
  const listing = plainCli('timeline', 'list', '--agent', 'qoder', '--include-sessions', 'false');
  assert.equal(listing.status, 0, listing.stderr);
  assert.match(listing.stdout, /Rendered-handoff/);

  const deep = 'sessions/' + 'd/'.repeat(10);
  jsonl('codex', deep + 'rollout-depth-10.jsonl', [codexMessage('user', 'depth boundary')]);
  jsonl('codex', deep + 'd/rollout-depth-11.jsonl', [codexMessage('user', 'depth boundary')]);
  assert.deepEqual(searchSessions({ agent: 'codex', query: 'depth boundary' }).map(row => row.session_id), ['depth-10']);

  const large = path.join(fixture.codex, 'archived_sessions', 'oversized.jsonl');
  fs.writeFileSync(large, JSON.stringify(codexMessage('user', 'oversized payload only')) + '\n');
  fs.truncateSync(large, 32 * 1024 * 1024 + 1);
  assert.deepEqual(searchSessions({ agent: 'codex', query: 'oversized payload only' }), []);

  jsonl('codex', 'archived_sessions/cx-preferred.jsonl', [codexMessage('user', 'Filename match')]);
  jsonl('codex', 'archived_sessions/alias.jsonl', [
    { type: 'session_meta', payload: { id: 'cx-prefix-alias' } },
  ]);
  assert.equal(readSession({ agent: 'codex', session_id: 'cx-pre' }).session_id, 'cx-preferred');
  assert.equal(readSession({ agent: 'codex', session_id: 'cx-prefix' }).session_id, 'cx-prefix-alias');

  for (const status of ['paused', 'canceled']) {
    writeSharedMemory({ ...info, status, content: '更新状态' });
    assert.equal(readSharedMemory(info).status, status);
  }
  writeSharedMemory({ ...ref, mode: 'replace', content: body + '\n修订', author: '人工',
    project: '新版', summary: '进展', status: 'paused', next_step: '复核' });
  const edited = readSharedMemory(ref);
  assert.equal(edited.content.match(/^# Handoff:/gm).length, 1);
  assert.ok(edited.content.startsWith(body + '\n修订'));
  assert.deepEqual([edited.last_author, edited.project, edited.summary, edited.status, edited.next_step],
    ['人工', '新版', '进展', 'paused', '复核']);
  writeSharedMemory({ ...ref, mode: 'replace', content: edited.content, status: 'handoff', summary: '', next_step: '' });
  const cleared = readSharedMemory(ref);
  assert.deepEqual([cleared.summary, cleared.next_step], ['', '']);
  const original = { status: 'blocked', project: 'Alpha', summary: 'pending', next_step: 'retry' };
  writeSharedMemory({ ...ref, ...original, mode: 'replace', content: 'handoff body' });
  const headerBody = readSharedMemory(ref).content;
  const empty = { status: '', project: '', summary: '', next_step: '' };
  for (const changes of [...Object.keys(empty).map(key => ({ [key]: '' })), empty]) {
    writeSharedMemory({ ...ref, mode: 'replace', content: headerBody, ...changes });
    const actual = readSharedMemory(ref);
    const expected = { ...original, ...changes };
    for (const key of Object.keys(empty)) {
      assert.equal(actual[key], key === 'status' && !expected[key] ? 'handoff' : expected[key], key);
    }
  }
  for (const item of [ref, info]) {
    const { scope, name, path } = readSharedMemory(item);
    assert.deepEqual(deleteSharedMemory({ scope, name: name + '.md' }), { deleted: true, scope, name, path });
    assert.throws(() => deleteSharedMemory(item), { code: 'ENOENT' });
  }
  for (const scope of ['global', 'bad']) assert.throws(() => deleteSharedMemory({ scope }), /Cannot delete/);
  for (const name of ['../x', '', undefined, 1])
    assert.throws(() => deleteSharedMemory({ scope: 'project', name }), /Invalid memory name/);
  for (const [file, bytes] of originals) assert.deepEqual(fs.readFileSync(file), bytes, file);
  fs.unlinkSync(path.join(fixture.antigravity, 'conversation_summaries.db'));
  assert.equal(readSession({ agent: 'antigravity', session_id: 'agy-001' }).title, 'Alpha bridge @[Quote] retained');
  console.log('agent-bridge self-test passed');
} finally {
  fs.rmSync(root, { recursive: true, force: true });
}
