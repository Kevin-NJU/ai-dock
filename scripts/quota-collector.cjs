// UI copy rule: English-only for all user-facing strings.
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const { randomUUID } = require('node:crypto');

const names = ['Codex', 'Antigravity', 'Qoder CN'];
const tangmaoSection = 'Tangmao';
const tangmaoUsageUrl = 'https://ai.1343263.xyz/v1/usage';
const tangmaoKeyName = 'TANGMAO_API_KEY';
const home = os.homedir();
const pad = n => String(n).padStart(2, '0');
const clock = d => pad(d.getHours()) + ':' + pad(d.getMinutes());
const day = d => pad(d.getMonth() + 1) + '/' + pad(d.getDate());
const percent = n => Math.round(Math.min(100, Math.max(0, n)));
const timestamp = value => {
    const time = value ? new Date(value).getTime() : NaN;
    return Number.isFinite(time) ? time : null;
};

function reset(time, pct, now, suffix) {
    if (time === null) return pct === 100 ? 'Full' : 'TBD';
    const date = new Date(time);
    if (suffix) return suffix + ' ' + day(date);
    return 'Resets ' + (date.toDateString() === now.toDateString() ? '' : day(date) + ' ') + clock(date);
}

function calcTimePct(resetMs, windowMs, now) {
    if (resetMs === null || !(windowMs > 0)) return -1;
    return percent(((resetMs - now.getTime()) / windowMs) * 100);
}

function monthlyWindowMs(resetMs, now) {
    if (resetMs === null) return null;
    const end = new Date(resetMs);
    const targetMonth = end.getMonth() - 1;
    const lastDayPrev = new Date(end.getFullYear(), targetMonth + 1, 0).getDate();
    const start = new Date(end.getFullYear(), targetMonth, Math.min(end.getDate(), lastDayPrev),
        end.getHours(), end.getMinutes(), end.getSeconds(), end.getMilliseconds());
    const windowMs = end.getTime() - start.getTime();
    if (!(windowMs > 0) || resetMs - now.getTime() > windowMs * 1.05) return null;
    return windowMs;
}

function line(label, pct, time, now, value = pct + '%', suffix, windowMs = null,
    source = '', group = '', window = '') {
    return { label, pct, time, value, reset: reset(time, pct, now, suffix),
        timePct: calcTimePct(time, windowMs, now), source, group, window };
}

function summary(header, lines, resetLine, headline) {
    if (!lines.length) throw new Error('Missing quota');
    const pct = headline?.pct ?? Math.min(...lines.map(entry => entry.pct));
    return { header, lines, pct, short: pct + '%', reset: resetLine.reset };
}

function earliest(lines, after = -Infinity) {
    return lines.filter(entry => entry.time !== null && entry.time >= after)
        .sort((a, b) => a.time - b.time)[0];
}

function lowest(lines) {
    return [...lines].sort((a, b) => a.pct - b.pct)[0];
}

function parseCodex(data, now) {
    const buckets = data.rateLimitsByLimitId || {};
    const fallback = data.rateLimits;
    const bucket = buckets.codex || (fallback?.limitId === 'codex' ? fallback : null)
        || fallback?.codex || Object.values(buckets)[0]
        || (fallback?.primary || fallback?.secondary ? fallback : Object.values(fallback || {})[0]);
    const lines = [];
    for (const [key, label, defaultMins, windowId] of [['primary', '5h Window', 300, '5h'], ['secondary', '7d Window', 10080, 'weekly']]) {
        const window = bucket?.[key];
        const windowMs = (Number.isFinite(window?.windowDurationMins) && window.windowDurationMins > 0
            ? window.windowDurationMins : defaultMins) * 60000;
        if (Number.isFinite(window?.usedPercent))
            lines.push(line(label, percent(100 - window.usedPercent), timestamp(window.resetsAt * 1000),
                now, undefined, undefined, windowMs, 'codex', 'core', windowId));
    }
    return summary('Codex · ChatGPT Plus', lines, earliest(lines, now.getTime()) || lowest(lines));
}

