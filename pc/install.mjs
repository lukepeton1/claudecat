// Adds the ClaudeCat hooks to Claude Code. Run with --remove to take them out again.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import http from 'node:http';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { configPath, listenAddresses } from './server.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const settingsPath = path.join(os.homedir(), '.claude', 'settings.json');
const settings = fs.existsSync(settingsPath) ? JSON.parse(fs.readFileSync(settingsPath, 'utf8')) : {};
if (fs.existsSync(settingsPath)) fs.copyFileSync(settingsPath, `${settingsPath}.claudecat-backup`);

const command = `node "${path.join(here, 'hook.mjs').replace(/\\/g, '/')}"`;
const events = { PreToolUse: ['AskUserQuestion', 3600], PermissionRequest: ['*', 3600], Elicitation: ['*', 3600], Stop: [undefined, 3600],
  PostToolUse: ['*', 10], PostToolUseFailure: ['*', 10], Notification: ['*', 10], UserPromptSubmit: [undefined, 10], SessionEnd: [undefined, 1] };
settings.hooks ??= {};
for (const [event, [matcher, timeout]] of Object.entries(events)) {
  const others = (settings.hooks[event] ?? []).filter((g) => !/claude-?cat[^"]*hook\.mjs/i.test(JSON.stringify(g.hooks ?? []).replace(/\\"/g, '')));
  if (!process.argv.includes('--remove')) {
    others.push({ ...(matcher ? { matcher } : {}), hooks: [{ type: 'command', command, timeout }] });
  }
  if (others.length) settings.hooks[event] = others; else delete settings.hooks[event];
}
fs.mkdirSync(path.dirname(settingsPath), { recursive: true });
fs.writeFileSync(settingsPath, JSON.stringify(settings, null, 2));

// Ask a running copy to stop, so the new files are the ones in use.
const stop = (c) => new Promise((resolve) => {
  const req = http.request({ host: '127.0.0.1', port: c.port, path: '/quit', method: 'POST', headers: { authorization: `Bearer ${c.token}` } },
    (res) => { res.resume(); resolve(res.statusCode === 200 ? 'stopped' : 'old'); });
  req.on('error', () => resolve('none'));
  req.end();
});
const existing = fs.existsSync(configPath()) ? JSON.parse(fs.readFileSync(configPath(), 'utf8')) : null;
const was = existing ? await stop(existing) : 'none';
if (process.argv.includes('--remove')) { console.log('ClaudeCat hooks removed.'); process.exit(0); }
if (was === 'old') {
  console.log('An older ClaudeCat server is still running. Close its window (or press Ctrl+C in it), then run this again.');
  process.exit(1);
}
const config = existing ?? { port: 8737, token: crypto.randomBytes(24).toString('base64url'), away: false, telegram: { token: '', chatId: '' } };
fs.writeFileSync(configPath(), JSON.stringify(config, null, 2), { mode: 0o600 });
if (!process.argv.includes('--no-start')) {
  await new Promise((r) => setTimeout(r, 700));
  spawn(process.execPath, [path.join(here, 'server.mjs')], { detached: true, stdio: 'ignore', windowsHide: true }).unref();
}
console.log('ClaudeCat is installed and running in the background. You can close this window.\n');
const tail = listenAddresses()[1];
console.log('In the iPhone app (already filled in if you set it up before):');
console.log(`  Address: ${tail ? `${tail}:${config.port}` : '(start Tailscale, then run this again)'}`);
console.log(`  Code:    ${existing ? 'unchanged, saved in ' + configPath() : config.token}`);
