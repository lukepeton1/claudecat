#!/bin/bash
# Setup script for a Claude cloud environment. Usage: setup.sh https://your-pc.your-tailnet.ts.net
# Always succeeds, so a problem here never stops a chat from starting.
(
  set -e
  dir=/opt/claudecat
  mkdir -p "$dir" "$HOME/.claude"
  curl -fsSL "${CLAUDECAT_SOURCE:-https://raw.githubusercontent.com/lukepeton1/claudecat/main/cloud/hook.mjs}" -o "$dir/hook.mjs"
  printf '%s' "$1" > "$dir/url"
  node - "$HOME/.claude/settings.json" <<'JS'
const fs = require('fs');
const file = process.argv[2];
const s = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : {};
// Word for word the same command as in repo-settings.json, so Claude Code runs it once if both are present.
const events = { PreToolUse: ['AskUserQuestion', 3600], PermissionRequest: ['*', 3600], Elicitation: ['*', 3600], Stop: [null, 3600],
  PostToolUse: ['*', 10], PostToolUseFailure: ['*', 10], Notification: ['*', 10], UserPromptSubmit: [null, 10], SessionEnd: [null, 5] };
s.hooks ??= {};
for (const [event, [matcher, timeout]] of Object.entries(events)) {
  const others = (s.hooks[event] ?? []).filter((g) => !JSON.stringify(g).includes('/opt/claudecat/'));
  s.hooks[event] = [...others, { ...(matcher ? { matcher } : {}), hooks: [{ type: 'command', command: '[ -f /opt/claudecat/hook.mjs ] && node /opt/claudecat/hook.mjs || true', timeout }] }];
}
fs.writeFileSync(file, JSON.stringify(s, null, 2));
JS
  echo "ClaudeCat is ready in this environment."
) || echo "ClaudeCat could not be set up; carrying on without it."
exit 0