function parseAntigravity(data, now) {
    const lines = [];
    for (const [name, label, groupId] of [['Gemini Models', 'Gemini', 'gemini'], ['Claude and GPT models', 'Claude/GPT', 'claude-gpt']]) {
        const group = data.command.data.groups.find(item => (item.name ?? item.label ?? item.title) === name);
        for (const [window, suffix, minutes] of [['5h', '5h', 300], ['weekly', 'Weekly', 10080]]) {
            const bucket = group?.buckets.find(item => item.window === window);
            if (Number.isFinite(bucket?.remaining_fraction))
                lines.push(line(label + ' ' + suffix, percent(bucket.remaining_fraction * 100),
                    timestamp(bucket.reset_time), now, undefined, undefined, minutes * 60000,
                    'antigravity', groupId, window));
        }
    }
    const low = lowest(lines);
    return summary('Antigravity · Google AI', lines,
        (low?.time != null ? low : lines.find(entry => entry.time !== null)) || low);
}

function parseQoder(usage, account, now) {
    const lines = [];
    function add(label, pkg, total, expiry, suffix, windowMs = null, source = '', group = '') {
        if (!(total > 0) || !Number.isFinite(pkg?.remaining)) return;
        const entry = line(label, percent(pkg.remaining / total * 100), timestamp(expiry), now,
            pkg.remaining + '/' + total, suffix, windowMs, source, group, 'single');
        lines.push(entry);
        return entry;
    }
    const expiry = usage.expiresAt;
    const expMs = timestamp(expiry);
    const user = add('Primary', usage.userQuota, usage.userQuota?.total, expiry, 'Resets', monthlyWindowMs(expMs, now),
        'qoder.primary', 'primary');
    const org = usage.orgResourcePackage;
    if (org?.available) {
        const expiry = org.expiresAt ?? usage.expiresAt;
        const expMs = timestamp(expiry);
        add('Org Shared', org, org.cap, expiry, 'Resets', monthlyWindowMs(expMs, now), 'qoder.org', 'org');
    }
    for (const pkg of usage.dedicatedResourcePackages || []) {
        if (pkg.available !== true) continue;
        const i18n = pkg.displayLabels?.find(label => label.dimension === 'title')?.valueI18n;
        const rawTitle = i18n?.['en-US'] || i18n?.['en'] || i18n?.['zh-CN'] || '';
        const cleanTitle = rawTitle === 'Qoder Bot 专属积分' ? 'Qoder Bot'
            : /[^\x00-\x7F]/.test(rawTitle) || !rawTitle ? 'Dedicated Pack' : rawTitle;
        const sourceId = pkg.id ?? pkg.packageId ?? pkg.resourcePackageId ?? pkg.name ?? cleanTitle;
        add(Array.from(cleanTitle).slice(0, 16).join(''), pkg, pkg.total, pkg.expiresAt, 'Exp', null,
            'qoder.dedicated.' + sourceId, 'dedicated.' + sourceId);
    }
    return summary('Qoder CN · ' + (account.subscriptionType || 'Teams'),
        lines, (user?.time != null ? user : earliest(lines)) || user || lowest(lines), user);
}

function run(executable, args, signal, { interact, env } = {}) {
    return new Promise((resolve, reject) => {
        const child = spawn(executable, args, { windowsHide: true, signal, env, stdio: ['pipe', 'pipe', 'ignore'] });
        let output = '';
        let size = 0;
        let done = false;
        const send = message => child.stdin.write(JSON.stringify(message) + '\n');
        function finish(error, result) {
            if (done) return;
            done = true;
            child.stdin.end();
            if (child.exitCode === null && child.signalCode === null) {
                const cleanup = setTimeout(() => child.kill(), error ? 0 : 200);
                child.once('exit', () => clearTimeout(cleanup));
            }
            if (error) reject(new Error('Provider unavailable'));
            else resolve(result);
        }
        child.on('error', finish);
        child.stdin.on('error', finish);
        child.on('close', code => finish(code !== 0 || !!interact, output));
        child.stdout.setEncoding('utf8');
        child.stdout.on('data', chunk => {
            if (done) return;
            size += chunk.length;
            if (size > 4 * 1024 * 1024) return finish(true);
            output += chunk;
            if (!interact) return;
            let end;
            while (!done && (end = output.indexOf('\n')) !== -1) {
                const raw = output.slice(0, end);
                output = output.slice(end + 1);
                let message;
                try { message = JSON.parse(raw); } catch { continue; }
                try {
                    const result = interact(message, send);
                    if (result !== undefined) finish(false, result);
                } catch { finish(true); }
            }
        });
        if (interact) child.once('spawn', () => {
            if (!done) interact(null, send);
        });
        else child.stdin.end();
    });
}

