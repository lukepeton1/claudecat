#!/bin/bash
# Run inside a cloud chat to see which part of the ClaudeCat link works. Prints no secrets.
[ -f /opt/claudecat/hook.mjs ] && echo "1. Setup script: ran" || echo "1. Setup script: has NOT run here. Start a new chat after saving the environment."
url=$(cat /opt/claudecat/url 2>/dev/null)
code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "${url:-https://missing.invalid}/check")
case "$code" in
  200) echo "2. Reaching your PC: works";;
  401) echo "2. Reaching your PC: reached, but the network secret is missing or wrong";;
  *) echo "2. Reaching your PC: FAILED (code $code, address ${url:-none})";;
esac
found=no
for f in "$PWD/.claude/settings.json" /home/user/*/.claude/settings.json; do grep -qs claudecat "$f" && found="$f"; done
echo "3. Hooks saved in the repo: $found"
ls /tmp/claudecat-ran >/dev/null 2>&1 && echo "4. Hooks in this chat: running" || echo "4. Hooks in this chat: have not run"
