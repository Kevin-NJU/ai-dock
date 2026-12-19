import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

export function logPath() {
  return process.env.AMH_LOG_FILE || fileURLToPath(new URL('../memory-hub.log', import.meta.url));
}

export function logLine(message) {
  const file = logPath();
  try {
    if (fs.existsSync(file) && fs.statSync(file).size > 512 * 1024) fs.renameSync(file, file + '.1');
    fs.appendFileSync(file, new Date().toISOString() + ' ' + message + '\n');
  } catch {}
}
