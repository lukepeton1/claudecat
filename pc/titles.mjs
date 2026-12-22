// Finds the name of a chat, as shown in the Claude desktop app's sidebar.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const cache = new Map(); // session -> { title, at }
const files = new Map(); // session -> its entry in the desktop app's list
let scanned = 0;

function roots() {
  const out = [];
  if (process.env.CLAUDECAT_SESSIONS) out.push(process.env.CLAUDECAT_SESSIONS);
  if (process.env.APPDATA) out.push(path.join(process.env.APPDATA, 'Claude', 'claude-code-sessions'));
  if (process.env.LOCALAPPDATA) {
    // The Microsoft Store style install keeps its own copy of AppData.
    const packages = path.join(process.env.LOCALAPPDATA, 'Packages');
    try {
      for (const d of fs.readdirSync(packages)) {
        if (d.startsWith('Claude_')) out.push(path.join(packages, d, 'LocalCache', 'Roaming', 'Claude', 'claude-code-sessions'));
      }
    } catch {}
  }
  out.push(path.join(os.homedir(), 'Library', 'Application Support', 'Claude', 'claude-code-sessions'));
  return out;
}

const readJSON = (f) => { try { return JSON.parse(fs.readFileSync(f, 'utf8')); } catch { return null; } };

function fromDesktop(session) {
  if (!files.has(session) && Date.now() - scanned > 5000) {
    scanned = Date.now();
    for (const root of roots()) {
      let names = [];
      try { names = fs.readdirSync(root, { recursive: true }); } catch { continue; }
      for (const n of names) {
        if (!/(^|[\\/])local_[^\\/]*\.json$/.test(n)) continue;
        const file = path.join(root, n);
        const id = readJSON(file)?.cliSessionId;
        if (id) files.set(id, file);
      }
    }
  }
  return files.has(session) ? readJSON(files.get(session))?.title : null;
}

function fromTranscript(file) {
  let text;
  try {
    if (fs.statSync(file).size > 3e7) return null;
    text = fs.readFileSync(file, 'utf8');
  } catch { return null; }
  let custom, ai, first;
  for (const line of text.split('\n')) {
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
  return custom || ai || first;
}

export function chatName(ev) {
  const hit = cache.get(ev.session_id);
  if (hit && Date.now() - hit.at < 15000) return hit.title;
  const folder = path.basename(String(ev.cwd ?? '').replace(/\\/g, '/'));
  let title = fromDesktop(ev.session_id) || (ev.transcript_path && fromTranscript(ev.transcript_path));
  title = String(title || (/^scratch-/.test(folder) ? '' : folder) || 'Claude').slice(0, 80);
  cache.set(ev.session_id, { title, at: Date.now() });
  return title;
}
