import fs from 'node:fs';
import path from 'node:path';

export function entries(dir) {
  try {
    return fs.readdirSync(dir, { withFileTypes: true });
  } catch (error) {
    if (error.code === 'ENOENT' || error.code === 'ENOTDIR') return [];
    throw error;
  }
}

export function count(value, label, max = Number.MAX_SAFE_INTEGER) {
  if (!Number.isSafeInteger(value) || value < 0) throw new Error(label + ' must be a nonnegative integer');
  return Math.min(value, max);
}

export function tokens(query) {
  if (typeof query !== 'string' || !query.trim()) throw new Error('query must be nonempty');
  return query.trim().toLowerCase().split(/\s+/);
}

export function matches(words, text) {
  const lower = text.toLowerCase();
  return words.every(word => lower.includes(word));
}

export function snippets(words, lines, width = 240) {
  const result = [];
  for (const line of lines) {
    const lower = line.toLowerCase();
    const hits = words.map(word => lower.indexOf(word)).filter(index => index >= 0);
    if (!hits.length) continue;
    const start = Math.max(0, Math.min(...hits) - 40);
    result.push((start ? '…' : '') + line.slice(start, start + width) +
      (line.length > start + width ? '…' : ''));
    if (result.length === 3) break;
  }
  return result;
}

export function files(dir, accept, recursive = false, maxDepth = 10) {
  const found = [];
  for (const entry of entries(dir)) {
    const file = path.join(dir, entry.name);
    if (entry.isDirectory() && recursive && maxDepth > 0) {
      for (const child of files(file, accept, true, maxDepth - 1)) found.push(child);
    }
    if (entry.isFile() && accept(entry.name)) found.push(file);
  }
  return found;
}
