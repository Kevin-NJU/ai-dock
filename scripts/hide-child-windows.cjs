// Force windowsHide: true and allowlist only runtime-info.exe inside background CLI tools.
const cp = require('node:child_process');
const { EventEmitter } = require('node:events');
const { Readable } = require('node:stream');
const mod = require('node:module');

function isAllowedChild(cmd) {
    return /runtime-info\.exe$/i.test(String(cmd || '').trim().replace(/^"|"$/g, ''));
}

function disabledError() {
    return Object.assign(new Error('disabled'), { code: 'ENOENT' });
}

function fakeChild(emitError = true) {
    const ee = new EventEmitter();
    ee.stdout = Readable.from([]);
    ee.stderr = Readable.from([]);
    ee.stdin = { write() {}, end() {}, on() {} };
    ee.kill = () => true;
    ee.pid = 0;
    setImmediate(() => {
        if (emitError) ee.emit('error', disabledError());
        ee.emit('close', 1, null);
    });
    return ee;
}

function patchArgs(fn, args) {
    const copy = [...args];
    const optIdx = fn === 'exec' || fn === 'execSync' ? 1
        : (Array.isArray(copy[1]) ? 2 : 1);
    const current = copy[optIdx];
    if (typeof current === 'function') {
        copy.splice(optIdx, 0, { windowsHide: true });
    } else if (current && typeof current === 'object') {
        copy[optIdx] = { ...current, windowsHide: true };
    } else {
        copy[optIdx] = { windowsHide: true };
    }
    return copy;
}

let warned = false;
function warnBlocked(fn, cmd) {
    if (warned) return;
    warned = true;
    process.stderr.write('hide-child-windows: blocked ' + fn + ' for "' + String(cmd).slice(0, 120) + '"\n');
}

for (const fn of ['spawn', 'spawnSync', 'execFile', 'execFileSync', 'exec', 'execSync']) {
    const orig = cp[fn];
    cp[fn] = function (...args) {
        if (!isAllowedChild(args[0])) {
            warnBlocked(fn, args[0]);
            if (fn === 'spawnSync') {
                return { status: 1, stdout: '', stderr: '', error: disabledError() };
            }
            if (fn.endsWith('Sync')) {
                throw disabledError();
            }
            const cb = args.find(arg => typeof arg === 'function');
            if (cb) {
                setImmediate(() => cb(disabledError(), '', ''));
                return fakeChild(false);
            }
            return fakeChild(true);
        }
        return orig.apply(this, patchArgs(fn, args));
    };
}
mod.syncBuiltinESMExports();
module.exports = { patchArgs, isAllowedChild };
