import test from 'node:test';
import assert from 'node:assert';
import http from 'node:http';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createApp } from './server.mjs';
import { watchIdle } from './idle.mjs';

const config = { port: 0, token: 't'.repeat(32), away: true, cloud: { port: 0, key: 'c'.repeat(43) } };
const file = path.join(os.tmpdir(), `claudecat-test-${process.pid}.json`);
const saved = {};
const app = createApp(config, { makeAlerts: () => ({ notify() {}, resolved() {} }), save: (p) => Object.assign(saved, p) });
const srv = http.createServer(app);
await new Promise((r) => srv.listen(0, '127.0.0.1', r));
config.port = srv.address().port;
fs.writeFileSync(file, JSON.stringify(config));
test.after(() => { srv.close(); fs.unlinkSync(file); });

const api = async (p, body, token = config.token) => {
  const r = await fetch(`http://127.0.0.1:${config.port}${p}`, {
    method: body ? 'POST' : 'GET', headers: { authorization: `Bearer ${token}` }, body: body && JSON.stringify(body) });
  return { status: r.status, json: await r.json() };
};
const runHook = (ev) => new Promise((resolve) => {
  const c = spawn('node', ['hook.mjs'], { env: { ...process.env, CLAUDECAT_CONFIG: file } });
  let out = '';
  c.stdout.on('data', (d) => { out += d; });
  c.on('close', () => resolve(out ? JSON.parse(out) : null));
  c.stdin.end(JSON.stringify({ session_id: 's', cwd: 'C:\\code\\my-app', ...ev }));
});
const waiting = async () => {
  for (let i = 0; i < 100; i++) {
    const { json } = await api('/state');
    if (json.prompts.length) return json.prompts[0];
    await new Promise((r) => setTimeout(r, 30));
  }
  throw new Error('no prompt');
};
const roundTrip = async (ev, answer) => {
  const out = runHook(ev);
  const p = await waiting();
  assert.equal((await api('/answer', { id: p.id, ...answer(p) })).status, 200);
  return { p, out: await out };
};
const bash = { hook_event_name: 'PermissionRequest', tool_name: 'Bash', tool_input: { command: 'npm i' },
  permission_suggestions: [{ type: 'addRules', behavior: 'allow', rules: [{ toolName: 'Bash' }], destination: 'localSettings' }, { type: 'setMode', mode: 'bypassPermissions' }] };

test('rejects a wrong code', async () => assert.equal((await api('/state', null, 'x')).status, 401));
test('allow, always, deny', async () => {
  let r = await roundTrip(bash, () => ({ action: 'allow' }));
  assert.equal(r.p.project, 'my-app');
  assert.deepEqual(r.out.hookSpecificOutput.decision, { behavior: 'allow' });
  r = await roundTrip(bash, () => ({ action: 'always' }));
  assert.equal(r.out.hookSpecificOutput.decision.updatedPermissions.length, 1); // never a mode change
  r = await roundTrip(bash, () => ({ action: 'deny' }));
  assert.equal(r.out.hookSpecificOutput.decision.behavior, 'deny');
});
test('questions', async () => {
  const tool_input = { questions: [{ question: 'DB?', options: [{ label: 'SQLite' }] }] };
  const r = await roundTrip({ hook_event_name: 'PreToolUse', tool_name: 'AskUserQuestion', tool_input }, () => ({ action: 'answer', answers: { 'DB?': 'my own' } }));
  assert.equal(r.out.hookSpecificOutput.updatedInput.answers['DB?'], 'my own');
});
test('plan, form, next task', async () => {
  let r = await roundTrip({ hook_event_name: 'PermissionRequest', tool_name: 'ExitPlanMode', tool_input: { plan: 'x'.repeat(300) } }, () => ({ action: 'allow' }));
  assert.equal(r.p.long, true);
  assert.ok(r.out.hookSpecificOutput.decision.updatedInput.plan);
  r = await roundTrip({ hook_event_name: 'Elicitation', message: 'm', requested_schema: { properties: { a: { type: 'string' } } } }, () => ({ action: 'submit', content: { a: '1' } }));
  assert.deepEqual(r.out.hookSpecificOutput, { hookEventName: 'Elicitation', action: 'accept', content: { a: '1' } });
  r = await roundTrip({ hook_event_name: 'Stop', last_assistant_message: 'done' }, () => ({ action: 'reply', text: 'commit' }));
  assert.equal(r.out.decision, 'block');
});
test('not away: stays out of the way, and coming back releases', async () => {
  const out = runHook(bash);
  const p = await waiting();
  await api('/away', { on: false });
  assert.equal(await out, null);
  assert.equal((await api('/answer', { id: p.id, action: 'allow' })).status, 410);
  assert.equal(await runHook(bash), null);
  await api('/away', { on: true });
});

