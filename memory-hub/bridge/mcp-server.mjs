import { createInterface } from 'node:readline';
import { callTool, tools } from './lib/tools.mjs';

process.stdout.on('error', error => {
  if (error.code === 'EPIPE') process.exit(0);
  process.stderr.write(error.message + '\n');
  process.exitCode = 1;
});

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function send(message) {
  process.stdout.write(JSON.stringify({ jsonrpc: '2.0', ...message }) + '\n');
}

function failure(id, code, message) {
  send({ id, error: { code, message } });
}

function handle(line) {
  if (!line.trim()) return;
  let request;
  try {
    request = JSON.parse(line);
  } catch {
    failure(null, -32700, 'Parse error');
    return;
  }
  if (request?.jsonrpc !== '2.0' || typeof request.method !== 'string' ||
      (Object.hasOwn(request, 'id') && request.id !== null && !['number', 'string'].includes(typeof request.id))) {
    failure(null, -32600, 'Invalid Request');
    return;
  }
  if (request.method === 'notifications/initialized' || !Object.hasOwn(request, 'id')) return;

  const { id, method, params } = request;
  let result;
  switch (method) {
    case 'initialize':
      result = {
        protocolVersion: params?.protocolVersion ?? '2025-03-26',
        capabilities: { tools: {} },
        serverInfo: { name: 'agent-bridge', version: '1.0.0' },
      };
      break;
    case 'ping':
      result = {};
      break;
    case 'tools/list':
      result = { tools: tools.map(({ run, ...definition }) => definition) };
      break;
    case 'tools/call':
      if (!isObject(params) || typeof params.name !== 'string' ||
          (params.arguments !== undefined && !isObject(params.arguments))) {
        failure(id, -32602, 'Invalid params');
        return;
      }
      try {
        const value = callTool(params.name, params.arguments);
        result = { content: [{ type: 'text', text: JSON.stringify(value, null, 2) }] };
      } catch (error) {
        result = { content: [{ type: 'text', text: error.message }], isError: true };
      }
      break;
    default:
      failure(id, -32601, 'Method not found');
      return;
  }
  send({ id, result });
}

const reader = createInterface({ input: process.stdin, crlfDelay: Infinity, terminal: false });
reader.on('line', handle);
reader.on('error', error => {
  process.stderr.write(error.message + '\n');
  process.exitCode = 1;
});