async function findCodex(signal, cachedExe = '') {
    if (cachedExe && fs.existsSync(cachedExe)) return cachedExe;
    const root = 'C:\\Program Files\\WindowsApps';
    try {
        const folders = fs.readdirSync(root).filter(name => /^OpenAI\.Codex_/.test(name))
            .sort((a, b) => b.localeCompare(a, undefined, { numeric: true }));
        const executable = folders.map(name => path.join(root, name, 'app', 'resources', 'codex.exe'))
            .find(candidate => fs.existsSync(candidate));
        if (executable) return executable;
    } catch {}
    const installed = await run('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command',
        '(Get-AppxPackage -Name OpenAI.Codex | Sort-Object Version -Descending | Select-Object -First 1).InstallLocation'],
        signal).catch(() => '');
    const candidates = installed.trim() ? [path.join(installed.trim(), 'app', 'resources', 'codex.exe')] : [];
    candidates.push(path.join(home, 'AppData/Roaming/npm/node_modules/@openai/codex/node_modules/@openai/codex-win32-x64/vendor/x86_64-pc-windows-msvc/bin/codex.exe'));
    return candidates.find(candidate => fs.existsSync(candidate))
        || (await run('where.exe', ['codex.exe'], signal)).trim().split(/\r?\n/)[0];
}

async function codex(signal, now, meta = {}) {
    const blocked = new Set('OPENAI_API_KEY CODEX_API_KEY CODEX_ACCESS_TOKEN TANGMAO_API_KEY OPENAI_BASE_URL CHATGPT_BASE_URL CODEX_PROFILE NODE_OPTIONS NODE_PATH'.split(' '));
    const env = Object.fromEntries(Object.entries(process.env).filter(([key]) => !blocked.has(key.toUpperCase())));
    const args = ['app-server', '--listen', 'stdio://', '--strict-config'];
    for (const config of ['model_provider="openai"', 'chatgpt_base_url="https://chatgpt.com/backend-api"',
        'openai_base_url="https://api.openai.com/v1"', 'analytics.enabled=false', 'feedback.enabled=false',
        'check_for_update_on_startup=false']) args.push('-c', config);
    let stage = 1;
    const exe = await findCodex(signal, meta.codexExe || '');
    if (exe) meta.codexExe = exe;
    return run(exe, args, signal, { env, interact(message, send) {
        const request = (id, method, params) => send({ jsonrpc: '2.0', id, method, params });
        if (!message) return request(1, 'initialize', {
            clientInfo: { name: 'ai_dock_quota', title: 'AI Dock Quota', version: '1.0.0' },
            capabilities: { experimentalApi: false, explicitGatewayOauth: true },
        });
        if (message.method) {
            if (message.id !== undefined) {
                send({ jsonrpc: '2.0', id: message.id, error: { code: -32601, message: 'Quota-only client' } });
            }
            return;
        }
        if (message.id !== stage) return;
        if (!message.result || message.error) throw new Error();
        stage++;
        if (message.id === 1) {
            send({ jsonrpc: '2.0', method: 'initialized', params: {} });
            request(2, 'account/read', { refreshToken: false });
        } else if (message.id === 2) {
            if (message.result.account?.type !== 'chatgpt') throw new Error();
            request(3, 'account/rateLimits/read', { excludeResetCreditDetails: true, supportsLunaReserve: false });
        } else return parseCodex(message.result, now);
    } });
}

function keepAgyUpdaterIdle(stampPath, now = new Date()) {
    try {
        fs.mkdirSync(path.dirname(stampPath), { recursive: true });
        fs.closeSync(fs.openSync(stampPath, 'a'));
        fs.utimesSync(stampPath, now, now);
    } catch {}
}

async function antigravity(signal, now) {
    keepAgyUpdaterIdle(path.join(home, '.gemini', 'antigravity-cli', 'last_check.timestamp'), now);
    const output = await run(path.join(home, 'AppData/Local/agy/bin/agy.exe'), ['usage', '--json'], signal,
        { env: { ...process.env, AGY_CLI_DISABLE_AUTO_UPDATE: 'true' } });
    return parseAntigravity(JSON.parse(output), now);
}

