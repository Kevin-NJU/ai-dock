import { listRecentSessions, readSession, searchSessions } from './sessions.mjs';
import { createHandoffFromSession, getTimeline, listSharedMemory, readSharedMemory, searchSharedMemory, writeSharedMemory } from './memory.mjs';

const string = description => ({ type: 'string', description });
const integer = (description, defaultValue, maximum) => ({
  type: 'integer', minimum: 0, description,
  ...(defaultValue === undefined ? {} : { default: defaultValue }),
  ...(maximum === undefined ? {} : { maximum }),
});
const choice = (description, values, defaultValue) => ({
  type: 'string', enum: values.split(' '), description,
  ...(defaultValue === undefined ? {} : { default: defaultValue }),
});
const agent = choice('来源 Agent / Source agent', 'all antigravity codex qoder', 'all');
const source = choice('来源 Agent / Source agent', 'antigravity codex qoder');
const scope = choice('记忆作用域 / Memory scope', 'all global project handoff', 'all');
const readableScope = choice('记忆作用域 / Memory scope', 'global project handoff', 'global');
const name = string('记忆名称，可带 .md / Memory name, optional .md');
const query = string('空白分隔的搜索词 / Space-separated search terms');
const limit = value => integer('结果数量上限 / Result limit', value);

const details = {
  project: string('项目名/Project name'), status: choice('状态/Status', 'active handoff blocked done'),
  summary: string('摘要/Summary'), next_step: string('下一步/Next step'),
};

function tool(name, description, run, properties, required = []) {
  return { name, description, inputSchema: { type: 'object', properties, required, additionalProperties: false }, run };
}

export const tools = [
  tool('list_recent_sessions', '列出近期会话 / List recent sessions', listRecentSessions, {
    agent, project: string('工作区包含的文本 / Workspace substring'), limit: limit(15),
  }),
  tool('search_sessions', '搜索已清洗的对话 / Search cleaned conversations', searchSessions, {
    query, agent, limit: limit(10), max_files_per_agent: integer('每个 Agent 的扫描上限 / Scan limit per agent', 80),
  }, ['query']),
  tool('read_session', '读取会话消息 / Read session messages', readSession, {
    agent: source, session_id: string('完整 ID 或唯一前缀 / Exact ID or unique prefix'),
    tail: integer('返回消息数 / Page size', 30), offset: integer('从零起算的消息偏移 / Zero-based message offset'),
    max_chars: integer('消息文本字符预算 / Message text character budget', 12000, 40000),
  }, ['agent', 'session_id']),
  tool('list_shared_memory', '列出共享记忆 / List shared memory', listSharedMemory, { scope, limit: limit(30) }),
  tool('read_shared_memory', '读取共享记忆 / Read shared memory', readSharedMemory, { scope: readableScope, name }),
  tool('write_shared_memory', '写入共享记忆 / Write shared memory', writeSharedMemory, {
    scope: choice('记忆作用域 / Memory scope', 'global project handoff'), name,
    content: string('Markdown 正文 / Markdown body'), mode: choice('写入模式 / Write mode', 'append replace'),
    author: string('作者 / Author'), ...details,
  }, ['scope', 'content']),
  tool('search_shared_memory', '搜索共享记忆 / Search shared memory', searchSharedMemory, { query, scope, limit: limit(20) }, ['query']),
  tool('get_timeline', '按时间查看记忆和会话/Timeline', getTimeline, {
    limit: limit(40), agent, include_sessions: { type: 'boolean', default: true, description: '包含会话/Include sessions' },
  }),
  tool('handoff_from_session', '从会话生成交接记录/Capture handoff', createHandoffFromSession, {
    agent: source, session_id: string('会话ID或唯一前缀，默认取最新会话'), ...details, tail: integer('最近消息数', 8),
  }, ['agent']),
];

export function callTool(name, args = {}) {
  const tool = tools.find(item => item.name === name);
  if (!tool) throw new Error('Unknown tool: ' + name);
  if (!args || typeof args !== 'object' || Array.isArray(args)) throw new Error('arguments must be an object');
  const { required, properties } = tool.inputSchema;
  for (const key of required) {
    if (!Object.hasOwn(args, key)) throw new Error('Missing argument: ' + key);
  }
  for (const [key, value] of Object.entries(args)) {
    if (!Object.hasOwn(properties, key)) throw new Error('Unknown argument: ' + key);
    const schema = properties[key];
    const valid = schema.type === 'integer'
      ? Number.isSafeInteger(value) && value >= schema.minimum
      : schema.type === 'boolean' ? typeof value === 'boolean' : typeof value === 'string';
    if (!valid) {
      throw new Error('Invalid argument: ' + key);
    }
    if (schema.enum && !schema.enum.includes(value)) throw new Error('Invalid argument: ' + key);
  }
  return tool.run(args);
}
