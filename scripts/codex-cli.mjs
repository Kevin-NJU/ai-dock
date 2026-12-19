import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));

export const TANGMAO = Object.freeze({
  name: 'Tangmao Cloud',
  baseUrl: 'https://ai.1343263.xyz',
  model: 'gpt-6.2-sol',
  envKey: 'TANGMAO_API_KEY',
});

export const ROUTE_FALLBACK_WARNING = 'codex-cli: TANGMAO key missing, using the OpenAI route';

export function normalizeRoute(value) {
  return String(value ?? '').trim().toLowerCase() === 'tangmao' ? 'tangmao' : 'openai';
}

export function readRoute(settingsPath = path.join(HERE, '..', 'data', 'settings.ini')) {
  let text;
  try { text = fs.readFileSync(settingsPath, 'utf8'); }
  catch { return 'openai'; }
  let inSettings = false;
  for (const raw of text.replace(/^\uFEFF/, '').split(/\r?\n/)) {
    const line = raw.trim();
    if (line.startsWith('[')) { inSettings = /^\[settings\]$/i.test(line); continue; }
    if (!inSettings) continue;
    const match = /^codexCliRoute\s*=\s*(.*)$/i.exec(line);
    if (match) return normalizeRoute(match[1]);
  }
  return 'openai';
}

function readUserEnvValue(name) {
  if (process.platform !== 'win32') return '';
  try {
    const result = spawnSync('reg.exe', ['query', 'HKCU\\Environment', '/v', name],
      { windowsHide: true, encoding: 'utf8', timeout: 5000 });
    if (result.status !== 0 || !result.stdout) return '';
    for (const line of result.stdout.split(/\r?\n/)) {
      const match = /^\s*\S+\s+REG_(?:EXPAND_)?SZ\s+(.*)$/i.exec(line);
      if (match) return match[1].trim();
    }
  } catch { return ''; }
  return '';
}

export function readTangmaoKey(baseEnv = process.env) {
  return readUserEnvValue(TANGMAO.envKey) || String(baseEnv[TANGMAO.envKey] ?? '').trim();
}

export function resolveRoute({ settingsPath, baseEnv = process.env, readKey = readTangmaoKey } = {}) {
  if (readRoute(settingsPath) !== 'tangmao') return { route: 'openai', key: '', fallback: false };
  const key = readKey(baseEnv);
  return key ? { route: 'tangmao', key, fallback: false } : { route: 'openai', key: '', fallback: true };
}

export function routeOverrides(route) {
  if (route !== 'tangmao') return [];
  return [
    'model_provider="tangmao"',
    'model=' + JSON.stringify(TANGMAO.model),
    'model_providers.tangmao.name=' + JSON.stringify(TANGMAO.name),
    'model_providers.tangmao.base_url=' + JSON.stringify(TANGMAO.baseUrl),
    'model_providers.tangmao.wire_api="responses"',
    'model_providers.tangmao.env_key=' + JSON.stringify(TANGMAO.envKey),
    'model_providers.tangmao.requires_openai_auth=false',
    'model_providers.tangmao.supports_websockets=false',
  ];
}

export function applyRoute(args, route, execIndex = 0) {
  const overrides = routeOverrides(route);
  if (!overrides.length || args[execIndex] !== 'exec') return args.slice();
  const out = args.slice();
  out.splice(execIndex + 1, 0, ...overrides.flatMap(value => ['-c', value]));
  return out;
}

export function buildEnv(baseEnv, key) {
  const env = { ...baseEnv };
  for (const name of Object.keys(env)) {
    if (name.toLowerCase() === TANGMAO.envKey.toLowerCase()) delete env[name];
  }
  if (key) env[TANGMAO.envKey] = key;
  return env;
}

export function resolveCodexScript() {
  if (process.env.AMH_CODEX_SCRIPT) return process.env.AMH_CODEX_SCRIPT;
  const appData = process.env.APPDATA || path.join(os.homedir(), 'AppData', 'Roaming');
  return path.join(appData, 'npm', 'node_modules', '@openai', 'codex', 'bin', 'codex.js');
}

