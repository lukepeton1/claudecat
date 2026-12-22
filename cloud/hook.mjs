// Runs inside a cloud chat. Tells ClaudeCat on your PC what Claude is doing or asking, and brings back your answer.
// If anything goes wrong it stays silent, and the chat behaves as if ClaudeCat were not there.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawn, execFile } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const self = fileURLToPath(import.meta.url);
const base = () => (process.env.CLAUDECAT_URL ?? fs.readFileSync(path.join(path.dirname(self), 'url'), 'utf8')).trim().replace(/\/$/, '');
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// curl, because it follows the cloud machine's proxy. The proxy adds the secret code, so it is never stored here.
const call = (route, body) => new Promise((resolve, reject) => {
  const args = ['-sS', '--fail', '--connect-timeout', '6', '--max-time', '35', '-H', 'content-type: application/json'];
  if (process.env.CLAUDECAT_KEY) args.push('-H', `authorization: Bearer ${process.env.CLAUDECAT_KEY}`);
  if (body) args.push('--data-binary', '@-');
  const child = execFile('curl', [...args, base() + route], { maxBuffer: 5e6 }, (e, out) => {
    if (e) return reject(e);
    try { resolve(JSON.parse(out || '{}')); } catch (x) { reject(x); }
  });
  child.stdin.on('error', () => {});
  child.stdin.end(body ?? '');
});

function title(ev) {
  let custom, ai, first;
  try {
    if (fs.statSync(ev.transcript_path).size < 3e7) {
      for (const line of fs.readFileSync(ev.transcript_path, 'utf8').split('\n')) {
        if (!/"(custom-title|ai-title)"/.test(line) && (first || !line.includes('"user"'))) continue;
        let o;
        try { o = JSON.parse(line); } catch { continue; }
        if (o.type === 'custom-title') custom = o.customTitle;
        else if (o.type === 'ai-title') ai = o.aiTitle;
        else if (o.type === 'user' && !o.isMeta) {
          const c = o.message?.content;
          const t = typeof c === 'string' ? c : c?.find?.((x) => x.type === 'text')?.text;
          if (t && !t.trimStart().startsWith('<')) first = t.trim().split('\n')[0];
        }
      }
    }
  } catch {}
  return custom || ai || first || path.basename(ev.cwd ?? '') || 'Cloud chat';
}

async function main() {
  if (process.argv[2] === '--send') {
    const file = process.argv[3];
    const body = fs.readFileSync(file, 'utf8');
    fs.unlinkSync(file);
    await call('/event', body);
    return;
  }
  try { fs.writeFileSync('/tmp/claudecat-ran', ''); } catch {} // read by check.sh
  const chunks = [];
  for await (const c of process.stdin) chunks.push(c);
  const ev = JSON.parse(Buffer.concat(chunks).toString('utf8'));
  const keep = ['session_id', 'hook_event_name', 'tool_name', 'tool_input', 'permission_suggestions', 'permission_mode',
    'last_assistant_message', 'message', 'notification_type', 'mode', 'requested_schema'];
  const body = JSON.stringify({ ...Object.fromEntries(keep.filter((k) => k in ev).map((k) => [k, ev[k]])), title: title(ev), chat: process.env.CLAUDE_CODE_REMOTE_SESSION_ID });

  if (!['PreToolUse', 'PermissionRequest', 'Elicitation', 'Stop'].includes(ev.hook_event_name)) {
    // Only news. Send it from a separate process, so Claude never waits for the network.
    const file = path.join(os.tmpdir(), `claudecat-${crypto.randomUUID()}.json`);
    fs.writeFileSync(file, body, { mode: 0o600 });
    spawn(process.execPath, [self, '--send', file], { detached: true, stdio: 'ignore' }).unref();
    return;
  }
  const { wait } = await call('/event', body);
  let failures = 0;
  while (wait && failures < 12) {
    try {
      const r = await call(`/event/wait?id=${encodeURIComponent(wait)}`);
      failures = 0;
      if (r.done) { if (r.output) process.stdout.write(r.output); return; }
    } catch { failures += 1; await sleep(4000); }
  }
}
main().catch(() => {}).finally(() => { process.exitCode = 0; });