test('away survives a restart', () => assert.equal(saved.away, true));
test('a different command finishing does not cancel the one waiting', async () => {
  const out = runHook(bash);
  const p = await waiting();
  await runHook({ hook_event_name: 'PostToolUse', tool_name: 'Bash', tool_input: { command: 'ls' } });
  assert.equal((await api('/state')).json.prompts.length, 1);
  await runHook({ hook_event_name: 'PostToolUse', tool_name: 'Bash', tool_input: bash.tool_input });
  assert.equal((await api('/answer', { id: p.id, action: 'allow' })).status, 410);
  assert.equal(await out, null);
});
test('two chats wait side by side', async () => {
  const a = runHook(bash);
  const b = runHook({ ...bash, session_id: 's2', cwd: '/x/other' });
  while ((await api('/state')).json.prompts.length < 2) await new Promise((r) => setTimeout(r, 30));
  const { prompts } = (await api('/state')).json;
  await api('/answer', { id: prompts.find((p) => p.project === 'other').id, action: 'deny' });
  assert.equal((await b).hookSpecificOutput.decision.behavior, 'deny');
  await api('/answer', { id: prompts.find((p) => p.project === 'my-app').id, action: 'allow' });
  assert.equal((await a).hookSpecificOutput.decision.behavior, 'allow');
});
test('idle PC sends to phone, touching it hands back', async () => {
  await api('/away', { on: false });
  assert.equal(await runHook(bash), null);
  app.setIdle(true);
  const out = runHook(bash);
  await waiting();
  app.setIdle(false);
  assert.equal(await out, null);
});
test('long poll wakes on change', async () => {
  const { version } = (await api('/state')).json;
  const t = Date.now();
  const wait = api(`/wait?v=${version}`);
  setTimeout(() => api('/away', { on: true }), 150);
  const r = await wait;
  assert.equal(r.json.away, true);
  assert.ok(Date.now() - t < 3000);
});
test('notices show, then clear', async () => {
  await runHook({ hook_event_name: 'Notification', notification_type: 'elicitation_url_dialog', message: 'Sign in' });
  assert.equal((await api('/state')).json.notices[0].text, 'Sign in');
  await runHook({ hook_event_name: 'UserPromptSubmit' });
  assert.equal((await api('/state')).json.notices.length, 0);
});
test('the hook starts the server when it is not running', async () => {
  const f = path.join(os.tmpdir(), `claudecat-auto-${process.pid}.json`);
  const c = { port: 18737, token: 'z'.repeat(32), away: false, autoAway: false };
  fs.writeFileSync(f, JSON.stringify(c));
  await new Promise((resolve) => {
    const h = spawn('node', ['hook.mjs'], { env: { ...process.env, CLAUDECAT_CONFIG: f } });
    h.on('close', resolve);
    h.stdin.end(JSON.stringify({ hook_event_name: 'UserPromptSubmit', session_id: 'q', cwd: '/x/auto' }));
  });
  const headers = { authorization: `Bearer ${c.token}` };
  const s = await (await fetch('http://127.0.0.1:18737/state', { headers })).json();
  assert.equal(s.activity.project, 'auto');
  await fetch('http://127.0.0.1:18737/quit', { method: 'POST', headers });
});
test('Windows idle time is readable', { skip: process.platform !== 'win32' }, async () => {
  let stop;
  const ms = await new Promise((resolve) => { stop = watchIdle(resolve); });
  stop();
  assert.ok(ms >= 0);
});

