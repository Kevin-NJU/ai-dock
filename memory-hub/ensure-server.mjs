import { spawn } from 'node:child_process';
import { closeSync, openSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { setTimeout as wait } from 'node:timers/promises';
import { logPath } from './log.mjs';

const index = process.argv.indexOf('--port');
const port = Number(index < 0 ? process.env.AMH_PORT ?? 47891 : process.argv[index + 1]);
const serverPath = fileURLToPath(new URL('./server.mjs', import.meta.url));

async function healthy(timeout = 1000) {
  try {
    const response = await fetch('http://127.0.0.1:' + port + '/api/health', {
      signal: AbortSignal.timeout(timeout), redirect: 'error',
    });
    return response.ok && (await response.json()).ok === true;
  } catch { return false; }
}

function openLog() {
  try { return openSync(logPath(), 'a'); } catch { return null; }
}

async function ensure() {
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw Error('端口无效');
  if (await healthy()) return;
  const fd = openLog();
  const child = spawn(process.execPath, [serverPath, '--port', String(port)], {
    detached: true, stdio: fd === null ? 'ignore' : ['ignore', fd, fd], windowsHide: true,
  });
  if (fd !== null) closeSync(fd);
  let failure;
  child.on('error', error => { failure = error; });
  child.unref();
  const deadline = Date.now() + 5000;
  while (Date.now() < deadline) {
    if (failure) throw failure;
    if (await healthy(Math.max(1, Math.min(1000, deadline - Date.now())))) return;
    await wait(Math.max(0, Math.min(150, deadline - Date.now())));
  }
  throw Error('侧边栏服务启动超时，详见 ' + logPath());
}
ensure().catch(error => { console.error(error.message); process.exitCode = 1; });
