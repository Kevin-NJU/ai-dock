import assert from 'node:assert/strict';
import { spawn, execFile } from 'node:child_process';
import { once, EventEmitter } from 'node:events';
import { buildCliArgs, createDispatcher, resolveCodexEffort, splitCommandLine, launchDesktopApp } from './dispatch.mjs';
import { routeOverrides } from '../scripts/codex-cli.mjs';
import { copyFile, mkdir, mkdtemp, rm, writeFile, readFile, stat, utimes } from 'node:fs/promises';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';
import { promisify } from 'node:util';
import { Script } from 'node:vm';

const root = await mkdtemp(join(tmpdir(), 'amh-'));
const server = join(import.meta.dirname, 'server.mjs');
const env = { ...process.env, AMH_CACHE_FILE: join(root, 'memory-cache.ini'), AMH_QUOTA_FILE: join(root, 'quota-cache.ini'),
  AMH_LOG_FILE: join(root, 'memory-hub.log') };
const options = { env, windowsHide:true, timeout:30000 };
let child, base;
async function request(path, status = 200, payload, headers = {}) {
  const response = await fetch(base + path, {
    method:payload ? 'POST' : 'GET',
    headers:{ 'content-type':'application/json', ...headers },
    body:payload ? JSON.stringify(payload) : undefined,
    signal:AbortSignal.timeout(8000),
  });
  const text = await response.text();
  assert.equal(response.status, status, path + ' ' + text.slice(0,200));
  assert.equal(response.headers.get('cache-control'), 'no-store');
  return response.headers.get('content-type').startsWith('application/json') ? JSON.parse(text) : text;
}

async function cache(file = env.AMH_CACHE_FILE) {
  const text = await readFile(file,'utf8');
  assert.match(text,/^\[Meta\]\r?\nok=1\r?\nupdated_at=\d\d:\d\d:\d\d\r?\n/);
  const [meta] = text.trimEnd().split(/\r?\n\r?\n/);
  const fields = Object.fromEntries(meta.split(/\r?\n/).slice(1).map(line => {
    const i = line.indexOf('=');
    assert.ok(i > 0 && Array.from(line.slice(i+1)).length <= 120);
    return [line.slice(0,i),line.slice(i+1)];
  }));
  for (const key of ['pending','running','failed','handoffs','projects','latest_title','latest_author',
    'latest_status','latest_next','latest_job_title','latest_job_target','latest_job_status']) assert.ok(key in fields);
  return fields;
}

