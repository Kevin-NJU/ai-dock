import os from 'node:os';
import path from 'node:path';

function directory(key, ...fallback) {
  return path.resolve(process.env[`AGENT_BRIDGE_${key}_DIR`] || path.join(os.homedir(), ...fallback));
}

export const memoryDir = directory('MEMORY', '.agents', 'memory');
export const antigravityDir = directory('ANTIGRAVITY', '.gemini', 'antigravity');
export const codexDir = directory('CODEX', '.codex');
export const qoderDir = directory('QODER', '.qoder');
export const qoderDirs = process.env.AGENT_BRIDGE_QODER_DIR
  ? [qoderDir]
  : [...new Set([path.join(os.homedir(), '.qoder-cn'), qoderDir])];
