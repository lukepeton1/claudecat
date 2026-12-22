// Claude Code runs this for each event. If anything goes wrong it stays silent,
// so Claude Code behaves exactly as if ClaudeCat were not installed.
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const post = (config, input) => new Promise((resolve, reject) => {
  const req = http.request({
    host: '127.0.0.1', port: config.port, path: '/hook', method: 'POST',
    headers: { authorization: `Bearer ${config.token}`, 'content-type': 'application/json',
      // Set by Claude Code while the chat can also be opened on a phone (Remote Control).
      ...(process.env.CLAUDE_CODE_BRIDGE_SESSION_ID ? { 'x-chat': process.env.CLAUDE_CODE_BRIDGE_SESSION_ID } : {}) },
  }, (res) => {
    let out = '';
    res.setEncoding('utf8');
    res.on('data', (c) => { out += c; });
    res.on('end', () => resolve(res.statusCode === 200 ? out : ''));
    res.on('error', () => resolve(''));
  });
  req.on('error', reject);
  req.end(input);
});

try {
  const config = JSON.parse(fs.readFileSync(process.env.CLAUDECAT_CONFIG ?? path.join(os.homedir(), '.claudecat.json'), 'utf8'));
  const chunks = [];
  for await (const chunk of process.stdin) chunks.push(chunk);
  const input = Buffer.concat(chunks);
  let started = false;
  for (let tries = 0; tries < 20; tries++) {
    try {
      const out = await post(config, input);
      if (out) process.stdout.write(out);
      break;
    } catch (e) {
      if (e.code !== 'ECONNREFUSED' || config.autoStart === false || JSON.parse(input).hook_event_name === 'SessionEnd') break;
      if (!started) {
        // The server is not running: start it in the background, then try again.
        started = true;
        spawn(process.execPath, [path.join(path.dirname(fileURLToPath(import.meta.url)), 'server.mjs')],
          { detached: true, stdio: 'ignore', windowsHide: true }).unref();
      }
      await new Promise((r) => setTimeout(r, 250));
    }
  }
} catch {}
