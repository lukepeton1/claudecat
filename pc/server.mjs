import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawn, spawnSync } from 'node:child_process';
import { pathToFileURL, fileURLToPath } from 'node:url';
import { toPrompt, toHookOutput, describeStep, chatId } from './lib.mjs';
import { telegram } from './telegram.mjs';
import { watchIdle } from './idle.mjs';
import { chatName } from './titles.mjs';

export const configPath = () => process.env.CLAUDECAT_CONFIG ?? path.join(os.homedir(), '.claudecat.json');
// Next to this file, so it is easy to find and share. It never holds questions or commands.
export const logPath = () => path.join(path.dirname(fileURLToPath(import.meta.url)), 'claudecat.log');

// A fingerprint of the server's own files, to notice when they have been updated.
const here = path.dirname(fileURLToPath(import.meta.url));
const parts = ['server.mjs', 'lib.mjs', 'titles.mjs', 'idle.mjs', 'telegram.mjs'].map((f) => path.join(here, f));
const build = () => parts.reduce((h, f) => h.update(fs.readFileSync(f)), crypto.createHash('sha256')).digest('hex');

// Things Claude Code only announces. They can be seen on the phone but not answered from it.
const NOTICES = new Set(['permission_prompt', 'elicitation_dialog', 'elicitation_url_dialog', 'agent_needs_input']);