function qoder(signal, now) {
    let account;
    return run(process.execPath, [
        '-r', path.join(__dirname, 'hide-child-windows.cjs'),
        path.join(home, 'AppData/Roaming/npm/node_modules/@qodercn-ai/qoderclicn/bundle/qoderclicn.js'),
        '-p', '--settings', '{"disableAllHooks":true}',
        '--input-format', 'stream-json', '--output-format', 'stream-json', '--no-session-persistence',
        '--strict-mcp-config', '--mcp-config', '{"mcpServers":{}}',
    ], signal, { interact(message, send) {
        const request = (id, subtype) => send({ type: 'control_request', request_id: id, request: { subtype } });
        if (!message) return request('req-1', 'initialize');
        if (message.type !== 'control_response') return;
        const envelope = message.response || {};
        if (envelope.subtype === 'error') throw new Error();
        const response = envelope.response ?? envelope;
        const id = envelope.request_id ?? message.request_id;
        if (id === 'req-1' && !account) {
            account = response.account || {};
            request('req-2', 'get_usage_info');
        } else if (id === 'req-2' && account) return parseQoder(response.usage, account, now);
    } });
}

function readUserEnvValue(name) {
    if (process.platform !== 'win32') return '';
    try {
        const result = spawnSync('reg.exe', ['query', 'HKCU\\Environment', '/v', name],
            { windowsHide: true, encoding: 'utf8', timeout: 5000 });
        if (result.status !== 0 || !result.stdout) return '';
        for (const line of result.stdout.split(/\r?\n/)) {
            const field = /^\s*\S+\s+REG_(?:EXPAND_)?SZ\s+(.*)$/i.exec(line);
            if (field) return field[1].trim();
        }
    } catch {}
    return '';
}

function parseTangmao(data) {
    const balance = Number(data?.balance ?? data?.remaining);
    if (!Number.isFinite(balance)) return null;
    const unit = /^[A-Z]{3}$/.test(String(data?.unit ?? '')) ? String(data.unit) : 'USD';
    return { balance, unit };
}

async function tangmao(signal) {
    const key = readUserEnvValue(tangmaoKeyName);
    if (!key) return null;
    const response = await fetch(tangmaoUsageUrl, { headers: { Authorization: 'Bearer ' + key }, signal });
    if (!response.ok) return null;
    return parseTangmao(await response.json());
}

function tangmaoEntry(result, previous, updatedAt) {
    const known = previous && Number.isFinite(Number(previous.balance)) && previous.balance !== '';
    if (!result) {
        return known ? { ...previous, ok: 0, stale: 1 }
            : { ok: 0, stale: 0, balance: '', unit: 'USD', updated_at: updatedAt };
    }
    return { ok: 1, stale: 0, balance: String(result.balance), unit: result.unit, updated_at: updatedAt };
}

function readCache(contents) {
    const sections = new Map();
    let entries;
    for (const raw of contents.split(/\r?\n/)) {
        const row = raw.trim();
        const section = /^\[(.+)\]$/.exec(row);
        if (section) {
            entries = {};
            sections.set(section[1], entries);
        } else {
            const field = /^(ok|stale|pct|short|reset|header|updated_at|codex_exe|balance|unit|line_count|line[1-9]\d*)=(.*)$/.exec(row);
            if (entries && field) entries[field[1]] = field[2];
        }
    }
    return sections;
}

function cacheEntry(result, previous, updatedAt) {
    if (!result) return previous?.ok === '1' ? { ...previous, stale: 1 }
        : { ok: 0, stale: 0, pct: '', short: '', reset: '', header: '', updated_at: '', line_count: 0 };
    const { pct, short, reset, header, lines } = result;
    const entries = { ok: 1, stale: 0, pct, short, reset, header, updated_at: updatedAt, line_count: lines.length };
    lines.forEach((entry, index) => {
        entries['line' + (index + 1)] = [entry.label, entry.pct, entry.value, entry.reset, entry.timePct ?? -1,
            entry.source ?? '', entry.group ?? '', entry.window ?? '']
            .map(value => String(value).replace(/[|\r\n]/g, ' ')).join('|');
    });
    return entries;
}

