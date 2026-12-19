import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

export function logPath() {
  return process.env.AMH_LOG_FILE || fileURLToPath(new URL('../data/memory-hub.log', import.meta.url));
}

export function logLine(message) {
  const file = logPath();
  try {
    if (fs.existsSync(file) && fs.statSync(file).size > 512 * 1024) {
      fs.renameSync(file, file.replace(/\.log$/, '-old.log'));
    }
    fs.appendFileSync(file, new Date().toISOString() + ' ' + message + '\n');
  } catch {}
}