function runSelfTest() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'codex-cli-'));
  const ini = path.join(dir, 'settings.ini');
  const write = body => fs.writeFileSync(ini, body);
  const watched = ['config.toml', 'auth.json'].map(name => path.join(os.homedir(), '.codex', name));
  const before = watched.map(file => { try { return fs.statSync(file).mtimeMs; } catch { return -1; } });
  const check = (label, run) => {
    try { run(); process.stdout.write('ok ' + label + '\n'); }
    catch (error) { process.stdout.write('FAIL ' + label + ': ' + error.message + '\n'); process.exitCode = 1; }
  };
  try {
    check('missing settings file defaults to OpenAI', () => {
      assert.equal(readRoute(path.join(dir, 'missing.ini')), 'openai');
    });
    check('route comes from the Settings section', () => {
      write('[Settings]\ncodexCliRoute=tangmao\n');
      assert.equal(readRoute(ini), 'tangmao');
      write('[Settings]\ncodexCliRoute= TANGMAO \r\n');
      assert.equal(readRoute(ini), 'tangmao');
    });
    check('unknown values and other sections stay on OpenAI', () => {
      write('[Settings]\ncodexCliRoute=weird\n');
      assert.equal(readRoute(ini), 'openai');
      write('[Other]\ncodexCliRoute=tangmao\n');
      assert.equal(readRoute(ini), 'openai');
    });
    check('OpenAI route leaves arguments untouched', () => {
      const args = ['exec', '-c', 'model_reasoning_effort=high', '-'];
      assert.deepEqual(applyRoute(args, 'openai'), args);
    });
    check('non-exec subcommands stay untouched', () => {
      assert.deepEqual(applyRoute(['app-server'], 'tangmao'), ['app-server']);
    });
    check('TANGMAO overrides follow exec and keep caller order', () => {
      const args = ['exec', '-c', 'model_reasoning_effort=high', '-'];
      const out = applyRoute(args, 'tangmao');
      const overrides = routeOverrides('tangmao');
      assert.equal(out[0], 'exec');
      assert.deepEqual(out.slice(1, 1 + overrides.length * 2), overrides.flatMap(value => ['-c', value]));
      assert.deepEqual(out.slice(1 + overrides.length * 2), args.slice(1));
    });
    check('a later caller override still wins', () => {
      assert.equal(applyRoute(['exec', '-c', 'model_provider="openai"'], 'tangmao').at(-1), 'model_provider="openai"');
    });
    check('dispatch style arguments inject after the script path', () => {
      const out = applyRoute(['codex.js', 'exec', '-'], 'tangmao', 1);
      assert.deepEqual(out.slice(0, 3), ['codex.js', 'exec', '-c']);
      assert.equal(out.at(-1), '-');
    });
    check('the key never reaches the argument list', () => {
      const args = applyRoute(['exec', '-'], 'tangmao');
      assert.deepEqual(args.filter(arg => arg.includes(TANGMAO.envKey)),
        ['model_providers.tangmao.env_key="TANGMAO_API_KEY"']);
      assert.ok(args.every(arg => !/sk-[A-Za-z0-9]/.test(arg)));
    });
    check('env carries the key only for the TANGMAO route', () => {
      assert.deepEqual(buildEnv({ PATH: 'x' }, ''), { PATH: 'x' });
      assert.equal(buildEnv({ PATH: 'x' }, 'k').TANGMAO_API_KEY, 'k');
    });
    check('an inherited key never reaches a route that did not ask for it', () => {
      assert.deepEqual(buildEnv({ PATH: 'x', TANGMAO_API_KEY: 'leak' }, ''), { PATH: 'x' });
      assert.deepEqual(buildEnv({ PATH: 'x', tangmao_api_key: 'leak' }, ''), { PATH: 'x' });
      const injected = buildEnv({ PATH: 'x', tangmao_api_key: 'leak' }, 'k');
      assert.equal(injected.TANGMAO_API_KEY, 'k');
      assert.ok(!('tangmao_api_key' in injected));
    });
    check('missing key falls back to the OpenAI route', () => {
      write('[Settings]\ncodexCliRoute=tangmao\n');
      assert.deepEqual(resolveRoute({ settingsPath: ini, baseEnv: {}, readKey: () => '' }),
        { route: 'openai', key: '', fallback: true });
      assert.deepEqual(resolveRoute({ settingsPath: ini, baseEnv: {}, readKey: () => 'k' }),
        { route: 'tangmao', key: 'k', fallback: false });
      write('[Settings]\ncodexCliRoute=openai\n');
      assert.deepEqual(resolveRoute({ settingsPath: ini, baseEnv: {}, readKey: () => 'k' }),
        { route: 'openai', key: '', fallback: false });
    });
    check('live settings resolve to a known route', () => {
      assert.ok(['openai', 'tangmao'].includes(readRoute()));
      assert.equal(typeof readTangmaoKey({}), 'string');
    });
    check('the Codex CLI entry resolves to a script path', () => {
      assert.match(resolveCodexScript(), /codex[\\/]bin[\\/]codex\.js$/);
    });
    if (fs.existsSync(resolveCodexScript())) process.stdout.write('ok the Codex CLI entry exists\n');
    else process.stdout.write('skip the Codex CLI is not installed on this machine\n');
    check('Codex config and auth files stay untouched', () => {
      assert.deepEqual(watched.map(file => { try { return fs.statSync(file).mtimeMs; } catch { return -1; } }), before);
    });
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

function main(argv) {
  if (argv[0] === '--route-selftest') return runSelfTest();
  const resolved = resolveRoute();
  if (resolved.fallback) process.stderr.write(ROUTE_FALLBACK_WARNING + '\n');
  let child;
  try {
    child = spawn(process.execPath, [resolveCodexScript(), ...applyRoute(argv, resolved.route)], {
      stdio: 'inherit', windowsHide: true, env: buildEnv(process.env, resolved.key),
    });
  } catch (error) {
    process.stderr.write('codex-cli: ' + error.message + '\n');
    process.exitCode = 1;
    return;
  }
  for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP', 'SIGBREAK'])
    process.on(signal, () => { try { child.kill(signal); } catch {} });
  child.on('error', error => {
    process.stderr.write('codex-cli: ' + error.message + '\n');
    process.exit(1);
  });
  child.on('exit', (code, signal) => process.exit(code ?? (signal ? 1 : 0)));
}

const invoked = process.argv[1] ? path.resolve(process.argv[1]) : '';
if (invoked && path.resolve(fileURLToPath(import.meta.url)).toLowerCase() === invoked.toLowerCase())
  main(process.argv.slice(2));