export function createApp(config, { makeAlerts = telegram, save = () => {}, log = () => {}, quit = () => {} } = {}) {
  const pending = new Map(); // id -> { prompt, ev, res, timer }
  const notices = new Map(); // session -> notice
  const tasks = new Map(); // session -> what that chat is doing
  const heard = new Set();
  const waiters = new Set();
  let version = Date.now(); // never repeats after a restart
  let away = !!config.away;
  let idle = false;
  let activity = { status: 'idle', project: '', text: '' };

  const chats = new Map(); // session -> its id at claude.ai/code, when it has one
  const changed = () => { version += 1; for (const w of [...waiters]) w(); };
  const setActivity = (next) => {
    const different = next.status !== activity.status || next.project !== activity.project;
    activity = next;
    if (different) changed();
  };
  const shown = () => [...tasks.values()].sort((a, b) => (a.status === b.status ? a.since - b.since : a.status === 'working' ? -1 : 1));
  let stepTimer = null;
  const task = (session, project, status, step) => {
    if (!session) return;
    const old = tasks.get(session);
    const now = Date.now();
    const fresh = !old || (status === 'working' && old.status !== 'working');
    tasks.set(session, { id: session, chat: chats.get(session), project, status, step: step ?? (fresh ? '' : old.step), since: fresh ? now : old.since, at: now });
    if (fresh || old.status !== status || old.project !== project) changed();
    // Steps come thick and fast, so pass them on every few seconds at most.
    else if (old.step !== tasks.get(session).step) stepTimer ??= setTimeout(() => { stepTimer = null; changed(); }, 4000);
  };
  const tidy = setInterval(() => {
    for (const id of chats.keys()) if (!tasks.has(id) && !notices.has(id) && ![...pending.values()].some((p) => p.prompt.session === id)) chats.delete(id);
    for (const [id, t] of tasks) {
      const waiting = [...pending.values()].some((p) => p.prompt.session === id);
      // Stopping Claude by hand sends no event, so silence is the only clue.
      if (!waiting && Date.now() - t.at > (t.status === 'working' ? 20 : 10) * 60000) { tasks.delete(id); changed(); }
    }
  }, 30000);
  tidy.unref();
  const toPhone = () => away || idle;
  // How long a finished chat waits for a reply before it is let go. Set from the phone.
  let doneSeconds = config.doneSeconds ?? 600;
  const state = () => ({
    version, away, idle, doneSeconds, activity, tasks: shown(),
    // Questions first: a finished chat never hides one.
    prompts: [...pending.values()].map((p) => p.prompt).sort((a, b) => (a.kind === 'done') - (b.kind === 'done')), notices: [...notices.values()],
  });

  const drop = (id) => {
    const p = pending.get(id);
    if (!p) return null;
    pending.delete(id);
    clearTimeout(p.timer);
    alerts.resolved(id);
    changed();
    return p;
  };
  const finish = (id, output, why) => {
    const p = drop(id);
    if (!p) return false;
    log(`${p.prompt.kind} ${p.prompt.project}: ${why}`);
    p.res.writeHead(200, { 'content-type': 'application/json' });
    p.res.end(output ? JSON.stringify(output) : '');
    return true;
  };
  const handBack = (why) => { for (const id of [...pending.keys()]) finish(id, null, why); };
  const answer = (id, a) => {
    const p = pending.get(id);
    if (!p) return false;
    const out = toHookOutput(p.ev, p.prompt, a);
    if (!out && a.action !== 'skip') return false;
    setActivity({ status: a.action === 'skip' ? 'done' : 'working', project: p.prompt.project, text: '' });
    if (a.action !== 'skip') task(p.prompt.session, p.prompt.project, 'working');
    return finish(id, out, `answered from phone (${a.action})`);
  };
  const expire = (id, kind, seconds) => setTimeout(() => finish(id, null, kind === 'done' ? 'cleared itself' : 'timed out'), Math.max(0, seconds) * 1000);
  const alerts = makeAlerts(config.telegram ?? {}, answer);

  const authed = (req) => {
    const got = Buffer.from(req.headers.authorization ?? '');
    const want = Buffer.from(`Bearer ${config.token}`);
    return got.length === want.length && crypto.timingSafeEqual(got, want);
  };
  const body = (req) => new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', (c) => { chunks.push(c); size += c.length; if (size > 2e7) req.destroy(); });
    req.on('end', () => { try { resolve(JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}')); } catch (e) { reject(e); } });
    req.on('error', reject);
  });
  const json = (res, code, o) => { res.writeHead(code, { 'content-type': 'application/json' }); res.end(JSON.stringify(o)); };

  // The same call, not merely the same tool: Claude often runs several at once.
  const sameCall = (a, b) => a.tool_name === b.tool_name && (a.tool_name === 'AskUserQuestion'
    ? JSON.stringify(a.tool_input?.questions) === JSON.stringify(b.tool_input?.questions)
    : JSON.stringify(a.tool_input) === JSON.stringify(b.tool_input));

  function hook(ev, res) {
    const project = ev.cloud ? `☁ ${ev.title}` : chatName(ev); // what the phone shows
    const name = ev.hook_event_name;
    const ranTool = name === 'PostToolUse' || name === 'PostToolUseFailure';
    const done = () => { res.writeHead(200); res.end(); };
    if (chatId(ev.chat)) chats.set(ev.session_id, chatId(ev.chat)); else chats.delete(ev.session_id);
    if (ev.session_id && !heard.has(ev.session_id)) { heard.add(ev.session_id); log(`first word from "${project}" (${name}, ${ev.permission_mode ?? 'no mode'}, ${chatId(ev.chat) ? 'can be opened' : 'no chat link'})`); }

    if (ranTool || name === 'UserPromptSubmit' || name === 'SessionEnd') {
      for (const [id, p] of [...pending]) {
        if (p.prompt.session === ev.session_id && (!ranTool || sameCall(p.ev, ev))) finish(id, null, `settled at the computer (${name})`);
      }
    }
    if (name !== 'Notification' && notices.delete(ev.session_id)) changed();
    if (ranTool || name === 'UserPromptSubmit') setActivity({ status: 'working', project, text: ev.tool_name ?? '' });
    if (ranTool) task(ev.session_id, project, 'working', describeStep(ev));
    if (name === 'UserPromptSubmit') task(ev.session_id, project, 'working');
    if (name === 'Stop') task(ev.session_id, project, 'done');
    if (name === 'SessionEnd' && tasks.delete(ev.session_id)) changed();
    if (name === 'SessionEnd') setActivity({ status: 'idle', project: '', text: '' });
    if (name === 'Stop') setActivity({ status: 'done', project, text: String(ev.last_assistant_message ?? '').slice(0, 200) });

    if (name === 'Notification') {
      const asked = [...pending.values()].some((p) => p.prompt.session === ev.session_id);
      if (NOTICES.has(ev.notification_type) && !asked) {
        notices.set(ev.session_id, { id: ev.session_id, chat: chats.get(ev.session_id), project, text: String(ev.message ?? 'Claude needs you').slice(0, 200) });
        log(`notice ${project}: ${ev.notification_type}`);
        changed();
      }
      return done();
    }

    const prompt = toPrompt(ev);
    if (!prompt) return done();
    if (!toPhone()) { log(`${prompt.kind} ${project}: left on the computer (not away, PC in use)`); return done(); }
    prompt.project = project;
    prompt.chat = chats.get(ev.session_id);
    prompt.id = crypto.randomUUID();
    prompt.created = Date.now();
    // Finished cards clear themselves, so they never need tapping.
    const timer = expire(prompt.id, prompt.kind, prompt.kind === 'done' ? doneSeconds : config.waitSeconds ?? 3500);
    pending.set(prompt.id, { prompt, ev, res, timer });
    res.on('close', () => { if (drop(prompt.id)) log(`${prompt.kind} ${project}: closed by Claude Code`); });
    log(`${prompt.kind} ${project}: sent to phone`);
    changed();
    alerts.notify(prompt);
  }

  async function handle(req, res) {
    try {
      if (!authed(req)) return json(res, 401, { error: 'bad token' });
      const local = ['127.0.0.1', '::1', '::ffff:127.0.0.1'].includes(req.socket.remoteAddress);
      const url = new URL(req.url, 'http://x');
      if (req.method === 'POST' && (url.pathname === '/hook' || url.pathname === '/quit')) {
        if (!local) return json(res, 403, { error: 'local only' });
        if (url.pathname === '/quit') { handBack('server stopping'); json(res, 200, { ok: true }); return quit(); }
        return hook({ ...await body(req), chat: req.headers['x-chat'] }, res);
      }
      if (req.method === 'GET' && url.pathname === '/state') return json(res, 200, state());
      if (req.method === 'GET' && url.pathname === '/wait') {
        // Answers as soon as something changes, or after 25 seconds.
        if (Number(url.searchParams.get('v')) !== version) return json(res, 200, state());
        const go = () => { waiters.delete(go); clearTimeout(t); if (!res.destroyed) json(res, 200, state()); };
        const t = setTimeout(go, 25000);
        waiters.add(go);
        res.on('close', () => { waiters.delete(go); clearTimeout(t); });
        return;
      }
      if (req.method === 'POST' && url.pathname === '/answer') {
        const { id, ...a } = await body(req);
        return answer(id, a) ? json(res, 200, { ok: true }) : json(res, 410, { error: 'no longer waiting' });
      }
      if (req.method === 'POST' && url.pathname === '/note') {
        // The phone reports how quickly iOS redrew its widget.
        log(`phone: ${String((await body(req)).text ?? '').replace(/[^\x20-\x7e]/g, '').slice(0, 120)}`);
        return json(res, 200, { ok: true });
      }
      if (req.method === 'POST' && url.pathname === '/settings') {
        const n = (await body(req)).doneSeconds;
        // Claude Code itself gives up after an hour, so nothing longer can be promised.
        if (!Number.isInteger(n) || n < 15 || n > 3500) return json(res, 400, { error: 'out of range' });
        doneSeconds = n;
        save({ doneSeconds });
        log(`finished chats now clear after ${n}s`);
        // Cards already waiting follow the new time, counted from when they appeared.
        for (const [id, p] of pending) {
          if (p.prompt.kind !== 'done') continue;
          clearTimeout(p.timer);
          p.timer = expire(id, 'done', n - (Date.now() - p.prompt.created) / 1000);
        }
        changed();
        return json(res, 200, { doneSeconds });
      }
      if (req.method === 'POST' && url.pathname === '/away') {
        away = !!(await body(req)).on;
        save({ away });
        log(`away ${away ? 'on' : 'off'}`);
        changed();
        if (!toPhone()) handBack('away turned off');
        return json(res, 200, { away });
      }
      json(res, 404, { error: 'not found' });
    } catch (e) {
      if (!res.headersSent) json(res, 400, { error: e.message });
    }
  }
  // ---- Cloud chats. This is the only part the internet can reach. It takes questions and hands back their
  // answers; it cannot list chats, read anything on this PC, or approve something itself.
  const tickets = new Map(); // id -> { output, done, wake, seen, close }
  const sweep = setInterval(() => {
    for (const [id, t] of tickets) if (Date.now() - t.seen > 60000) { tickets.delete(id); t.close?.(); } // the chat stopped listening
  }, 10000);
  sweep.unref();
  const text = (v, n) => (typeof v === 'string' ? v.slice(0, n) : undefined);

  function cloudEvent(raw) {
    const ev = {
      // Never the PC's own chats: a cloud chat cannot answer or clear their questions.
      cloud: true, session_id: `cloud:${text(raw.session_id, 80) ?? 'chat'}`,
      chat: raw.chat,
      title: (text(raw.title, 140) ?? 'Cloud chat').replace(/\s+/g, ' '),
      hook_event_name: text(raw.hook_event_name, 40), tool_name: text(raw.tool_name, 120),
      tool_input: raw.tool_input && typeof raw.tool_input === 'object' ? raw.tool_input : {},
      permission_suggestions: Array.isArray(raw.permission_suggestions) ? raw.permission_suggestions : [],
      permission_mode: text(raw.permission_mode, 30), last_assistant_message: text(raw.last_assistant_message, 100000),
      message: text(raw.message, 300), notification_type: text(raw.notification_type, 60), mode: text(raw.mode, 10),
      requested_schema: raw.requested_schema && typeof raw.requested_schema === 'object' ? raw.requested_schema : {},
    };
    if (!tasks.has(ev.session_id) && tasks.size >= 60) return {};
    const t = { done: false, output: '', wake: null, seen: Date.now(), close: null };
    const res = { headersSent: false, writeHead() {}, on: (n, f) => { if (n === 'close') t.close = f; }, end: (out) => { t.done = true; t.output = out ?? ''; t.wake?.(); } };
    if (tickets.size >= 30) return {};
    hook(ev, res);
    if (t.done) return {};
    const id = crypto.randomUUID();
    tickets.set(id, t);
    return { wait: id };
  }

  let refused = 0;
  const wantKey = Buffer.from(`Bearer ${config.cloud?.key ?? ''}`);
  handle.cloud = async (req, res) => {
    try {
      const got = Buffer.from(req.headers.authorization ?? '');
      if (!config.cloud?.key || got.length !== wantKey.length || !crypto.timingSafeEqual(got, wantKey)) {
        if (Date.now() - refused > 60000) { refused = Date.now(); log(`cloud: refused a caller with ${got.length ? 'the wrong' : 'no'} secret`); }
        return json(res, 401, {});
      }
      const url = new URL(req.url, 'http://x');
      if (req.method === 'GET' && url.pathname === '/check') { log('cloud: connection check passed'); return json(res, 200, { ok: true }); }
      if (req.method === 'POST' && url.pathname === '/event') return json(res, 200, cloudEvent(await body(req)));
      if (req.method === 'GET' && url.pathname === '/event/wait') {
        const id = url.searchParams.get('id');
        const t = tickets.get(id);
        if (!t) return json(res, 200, { done: true, output: '' });
        t.seen = Date.now();
        if (!t.done) await new Promise((r) => { const timer = setTimeout(r, 20000); t.wake = () => { clearTimeout(timer); r(); }; });
        t.seen = Date.now();
        if (!t.done) return json(res, 200, { done: false });
        tickets.delete(id);
        return json(res, 200, { done: true, output: t.output });
      }
      json(res, 404, {});
    } catch {
      if (!res.headersSent) json(res, 400, {});
    }
  };

  handle.busy = () => pending.size > 0 || tickets.size > 0;
  handle.setIdle = (on) => {
    if (on === idle) return;
    idle = on;
    changed();
    if (!toPhone()) handBack('you are back at the PC');
  };
  return handle;
}

// Tailscale addresses are 100.64.0.0/10. Never listen on ordinary Wi-Fi.
export function listenAddresses() {
  const all = Object.values(os.networkInterfaces()).flat();
  const tail = all.filter((n) => n.family === 'IPv4' && /^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\./.test(n.address));
  return ['127.0.0.1', ...tail.map((n) => n.address)];
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const config = JSON.parse(fs.readFileSync(configPath(), 'utf8'));
  // Records what happened and in which project, never the questions or commands themselves.
  const log = (line) => {
    const text = `${new Date().toLocaleString()}  ${line}`;
    console.log(text);
    try {
      if (fs.existsSync(logPath()) && fs.statSync(logPath()).size > 500000) fs.renameSync(logPath(), `${logPath()}.old`);
      fs.appendFileSync(logPath(), `${text}\n`);
    } catch {}
  };
  const save = (patch) => {
    try {
      const now = JSON.parse(fs.readFileSync(configPath(), 'utf8'));
      fs.writeFileSync(configPath(), JSON.stringify({ ...now, ...patch }, null, 2), { mode: 0o600 });
    } catch (e) { log(`could not save settings: ${e.message}`); }
  };
  const handle = createApp(config, { save, log, quit: () => setTimeout(() => process.exit(0), 200) });

  const open = new Map();
  const listen = () => {
    for (const host of listenAddresses()) {
      if (open.has(host)) continue;
      const s = http.createServer(handle);
      s.requestTimeout = 0;
      open.set(host, s);
      s.on('error', (e) => {
        open.delete(host);
        if (host === '127.0.0.1') { console.log(e.code === 'EADDRINUSE' ? 'ClaudeCat is already running.' : e.message); process.exit(0); }
      });
      s.listen(config.port, host, () => log(`listening on ${host}:${config.port}`));
    }
  };
  let cloudServer;
  if (config.cloud?.key) {
    // Tailscale Funnel passes internet requests to this port, and to no other.
    const c = cloudServer = http.createServer(handle.cloud);
    c.maxConnections = 60;
    c.on('error', (e) => log(`cloud port: ${e.message}`));
    c.listen(config.cloud.port, '127.0.0.1', () => log('ready for cloud chats'));
  }
  listen();
  const relisten = setInterval(listen, 10000); // Tailscale may start later, or change address

  // The user chose automatic updates: when these files change, start again with the new ones.
  // Never while a question is waiting, and never with files that are half copied or broken.
  if (config.autoUpdate !== false) {
    const running = build();
    let seen = running;
    let bad = '';
    setInterval(() => {
      let now;
      try { now = build(); } catch { return; }
      const settled = now === seen;
      seen = now;
      if (now === running || now === bad || !settled || handle.busy()) return;
      if (parts.some((f) => spawnSync(process.execPath, ['--check', f], { windowsHide: true }).status !== 0)) {
        bad = now;
        return log('the new files have a mistake in them, staying on the old version');
      }
      log('files were updated, restarting');
      clearInterval(relisten);
      for (const s of open.values()) s.close();
      cloudServer?.close();
      setTimeout(() => {
        spawn(process.execPath, [fileURLToPath(import.meta.url)], { detached: true, stdio: 'ignore', windowsHide: true }).unref();
        process.exit(0);
      }, 300);
    }, (config.checkSeconds ?? 10) * 1000);
  }

  if (config.autoAway !== false) {
    const limit = (config.idleSeconds ?? 60) * 1000;
    watchIdle((ms) => handle.setIdle(ms >= limit), log);
  }
}
