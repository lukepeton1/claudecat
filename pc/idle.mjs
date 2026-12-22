// Reports how long the Windows PC has gone without keyboard or mouse input.
import { spawn } from 'node:child_process';

const script = (pid) => `
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class CatIdle {
  [StructLayout(LayoutKind.Sequential)] struct LII { public uint cbSize; public uint dwTime; }
  [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LII i);
  public static long Ms() {
    LII i = new LII(); i.cbSize = 8;
    if (!GetLastInputInfo(ref i)) return 0;
    return (long)unchecked((uint)Environment.TickCount - i.dwTime);
  }
}
'@
while (Get-Process -Id ${pid} -ErrorAction SilentlyContinue) {
  [Console]::Out.WriteLine([CatIdle]::Ms()); Start-Sleep -Seconds 1
}`;

/** Calls onIdle(ms) about once a second. Does nothing on other systems. */
export function watchIdle(onIdle, log = console.log) {
  if (process.platform !== 'win32') return () => {};
  const encoded = Buffer.from(script(process.pid), 'utf16le').toString('base64');
  const child = spawn('powershell.exe', ['-NoProfile', '-NonInteractive', '-EncodedCommand', encoded],
    { windowsHide: true, stdio: ['ignore', 'pipe', 'ignore'] });
  let buffer = '';
  child.stdout.on('data', (d) => {
    const lines = (buffer + d).split(/\r?\n/);
    buffer = lines.pop();
    const last = lines.filter((l) => /^\d+$/.test(l)).pop();
    if (last) onIdle(Number(last));
  });
  child.on('error', (e) => log(`idle watch: ${e.message}`));
  child.on('exit', () => log('idle watch stopped; use Away on the phone instead'));
  return () => child.kill();
}