function serialize(entries, updatedAt, codexExe = '', tangmao = null) {
    const meta = '[Meta]\nupdated_at=' + updatedAt
        + (codexExe ? '\ncodex_exe=' + String(codexExe).replace(/[\r\n]/g, ' ') : '');
    const sections = [meta, ...names.map((name, index) =>
        ['[' + name + ']', ...Object.entries(entries[index]).map(([key, value]) =>
            key + '=' + String(value).replace(/[\r\n]/g, ' '))].join('\n'))];
    if (tangmao) {
        sections.push(['[' + tangmaoSection + ']', ...Object.entries(tangmao).map(([key, value]) =>
            key + '=' + String(value).replace(/[\r\n]/g, ' '))].join('\n'));
    }
    return sections.join('\n\n') + '\n';
}

async function collect(output) {
    let previous = new Map();
    try { previous = readCache(fs.readFileSync(output, 'utf8')); } catch (error) {
        if (error.code !== 'ENOENT') throw error;
    }
    const now = new Date();
    const meta = { codexExe: previous.get('Meta')?.codex_exe || '' };
    const results = await Promise.allSettled([signal => codex(signal, now, meta),
        signal => antigravity(signal, now), signal => qoder(signal, now), signal => tangmao(signal)]
        .map(provider => provider(AbortSignal.timeout(20000))));
    const updatedAt = clock(new Date());
    const entries = names.map((name, index) =>
        cacheEntry(results[index].value, previous.get(name), updatedAt));
    const wallet = tangmaoEntry(results[names.length].value, previous.get(tangmaoSection), updatedAt);
    const temp = output + '.' + randomUUID() + '.tmp';
    try {
        fs.mkdirSync(path.dirname(output), { recursive: true });
        fs.writeFileSync(temp, serialize(entries, updatedAt, meta.codexExe, wallet), { encoding: 'utf8', flag: 'wx' });
        fs.renameSync(temp, output);
    } finally {
        fs.rmSync(temp, { force: true });
    }
}