async function testCoach() {
  const source = process.env.AMH_COACH_DIR || join(homedir(),'.agents','coach');
  const scripts = ['coach-monitor.mjs','lint-delivery.mjs'];
  const present = await Promise.all(scripts.map(name => stat(join(source,name)).then(() => true, () => false)));
  if (!present.every(Boolean)) {
    process.stdout.write('skip coach integration, no coach scripts in ' + source + '\n');
    return;
  }
  const coachRoot = join(root,'coach-fixture'), playbook = join(coachRoot,'playbook');
  const coachDir = join(coachRoot,'coach'), adapters = join(coachRoot,'adapters');
  const cacheFile = join(coachRoot,'memory-cache.ini');
  for (const dir of [join(playbook,'staging'),coachDir,adapters]) await mkdir(dir,{recursive:true});
  for (const name of scripts) await copyFile(join(source,name),join(coachDir,name));
  const save = (file,value) => writeFile(file,JSON.stringify(value,null,2) + '\n');
  const files = Array.from('abcde',name => name + '.md');
  for (const name of files) await writeFile(join(playbook,name),'教材');
  await save(join(playbook,'manifest.json'),{files,playbook_version:'9.9.9-test',stage:2,stage_total:4,
    stage_label:'隔离测试',max_total_chars:50,exemplar_count:0,sessions_studied:0});
  await writeFile(join(playbook,'staging','draft.md'),'待审正文');
  await save(join(adapters,'registry.json'),{agents:[{id:'qoder',role:'审查',enabled:true,sync_mode:'file'}]});
  await save(join(adapters,'sync-state.json'),{agents:[{id:'qoder',status:'synced',synced_version:'9.9.9-test',entry_exists:true}]});
  await save(join(coachDir,'watch-state.json'),{last_ack_at:null,studied_sessions:[]});
  await save(join(coachDir,'l0-history.json'),Array.from({length:12},(_,i) => ({
    id:'old-' + i,timestamp:'2026-01-01T00:00:' + String(i).padStart(2,'0') + 'Z',agent:'qoder',ok:true,summary:'PASS'})));
  await writeFile(join(adapters,'sync-adapters.mjs'),"process.stdout.write('fixture sync\\n');\n");
  const isolated = spawn(process.execPath,[server,'--port','0'],{...options,
    env:{...env,AMH_CACHE_FILE:cacheFile,AMH_QUOTA_FILE:join(coachRoot,'quota-cache.ini'),
      AMH_COACH_DIR:coachDir,AMH_COACH_ROOT:coachRoot},stdio:['ignore','pipe','inherit']});
  const original = base;
  try {
    const [line] = await Promise.race([
      once(isolated.stdout,'data'),
      once(isolated,'exit').then(() => { throw Error('隔离督导服务提前退出'); }),
    ]);
    base = line.toString().trim().match(/^listening (http:\/\/127\.0\.0\.1:\d+)$/)[1];
    const initial = await request('/api/coach');
    assert.equal(initial.ok,true);
    assert.equal(initial.status.playbook.playbook_version,'9.9.9-test');
    assert.equal(initial.status.agents[0].id,'qoder');
    assert.equal(initial.preview.books.length,5);
    assert.equal(initial.preview.staging[0].content,'待审正文');
    assert.equal(initial.history.length,10);
    assert.deepEqual([initial.history[0].id,initial.history.at(-1).id],['old-11','old-2']);
    assert.equal((await request('/api/overview')).coach.playbook.playbook_version,'9.9.9-test');
    const lint = await request('/api/coach/lint',200,{});
    assert.equal(lint.lint.ok,true);
    assert.equal(lint.status.l0.total_runs,13);
    const recent = (await request('/api/coach')).history;
    assert.equal(recent.length,10);
    assert.equal(recent[0].id,lint.lint.id);
    const synced = await request('/api/coach/sync',200,{});
    assert.equal(synced.output.trim(),'fixture sync');
    const before = await stat(cacheFile,{bigint:true});
    const ack = await request('/api/coach/ack',200,{});
    assert.equal(ack.ok,true);
    assert.ok(ack.status.updated_at);
    assert.notEqual((await stat(cacheFile,{bigint:true})).ino,before.ino);
    const text = await readFile(cacheFile,'utf8');
    assert.match(text,/^\[Meta\][\s\S]*\r?\n\r?\n\[Coach\]\r?\nok=1\r?\n/);
    assert.match(text,/\r?\nversion=9\.9\.9-test\r?\n/);
    await cache(cacheFile);
    assert.match(await readFile(join(coachDir,'watch-state.json'),'utf8'),/"last_ack_at": "20/);
  } finally {
    base = original;
    if (isolated.exitCode === null && isolated.signalCode === null) {
      const closed = once(isolated,'close');
      isolated.kill();
      await closed;
    }
  }
}

async function testDispatch() {
  const modulesDir = join(root, 'node_modules');
  const codexScript = process.env.AMH_CODEX_SCRIPT || join(modulesDir,'@openai','codex','bin','codex.js');
  const codexTail = ['-c', 'model_reasoning_effort=medium', '-s', 'workspace-write', '--skip-git-repo-check', '-C', root, '-'];
  const codexArgs = buildCliArgs({ target:'codex', cwd:root, effort:'medium', modulesDir });
  assert.equal(codexArgs[0], codexScript);
  assert.deepEqual(codexArgs.slice(1), ['exec', ...codexTail]);

  const tangmaoArgs = buildCliArgs({ target:'codex', cwd:root, effort:'medium', modulesDir, route:'tangmao' });
  assert.deepEqual(tangmaoArgs.slice(0, 2), [codexScript, 'exec']);
  assert.deepEqual(tangmaoArgs.slice(2, -codexTail.length), routeOverrides('tangmao').flatMap(value => ['-c', value]));
  assert.deepEqual(tangmaoArgs.slice(-codexTail.length), codexTail);
  assert.ok(!tangmaoArgs.some(arg => /sk-[A-Za-z0-9]/.test(arg)), 'route arguments never carry a key');

  const qoderArgs = buildCliArgs({ target:'qoder', cwd:root, effort:'medium', modulesDir, route:'tangmao' });
  assert.equal(qoderArgs[0], process.env.AMH_QODER_SCRIPT || join(modulesDir,'@qodercn-ai','qoderclicn','bundle','qoderclicn.js'));
  const enabled = qoderArgs.some((arg,i) => arg === '--thinking' && qoderArgs[i+1] === 'enabled');
  assert.ok(!enabled || qoderArgs.includes('--thinking-budget'));
  assert.deepEqual(qoderArgs.slice(1), ['-p', '-w', root, '-m', 'DeepSeek-V4-Pro',
    '--thinking', 'adaptive', '--reasoning-effort', 'high', '--permission-mode', 'auto']);

  const sessionsDir = join(root,'rollouts');
  assert.equal(resolveCodexEffort(sessionsDir),'low');
  await mkdir(join(sessionsDir,'nested'),{recursive:true});
  const file = join(sessionsDir,'nested','rollout-latest.jsonl');
  const old = join(sessionsDir,'rollout-old.jsonl');
  const rate = (a,b) => JSON.stringify({payload:{rate_limits:{primary:{used_percent:a},secondary:{used_percent:b}}}});
  await writeFile(old,rate(90,5));
  await utimes(old,1,1);
  await writeFile(file,'{"rate_limits":');
  assert.equal(resolveCodexEffort(sessionsDir),'low');
  await writeFile(file,rate(5,60));
  assert.equal(resolveCodexEffort(sessionsDir),'low');
  await writeFile(file,[rate(80,5),rate(5,59.9),JSON.stringify({text:'测'.repeat(21830)}),''].join('\n'));
  assert.equal(resolveCodexEffort(sessionsDir),'medium');
  await writeFile(file,JSON.stringify({payload:{rate_limits:{primary:null,secondary:null}}}));
  assert.equal(resolveCodexEffort(sessionsDir),'low');
  await writeFile(old,rate(5,10));
  await utimes(old,1,1);
  assert.equal(resolveCodexEffort(sessionsDir),'medium');
  assert.deepEqual(splitCommandLine(' "C:\\Program Files\\App.exe" --name="A B" "" "& echo x" '),
    ['C:\\Program Files\\App.exe','--name=A B','','& echo x']);
  assert.deepEqual(splitCommandLine('explorer.exe shell:AppsFolder\\App!Id'),['explorer.exe','shell:AppsFolder\\App!Id']);
  assert.deepEqual(splitCommandLine('app "a\\"b" "C:\\dir\\\\"'),['app','a"b','C:\\dir\\']);
  for (const cmd of ['','"bad','app\ncmd']) assert.throws(() => splitCommandLine(cmd),{status:400});
  await assert.rejects(launchDesktopApp('cmd.exe',file),{status:400});
  const config = join(root,'apps.ini');
  await writeFile(config,'[Claude]\nlaunch="invalid\n[Gemini]\n');
  await assert.rejects(launchDesktopApp('Claude',config),{status:400});
  await assert.rejects(launchDesktopApp('Gemini',config),{status:404});

  const children = [], launched = [];
  function runner(input) {
    const mock = Object.assign(new EventEmitter(),{input,pid:100 + children.length,
      stdout:new EventEmitter(),stderr:new EventEmitter(),kill() { this.killed = true; }});
    children.push(mock);
    return mock;
  }
  for (const key of Object.keys(env).filter(key => key.startsWith('AGENT_BRIDGE_'))) process.env[key] = env[key];
  process.env.AMH_DEFAULT_CWD = root;
  const { createServer } = await import('./server.mjs');
  const cacheFile = join(root,'dispatch-cache.ini');
  const service = createServer({port:0,cacheFile,dispatchRunner:runner,sessionsDir,quotaFile:env.AMH_QUOTA_FILE,
    appLauncher:async app => launched.push(app)});
  await once(service,'listening');
  const original = base;
  base = 'http://127.0.0.1:' + service.address().port;
  try {
    const route = '/api/dispatch', cancel = route + '/cancel', launch = '/api/launch-app';
    const payload = {scope:'project',name:'demo',target:'codex',cwd:root,extra_note:'只做回归'};
    const cross = {Origin:'https://evil.example'};
    await request(route,403,payload,cross);
    await request(launch,403,{app:'Claude'},cross);
    await request(launch,400,{app:'cmd.exe'});
    assert.deepEqual(launched,[]);
    assert.deepEqual(await request(launch,200,{app:'Qoder CN'}),{ok:true,app:'Qoder CN'});
    assert.deepEqual(launched,['Qoder CN']);
    await request(route,400);
    await request(route + '?id=missing',404);
    await request(cancel,404,{id:'missing'});
    for (const fields of [{target:'unknown'},{cwd:join(root,'missing')},{cwd:file},{extra_note:1}])
      await request(route,400,{...payload,...fields});
    await request(route,400,{target:'codex',cwd:root,prompt:' '});
    assert.equal(children.length,0);
    const retry = route + '/retry';
    await request(retry,404,{id:'missing'});
    await request(retry,403,{id:'missing'},cross);
    await request(route + '/preview',403,payload,cross);
    const preview = await request(route + '/preview',200,payload);
    const job = await request(route,202,{...payload,cwd:undefined});
    assert.equal(job.cwd,root);
    assert.equal((await cache(cacheFile)).running,'1');
    await request(retry,400,{id:job.id});
    const first = children[0];
    assert.equal(preview.prompt,first.input.prompt);
    assert.equal(first.input.effort,'medium');
    assert.equal(first.input.id,job.id);
    for (const part of ['demo','测试正文','Alpha进展','只做回归','核实工作区','agent-bridge','write_shared_memory'])
      assert.ok(first.input.prompt.includes(part),part);
    first.stdout.emit('data',Buffer.from('正在'));
    first.stderr.emit('data','验证');
    const detail = route + '?id=' + job.id;
    assert.equal((await request(detail)).output,'正在验证');
    const [item] = await request('/api/dispatches');
    assert.equal(item.tail_output,'正在验证');
    assert.ok(!('prompt' in item || 'output' in item));
    const overview = await request('/api/overview');
    assert.equal(overview.default_cwd,root);
    assert.equal(overview.counts.running,1);
    assert.deepEqual(overview.dispatches,[item]);
    const next = {target:'qoder',cwd:root.toUpperCase() + '\\.',prompt:'检查项目',extra_note:'只读'};
    assert.equal((await request(route,409,next)).error,'该目录已有派发任务正在运行');
    await request(cancel,403,{id:job.id},cross);
    assert.equal((await request(cancel,200,{id:job.id})).status,'canceled');
    assert.ok(first.killed);
    assert.equal((await cache(cacheFile)).latest_job_status,'canceled');
    assert.equal((await request(route,409,next)).error,'该目录上一个任务仍在退出，请稍后再试');
    first.emit('close',0);
    const second = await request(route,202,next);
    assert.match(children[1].input.prompt,/检查项目[\s\S]+只读/);
    await request(retry,409,{id:job.id});
    assert.equal((await request(detail)).status,'canceled');
    await request(route,409,payload);
    children[1].stdout.emit('data','测'.repeat(100000) + '末尾');
    children[1].emit('close',0);
    const done = await request(route + '?id=' + second.id);
    assert.equal(done.status,'done');
    assert.equal(done.exit_code,0);
    assert.ok(done.finished_at && Buffer.byteLength(done.output) <= 256 * 1024);
    assert.match(done.output,/^测+末尾$/);
    assert.equal((await request('/api/dispatches'))[0].tail_output.length,1200);
    assert.equal((await request('/api/overview')).counts.running,0);
    assert.equal((await cache(cacheFile)).latest_job_status,'done');
    const resumed = await request(retry,202,{id:job.id});
    assert.notEqual(resumed.id,job.id);
    assert.equal(children.at(-1).input.prompt,preview.prompt);
    children.at(-1).emit('close',0);
    const adjusted = await request(route,202,{...payload,prompt:'  微调后的指令  '});
    assert.equal(children.at(-1).input.prompt,'微调后的指令');
    children.at(-1).emit('close',1);
    assert.equal((await request('/api/overview')).counts.failed,1);
    const failed = await cache(cacheFile);
    assert.deepEqual([failed.failed,failed.running,failed.latest_job_target,failed.latest_job_status],['1','0','codex','failed']);
    const again = await request(retry,202,{id:adjusted.id});
    assert.notEqual(again.id,adjusted.id);
    for (const key of ['target','cwd','title','project','scope','name']) {
      assert.equal(adjusted[key],job[key]);
      assert.equal(again[key],job[key]);
    }
    assert.equal(children.at(-1).input.prompt,'微调后的指令');
    children.at(-1).emit('close',0);
  } finally {
    base = original;
    await new Promise(resolve => service.close(resolve));
  }
  const jobs = createDispatcher({runner,sessionsDir,maxJobs:2,routeResolver:() => ({route:'openai',key:'',fallback:false})});
  const input = {target:'codex',cwd:root,prompt:'测试'};
  const a = jobs.start(input);
  const b = jobs.start({...input,cwd:sessionsDir});
  children.at(-1).emit('close',2);
  assert.equal(jobs.get(b.id).status,'failed');
  const c = jobs.start({...input,cwd:sessionsDir});
  children.at(-1).emit('error',Error('启动失败'));
  assert.equal(jobs.get(c.id).status,'failed');
  assert.equal(jobs.get(b.id),null);
  assert.deepEqual(jobs.list().map(job => job.id),[c.id,a.id]);
  jobs.cancel(a.id);

  const routed = [];
  let current = {route:'openai',key:'',fallback:false};
  const routeRunner = input => {
    const mock = Object.assign(new EventEmitter(),{input,pid:200 + routed.length,
      stdout:new EventEmitter(),stderr:new EventEmitter(),kill() { this.killed = true; }});
    routed.push(mock);
    return mock;
  };
  const routeJobs = createDispatcher({runner:routeRunner,sessionsDir,routeResolver:() => current});
  routeJobs.start({target:'codex',cwd:root,prompt:'route a'});
  current = {route:'tangmao',key:'route-key',fallback:false};
  routeJobs.start({target:'codex',cwd:sessionsDir,prompt:'route b'});
  assert.equal(routed[0].input.route,'openai');
  assert.equal(routed[0].input.key,'');
  assert.equal(routed[1].input.route,'tangmao');
  assert.equal(routed[1].input.key,'route-key');
  routed[1].emit('close',0);
  current = {route:'openai',key:'',fallback:true};
  const warned = routeJobs.start({target:'codex',cwd:sessionsDir,prompt:'route c'});
  assert.match(routeJobs.get(warned.id).output,/TANGMAO key missing/);
  routed[2].emit('close',0);
}

try {
  for (const key of ['MEMORY','ANTIGRAVITY','CODEX','QODER']) {
    const dir = join(root,key);
    env['AGENT_BRIDGE_' + key + '_DIR'] = dir;
    await mkdir(dir);
  }
  await mkdir(join(root,'MEMORY','projects'));
  await writeFile(join(root,'MEMORY','projects','initial.md'),'# 初始项目\n\nAuthor: Qoder\nStatus: blocked\n');
  await mkdir(join(root,'CODEX','sessions'));
  await writeFile(join(root,'CODEX','sessions','rollout-c1.jsonl'),[
    {type:'session_meta',payload:{id:'c1',cwd:'demo'}},
    {type:'response_item',payload:{type:'message',role:'user',content:[{type:'input_text',text:'验证会话'}]}},
  ].map(row => JSON.stringify(row)).join('\n'));
  await mkdir(join(root,'QODER','projects','demo'),{recursive:true});
  await writeFile(join(root,'QODER','projects','demo','q1.jsonl'),
    JSON.stringify({type:'user',message:{content:'Qoder测试'},timestamp:'2020-01-01T12:00:00Z'}));
  const ini = '[Codex]\nok=1\nshort=65%\npct=65\nreset=12:00\nupdated_at=now\n[Antigravity]\nshort=88%\n';
  await writeFile(env.AMH_QUOTA_FILE,ini);
  child = spawn(process.execPath,[server,'--port','0'],{...options,stdio:['ignore','pipe','inherit']});
  const [line] = await Promise.race([
    once(child.stdout,'data'),
    once(child,'exit').then(() => { throw Error('服务提前退出'); }),
  ]);
  base = line.toString().trim().match(/^listening (http:\/\/127\.0\.0\.1:\d+)$/)[1];
  const health = await request('/api/health');
  assert.ok(health.ok && health.pid === child.pid && health.port === Number(new URL(base).port));
  const launcher = await readFile(join(import.meta.dirname,'open-memory-hub.vbs'));
  assert.ok(launcher.every(byte => byte < 128));
  await promisify(execFile)(process.execPath,[join(import.meta.dirname,'ensure-server.mjs'),
    '--port',String(health.port)],options);
  assert.equal((await request('/api/health')).pid,child.pid);
  const html = await request('/');
  assert.match(html,/共享记忆侧边栏/);
  assert.ok(html.includes('<option>Qoder CN</option>'));
  assert.ok(html.includes('<option>Codex</option>'));
  const css = await request('/assets/app.css');
  assert.match(css,/860px/);
  assert.match(css,/420px/);
  assert.match(css,/\.slider/);
  assert.match(css,/@keyframes hit-ripple/);
  assert.match(css,/@property --rim-angle/);
  assert.match(css,/prefers-reduced-motion/);
  for (const [url,type,file] of [['/favicon.ico','image/x-icon','favicon.ico'],
    ['/assets/icon-256.png','image/png','icon-256.png']]) {
    const response = await fetch(base + url);
    assert.equal(response.status,200);
    assert.equal(response.headers.get('content-type'),type);
    const bytes = Buffer.from(await response.arrayBuffer());
    assert.deepEqual(bytes,await readFile(join(import.meta.dirname,'public',file)));
    if (file === 'favicon.ico') {
      assert.equal(bytes.readUInt16LE(4),4);
      [16,32,48,256].forEach((size,i) => {
        const offset = bytes.readUInt32LE(18 + i * 16);
        assert.equal(bytes.readUInt32BE(offset),0x89504e47);
        assert.equal(bytes.readUInt32BE(offset+16),size);
        assert.equal(bytes.readUInt32BE(offset+20),size);
      });
    }
  }
  const manifest = await fetch(base + '/manifest.webmanifest');
  assert.equal(manifest.status,200);
  assert.equal(manifest.headers.get('content-type'),'application/manifest+json; charset=utf-8');
  assert.equal((await manifest.json()).icons[0].src,'/assets/icon-256.png');
  const js = await request('/assets/app.js');
  new Script(js);
  assert.doesNotMatch(js,/innerHTML/);
  assert.match(js,/syncSlider/);
  assert.match(js,/hit-layer/);
  assert.match(js,/ripple/);
  await request('/assets/..%2fserver.mjs',404);
  await request('/assets/server.mjs',404);
  const start = await request('/api/overview');
  assert.equal(start.quotas.length,2);
  assert.equal(start.quotas[0].pct,65);
  assert.equal(start.sessions.length,2);
  assert.equal(start.counts.pending,1);
  assert.equal((await cache()).latest_title,'初始项目');
  await testCoach();
  const memory = '/api/memory';
  const record = {scope:'project',name:'demo',author:'Codex',content:'测试正文',summary:'Alpha进展',next_step:'回归'};
  for (const headers of [{Origin:'https://evil.example'},{Origin:'null'},{Referer:'http://localhost.evil.example/'}])
    await request(memory,403,record,headers);
  await request(memory,413,{...record,content:'大'.repeat(90000)});
  await request(memory,415,record,{'Content-Type':'text/plain'});
  await request(memory,400,{...record,name:'../x'});
  await request(memory,400,{scope:'project'});
  await request(memory + '?scope=project&name=demo',404);
  const cacheBefore = await stat(env.AMH_CACHE_FILE,{bigint:true});
  const written = await request(memory,200,record,{Origin:base,Referer:base + '/'});
  assert.notEqual((await stat(env.AMH_CACHE_FILE,{bigint:true})).ino,cacheBefore.ino);
  assert.equal(written.name,'demo');
  assert.equal(written.path,join(root,'MEMORY','projects','demo.md'));
  assert.match((await request(memory + '?scope=project&name=demo')).content,/测试正文/);
  await testDispatch();
  const filtered = await request('/api/overview?q=alpha+CODEX&agent=codex');
  assert.equal(filtered.counts.projects,1);
  assert.equal(filtered.sessions.length,0);
  assert.equal(filtered.timelineGroups[0].items[0].ref.name,'demo');
  for (const [agent,id,text] of [['codex','c1','验证会话'],['qoder','q1','Qoder测试']]) {
    const session = await request('/api/session?agent=' + agent + '&session_id=' + id + '&tail=20');
    assert.equal(session.messages[0].text,text);
  }
  const capture = '/api/handoff/from-session';
  const input = {agent:'codex',session_id:'c1',project:'demo'};
  await request(capture,403,input,{Origin:'https://evil.example'});
  const handoff = await request(capture,200,input);
  assert.equal((await cache()).handoffs,'1');
  const groups = (await request('/api/overview')).timelineGroups;
  assert.ok(groups.some(group => group.date === handoff.date && group.items.some(item =>
    item.kind === 'handoff' && item.ref.name === handoff.name)));
  assert.ok(groups.length >= 2 && groups[0].date > groups.at(-1).date);
  await request(memory,200,{scope:'handoff',name:handoff.name,author:'人工',mode:'append',
    status:'done',content:'已验证'});
  const updated = await request(memory + '?scope=handoff&name=' + encodeURIComponent(handoff.name));
  assert.equal(updated.status,'done');
  assert.equal(updated.last_author,'人工');
  assert.match(updated.content,/验证会话[\s\S]+已验证/);
  const ref = {scope:'handoff',name:handoff.name};
  const read = memory + '?scope=handoff&name=' + encodeURIComponent(ref.name);
  for (const status of ['paused','canceled','done','handoff']) {
    await request(memory,200,{...ref,mode:'replace',author:'Qoder',content:updated.content,status,next_step:'检查'});
    const edited = await request(read);
    assert.equal(edited.content.match(/^# Handoff:/gm).length,1);
    assert.deepEqual([edited.status,edited.last_author,edited.next_step],[status,'Qoder','检查']);
    const overview = await request('/api/overview');
    assert.equal(overview.pending.some(row => row.name === ref.name),status === 'handoff');
    const snapshot = await cache();
    assert.equal(snapshot.pending,String(overview.counts.pending));
    if (status === 'handoff') assert.equal(snapshot.latest_title,edited.first_heading);
  }
  const remove = memory + '/delete';
  await request(remove,403,ref,{Origin:'https://evil.example'});
  await request(remove,400,{scope:'global',name:'GLOBAL'});
  await request(remove,400,{scope:'project',name:'../x'});
  assert.equal((await request(remove,200,ref)).deleted,true);
  await request(read,404);
  await request(remove,404,ref);
  assert.equal((await cache()).handoffs,'0');
  await request('/api/session?agent=unknown&session_id=c1',400);
  await request('/api/session?agent=codex&session_id=c1&tail=abc',400);
  await request('/api/session?agent=codex&session_id=missing',404);
  assert.equal(await readFile(env.AMH_QUOTA_FILE,'utf8'),ini);
  await writeFile(env.AMH_QUOTA_FILE,'[bad');
  assert.deepEqual((await request('/api/overview')).quotas,[]);
  await rm(env.AMH_QUOTA_FILE);
  assert.deepEqual((await request('/api/overview')).quotas,[]);
  const {stdout} = await promisify(execFile)(process.execPath,[server,'--selftest'],options);
  assert.equal(stdout.trim(),'selftest passed');
} finally {
  if (child?.pid && child.exitCode === null && child.signalCode === null) {
    const closed = once(child,'close');
    child.kill();
    await closed;
  }
  await rm(root,{recursive:true,force:true,maxRetries:3});
}
console.log('agent-memory-sidebar test passed');
