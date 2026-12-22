// Adds the ClaudeCat hooks to Claude Code. Run with --remove to take them out again.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import http from 'node:http';
import { spawn, spawnSync } from 'node:child_process';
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
// The secret stays the same between runs, so every environment keeps working. --new-secret replaces it.
if (process.argv.includes('--cloud') && (config.cloud?.made !== 2 || process.argv.includes('--new-secret'))) {
  config.cloud = { port: 8738, key: crypto.randomBytes(32).toString('base64url'), made: 2 };
}
if (process.argv.includes('--no-cloud')) {
  delete config.cloud;
  spawnSync('tailscale', ['funnel', '--https=443', 'off'], { stdio: 'inherit' });
}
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

if (process.argv.includes('--cloud')) {
  console.log('\nConnecting cloud chats. If Tailscale shows a link, open it and allow Funnel.\n');
  // Cloud chats can only reach the normal web port. An earlier version used 8443.
  spawnSync('tailscale', ['funnel', '--https=8443', 'off'], { stdio: 'ignore' });
  const run = spawnSync('tailscale', ['funnel', '--bg', '--https=443', String(config.cloud.port)], { stdio: 'inherit' });
  const status = spawnSync('tailscale', ['status', '--json'], { encoding: 'utf8' });
  let host = '';
  try { host = JSON.parse(status.stdout).Self.DNSName.replace(/\.$/, ''); } catch {}
  if (run.error || run.status !== 0 || !host) {
    console.log('\nThat did not work. Open PowerShell with "Run as administrator" and run this again.');
    process.exit(1);
  }
  const copied = spawnSync('clip', { input: config.cloud.key }).status === 0;
  console.log(`
Now edit your cloud environment at claude.ai/code:

1. Network secrets: delete any old ClaudeCat one, then Add secret (type Bearer)
     Allowed websites:  ${host}
     Value:             ${config.cloud.key}${copied ? '\n     (also copied, ready to paste)' : ''}

2. Setup script: this line, replacing any old ClaudeCat one
     curl -fsSL https://raw.githubusercontent.com/lukepeton1/claudecat/main/cloud/setup.sh | bash -s -- https://${host}

3. Save, then start a NEW chat in that environment.

Keep the value private: anyone who has it can send questions to your phone.
To replace it: node install.mjs --cloud --new-secret
To undo all this: node install.mjs --no-cloud`);
}