test('uses the chat name from the desktop app, then the transcript', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'cat-titles-'));
  fs.mkdirSync(path.join(dir, 'acct', 'org'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'acct', 'org', 'local_1.json'), JSON.stringify({ cliSessionId: 'desk', title: 'Fix the login page' }));
  process.env.CLAUDECAT_SESSIONS = dir;
  const { chatName } = await import('./titles.mjs?fresh');
  assert.equal(chatName({ session_id: 'desk', cwd: 'C:\\x\\scratch-2026-12-22-d029c0' }), 'Fix the login page');
  const log = path.join(dir, 't.jsonl');
  fs.writeFileSync(log, [{ type: 'user', message: { content: 'make me a site' } }, { type: 'ai-title', aiTitle: 'Small website' }].map((x) => JSON.stringify(x)).join('\n'));
  assert.equal(chatName({ session_id: 'cli', cwd: '/x/scratch-1', transcript_path: log }), 'Small website');
  assert.equal(chatName({ session_id: 'none', cwd: '/x/scratch-1' }), 'Claude');
});

test('lists what every chat is doing', async () => {
  await runHook({ hook_event_name: 'UserPromptSubmit', session_id: 'w1', cwd: '/x/one' });
  await runHook({ hook_event_name: 'PostToolUse', session_id: 'w1', cwd: '/x/one', tool_name: 'Edit', tool_input: { file_path: 'C:\\a\\App.swift' } });
  await runHook({ hook_event_name: 'UserPromptSubmit', session_id: 'w2', cwd: '/x/two' });
  let { tasks } = (await api('/state')).json;
  assert.equal(tasks.find((t) => t.id === 'w1').step, 'Edited App.swift');
  assert.equal(tasks.find((t) => t.id === 'w2').status, 'working');
  await runHook({ hook_event_name: 'SessionEnd', session_id: 'w2', cwd: '/x/two' });
  tasks = (await api('/state')).json.tasks;
  assert.ok(!tasks.some((t) => t.id === 'w2'));
});

const cloudSrv = http.createServer(app.cloud);
await new Promise((r) => cloudSrv.listen(0, '127.0.0.1', r));
test.after(() => cloudSrv.close());
const cloudUrl = `http://127.0.0.1:${cloudSrv.address().port}`;
const runCloud = (ev, key = config.cloud.key) => new Promise((resolve) => {
  const c = spawn('node', ['../cloud/hook.mjs'], { env: { ...process.env, CLAUDECAT_URL: cloudUrl, CLAUDECAT_KEY: key } });
  let out = '';
  c.stdout.on('data', (d) => { out += d; });
  c.on('close', () => resolve(out ? JSON.parse(out) : null));
  c.stdin.end(JSON.stringify({ session_id: 's', cwd: '/home/user/axiom', ...ev }));
});
test('a cloud chat asks, and gets its answer', async () => {
  const out = runCloud({ hook_event_name: 'PreToolUse', tool_name: 'AskUserQuestion', tool_input: { questions: [{ question: 'Q?', options: [{ label: 'A' }] }] } });
  const p = await waiting();
  assert.equal(p.project, '☁ axiom');
  await api('/answer', { id: p.id, action: 'answer', answers: { 'Q?': 'A' } });
  assert.equal((await out).hookSpecificOutput.updatedInput.answers['Q?'], 'A');
});
test('a cloud chat shows up as working', async () => {
  await runCloud({ hook_event_name: 'UserPromptSubmit', session_id: 'c9' });
  for (let i = 0; i < 100; i++) {
    if ((await api('/state')).json.tasks.some((t) => t.id === 'cloud:c9')) return;
    await new Promise((r) => setTimeout(r, 30));
  }
  assert.fail('never appeared');
});
test('the public side cannot see, answer or clear anything', async () => {
  const pub = (p, body, key = config.cloud.key) => fetch(cloudUrl + p, { method: body ? 'POST' : 'GET', headers: { authorization: `Bearer ${key}` }, body: body && JSON.stringify(body) });
  for (const p of ['/state', '/wait?v=1']) assert.equal((await pub(p)).status, 404);
  for (const p of ['/answer', '/away', '/hook', '/quit', '/note']) assert.equal((await pub(p, { id: 'x' })).status, 404);
  assert.equal((await pub('/event', {}, 'wrong')).status, 401);
  assert.equal((await pub('/event', {}, config.token)).status, 401);
  const local = runHook(bash);
  const p = await waiting();
  await pub('/event', { session_id: 's', hook_event_name: 'UserPromptSubmit' });
  await pub('/event', { session_id: 's', hook_event_name: 'SessionEnd' });
  assert.equal((await api('/state')).json.prompts.length, 1);
  await api('/answer', { id: p.id, action: 'deny' });
  await local;
  assert.equal((await fetch(`http://127.0.0.1:${config.port}/state`, { headers: { authorization: `Bearer ${config.cloud.key}` } })).status, 401);
});
test('a PC that cannot be reached never holds a cloud chat up', async () => {
  const c = spawn('node', ['../cloud/hook.mjs'], { env: { ...process.env, CLAUDECAT_URL: 'http://127.0.0.1:9' } });
  c.stdin.end(JSON.stringify({ ...bash, session_id: 'x' }));
  const t = Date.now();
  assert.equal(await new Promise((r) => c.on('close', r)), 0);
  assert.ok(Date.now() - t < 9000);
});