function selftest() {
    const assert = require('node:assert/strict');
    const { patchArgs, isAllowedChild } = require('./hide-child-windows.cjs');
    const cb = () => {};
    assert.deepEqual(patchArgs('exec', ['cmd', cb]), ['cmd', { windowsHide: true }, cb]);
    assert.deepEqual(patchArgs('exec', ['cmd', null, cb]), ['cmd', { windowsHide: true }, cb]);
    assert.deepEqual(patchArgs('execFile', ['file', ['-v'], cb]), ['file', ['-v'], { windowsHide: true }, cb]);
    assert.deepEqual(patchArgs('spawn', ['cmd', ['0'], { stdio: 'pipe' }]),
        ['cmd', ['0'], { stdio: 'pipe', windowsHide: true }]);
    assert.equal(isAllowedChild(path.join(home, '.qoder-cn', '.bin', 'umid', 'runtime-info.exe')), true);
    assert.equal(isAllowedChild('C:\\Program Files\\Git\\bin\\bash.exe'), false);
    assert.equal(isAllowedChild('%windir%\\System32\\REG.exe QUERY ...'), false);
    assert.equal(isAllowedChild('node'), false);
    const now = new Date(2026, 0, 1, 10);
    const tmpDir = path.join(os.tmpdir(), `quota-collector-${randomUUID()}`);
    const tmpStamp = path.join(tmpDir, 'last_check.timestamp');
    try {
        const earlier = new Date(now.getTime() - 60_000);
        keepAgyUpdaterIdle(tmpStamp, earlier);
        assert.ok(Math.abs(fs.statSync(tmpStamp).mtimeMs - earlier.getTime()) <= 1000);
        keepAgyUpdaterIdle(tmpStamp, now);
        assert.ok(Math.abs(fs.statSync(tmpStamp).mtimeMs - now.getTime()) <= 1000);
    } finally {
        fs.rmSync(tmpDir, { recursive: true, force: true });
    }
    const today = new Date(2026, 0, 1, 13, 5);
    const tomorrow = new Date(2026, 0, 2, 11);
    const c = parseCodex({ rateLimits: { primary: { usedPercent: 10.2, resetsAt: +today / 1000,
        windowDurationMins: 240 },
        secondary: { usedPercent: 80, resetsAt: +tomorrow / 1000 } } }, now);
    assert.deepEqual([c.pct, c.reset, c.lines[1].reset], [20, 'Resets 13:05', 'Resets 01/02 11:00']);
    assert.deepEqual(c.lines.map(entry => entry.timePct), [77, 15]);
    const a = parseAntigravity({ command: { data: { groups: [
        { name: 'Gemini Models', buckets: [{ window: '5h', remaining_fraction: 1 }] },
        { name: 'Claude and GPT models', buckets: [{ window: 'weekly', remaining_fraction: 0.245,
            reset_time: tomorrow.toISOString() }] },
    ] } } }, now);
    assert.deepEqual([a.pct, a.lines[0].reset, a.reset], [25, 'Full', 'Resets 01/02 11:00']);
    assert.deepEqual(a.lines.map(entry => entry.timePct), [-1, 15]);
    const q = parseQoder({ userQuota: { total: 2130, remaining: 2121 }, expiresAt: +new Date(2026, 0, 1),
        orgResourcePackage: { available: true, cap: 100, remaining: 50 },
        dedicatedResourcePackages: [{ available: true, total: 10, remaining: 2, expiresAt: +today,
            displayLabels: [{ dimension: 'title', valueI18n: { 'zh-CN': 'Qoder Bot 专属积分' } }] }],
    }, { organizationName: 'Example Organization', subscriptionType: 'Teams' }, new Date(2025, 11, 16, 12));
    assert.deepEqual([q.pct, q.reset, q.lines[0].value, q.lines[1].pct, q.lines[2].label, q.lines[2].reset],
        [100, 'Resets 01/01', '2121/2130', 50, 'Qoder Bot', 'Exp 01/01']);
    assert.deepEqual(q.lines.map(entry => entry.timePct), [50, 50, -1]);
    const ini = serialize([c, a, q].map(entry => cacheEntry(entry, null, '10:00')), '10:00', 'C:\\codex.exe');
    const sections = readCache(ini);
    assert.deepEqual([...sections.keys()], ['Meta', ...names]);
    assert.equal(sections.get('Meta').codex_exe, 'C:\\codex.exe');
    assert.equal(sections.get('Codex').line1, '5h Window|90|90%|Resets 13:05|77|codex|core|5h');
    assert.equal(sections.get('Qoder CN').line_count, '3');
    assert.deepEqual(cacheEntry(null, sections.get('Codex'), '10:05'), { ...sections.get('Codex'), stale: 1 });
    assert.equal(cacheEntry(null, null, '10:05').ok, 0);
    assert.equal(reset(null, 0, now), 'TBD');
    assert.deepEqual(parseTangmao({ balance: 281.99982021, unit: 'USD', remaining: 12 }),
        { balance: 281.99982021, unit: 'USD' });
    assert.equal(parseTangmao({ balance: 'nope' }), null);
    assert.equal(parseTangmao(null), null);
    const wallet = tangmaoEntry(parseTangmao({ balance: 12.5 }), null, '10:00');
    assert.deepEqual(wallet, { ok: 1, stale: 0, balance: '12.5', unit: 'USD', updated_at: '10:00' });
    assert.deepEqual(tangmaoEntry(null, wallet, '10:05'), { ...wallet, ok: 0, stale: 1 });
    assert.deepEqual(tangmaoEntry(null, null, '10:05'), { ok: 0, stale: 0, balance: '', unit: 'USD', updated_at: '10:05' });
    const walletIni = serialize([c, a, q].map(entry => cacheEntry(entry, null, '10:00')), '10:00', 'C:\\codex.exe', wallet);
    const walletSections = readCache(walletIni);
    assert.deepEqual([...walletSections.keys()], ['Meta', ...names, tangmaoSection]);
    assert.equal(walletSections.get(tangmaoSection).balance, '12.5');
    assert.equal(walletSections.get(tangmaoSection).ok, '1');
    console.log('PASS quota collector selftest');
}

Promise.resolve().then(() => process.argv[2] === '--selftest' ? selftest()
    : collect(process.argv[2] || path.join(__dirname, '..', 'data', 'quota-cache.ini'))).catch(() => {
    console.error('FAIL quota collector');
    process.exitCode = 1;
});
