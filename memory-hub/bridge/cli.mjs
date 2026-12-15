import fs from 'node:fs';
import { callTool } from './lib/tools.mjs';

const commands = {
  'sessions list': ['list_recent_sessions', [], ['agent', 'project', 'limit']],
  'sessions search': ['search_sessions', ['query'], ['agent', 'limit', 'max-files-per-agent']],
  'sessions read': ['read_session', ['agent', 'session_id'], ['tail', 'offset', 'max-chars']],
  'memory list': ['list_shared_memory', [], ['scope', 'limit']],
  'memory read': ['read_shared_memory', [], ['scope', 'name']],
  'memory write': ['write_shared_memory', [], ['scope', 'name', 'mode', 'author', 'summary', 'project', 'status', 'next-step', 'content', 'stdin']],
  'memory search': ['search_shared_memory', ['query'], ['scope', 'limit']],
  'timeline list': ['get_timeline', [], ['agent', 'limit', 'include-sessions']],
  'handoff capture': ['handoff_from_session', ['agent'], ['session-id', 'project', 'status', 'summary', 'next-step', 'tail']],
};

const help = `agent-bridge
  sessions list [--agent all|antigravity|codex|qoder] [--project TEXT] [--limit N]
  sessions search QUERY [--agent AGENT] [--limit N] [--max-files-per-agent N]
  sessions read AGENT SESSION_ID [--tail N] [--offset N] [--max-chars N]
  memory list [--scope all|global|project|handoff] [--limit N]
  memory read [--scope global|project|handoff] [--name NAME]
  memory write --scope SCOPE [--name NAME] [--mode append|replace] [--author AGENT]
               [--summary TEXT] [--project NAME] [--status STATUS] [--next-step TEXT]
               (--content TEXT | --stdin)
  memory search QUERY [--scope SCOPE] [--limit N]

  timeline list [--agent AGENT] [--limit N] [--include-sessions true|false] (default true)
  handoff capture AGENT [--session-id ID] [--project NAME] [--status STATUS]
                  [--summary TEXT] [--next-step TEXT] [--tail N] (default latest session)

STATUS: active|handoff|blocked|done
Add --json to any command for JSON output.`;

const numeric = new Set(['limit', 'tail', 'offset', 'max-chars', 'max-files-per-agent']);

function parse(argv, positional, allowed) {
  const args = Object.create(null);
  const values = [];
  const seen = new Set();
  let literal = false;
  let json = false;
  for (let index = 0; index < argv.length; index++) {
    const token = argv[index];
    if (token === '--' && !literal) {
      literal = true;
    } else if (literal || !token.startsWith('--')) {
      values.push(token);
    } else {
      const option = token.slice(2);
      if (option !== 'json' && !allowed.includes(option)) throw new Error('Unknown option: ' + token);
      if (seen.has(option)) throw new Error('Duplicate option: ' + token);
      seen.add(option);
      if (option === 'json') {
        json = true;
      } else if (option !== 'stdin') {
        const value = argv[++index];
        if (value === undefined) throw new Error('Missing value for ' + token);
        if (option === 'include-sessions') {
          if (!['true', 'false'].includes(value)) throw new Error('Expected true or false for ' + token);
          args.include_sessions = value === 'true';
          continue;
        }
        if (numeric.has(option) && !/^\d+$/.test(value)) throw new Error('Invalid number for ' + token);
        args[option.replaceAll('-', '_')] = numeric.has(option) ? Number(value) : value;
      }
    }
  }
  if (values.length !== positional.length) throw new Error('Expected arguments: ' + (positional.join(' ') || '(none)'));
  positional.forEach((key, index) => { args[key] = values[index]; });
  if (allowed.includes('stdin')) {
    if (seen.has('stdin') === seen.has('content')) throw new Error('Specify exactly one of --content or --stdin');
    if (seen.has('stdin')) args.content = fs.readFileSync(0, 'utf8');
  }
  return { args, json };
}

function render(value) {
  if (Array.isArray(value)) return value.map(render).join('\n\n');
  if (Object.hasOwn(value, 'content')) return value.content;
  if (value.kind || value.scope === 'handoff') {
    const { kind, scope, updated_at, last_author, status, project, summary, next_step, ref } = value;
    return [
      [updated_at, kind || scope, last_author, status, project].filter(Boolean).join('  '),
      value.title || value.name, value.path || ref.session_id || ref.name, summary,
      next_step && 'Next: ' + next_step, ...(value.snippets ?? []),
    ].filter(Boolean).join('\n');
  }
  if (value.session_id) {
    const heading = value.agent + ' ' + value.session_id + '  ' + value.title;
    const body = value.messages?.map(message => '[' + message.index + '] ' + message.role + '\n' + message.text) ??
      value.snippets ?? [value.preview];
    return [heading, value.workspace, value.updated_at, ...body].filter(Boolean).join('\n');
  }
  return [value.scope + '  ' + value.name, value.path, value.updated_at, ...(value.snippets ?? [])].join('\n');
}

try {
  const [group, action, ...argv] = process.argv.slice(2);
  if (group === undefined || ['help', '--help', '-h'].includes(group)) {
    console.log(help);
  } else {
    const command = group + ' ' + action;
    if (!Object.hasOwn(commands, command)) throw new Error('Unknown command: ' + command + '. Run help.');
    const [tool, positional, allowed] = commands[command];
    const { args, json } = parse(argv, positional, allowed);
    const value = callTool(tool, args);
    console.log(json ? JSON.stringify(value, null, 2) : render(value));
  }
} catch (error) {
  process.stderr.write(error.message + '\n');
  process.exitCode = 1;
}