test('dismissing a finished chat sends it nothing, and questions come first', async () => {
  const fin = runHook({ hook_event_name: 'Stop', session_id: 'f1', last_assistant_message: 'All done' });
  const f = await waiting();
  const ask = runHook({ ...bash, session_id: 'f2' });
  while ((await api('/state')).json.prompts.length < 2) await new Promise((r) => setTimeout(r, 30));
  const { prompts } = (await api('/state')).json;
  assert.equal(prompts[0].kind, 'permission');
  assert.equal((await api('/answer', { id: f.id, action: 'skip' })).status, 200);
  assert.equal(await fin, null);
  await api('/answer', { id: prompts[0].id, action: 'deny' });
  await ask;
});

test('finished cards read cleanly but keep the full message', async () => {
  const said = '## Done\n\nMy report: **four** of the `added` parts, see [the page](http://x).';
  const { p } = await roundTrip({ hook_event_name: 'Stop', last_assistant_message: said }, () => ({ action: 'skip' }));
  assert.equal(p.title, 'Done My report: four of the added parts, see the page.');
  assert.equal(p.detail, said);
});

test('a card knows which Claude chat it came from', async () => {
  const ask = { hook_event_name: 'PreToolUse', tool_name: 'AskUserQuestion', tool_input: { questions: [{ question: 'Q?', options: [{ label: 'A' }] }] } };
  for (const [name, run, id, want] of [
    ['CLAUDE_CODE_BRIDGE_SESSION_ID', runHook, 'session_abc1', 'session_abc1'],
    ['CLAUDE_CODE_REMOTE_SESSION_ID', runCloud, 'cse_abc2', 'session_abc2'],
    ['CLAUDE_CODE_REMOTE_SESSION_ID', runCloud, 'session_x/../../evil', undefined],
  ]) {
    process.env[name] = id;
    const out = run(ask);
    delete process.env[name];
    const p = await waiting();
    assert.equal(p.chat, want);
    // Opening the chat hands the question back to it, unanswered.
    await api('/answer', { id: p.id, action: 'skip' });
    assert.equal(await out, null);
  }
});

test('a long finished message arrives whole', async () => {
  const said = `Start ${'word '.repeat(9000)}THE END`;
  const { p } = await roundTrip({ hook_event_name: 'Stop', last_assistant_message: said }, () => ({ action: 'skip' }));
  assert.equal(p.detail, said);
  const out = runCloud({ hook_event_name: 'Stop', last_assistant_message: said });
  const c = await waiting();
  assert.equal(c.detail, said);
  await api('/answer', { id: c.id, action: 'skip' });
  await out;
});

test('the phone sets how long a finished chat waits', async () => {
  await api('/away', { on: true });
  for (const doneSeconds of [1, 4000, '60', null]) assert.equal((await api('/settings', { doneSeconds })).status, 400);
  const out = runHook({ hook_event_name: 'Stop', session_id: 'auto', last_assistant_message: 'status only' });
  await waiting();
  assert.equal((await api('/settings', { doneSeconds: 15 })).status, 200);
  assert.equal((await api('/state')).json.doneSeconds, 15);
  assert.equal(saved.doneSeconds, 15);
  const t = Date.now();
  assert.equal(await out, null); // let go, with nothing sent to the chat
  assert.ok(Date.now() - t < 17000);
  assert.equal((await api('/state')).json.prompts.length, 0);
});
