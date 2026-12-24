# ClaudeCat

Answer Claude Code from your iPhone's Home Screen, with a pixel cat.

## Set up (Windows)
1. Install Node 22+, and Tailscale on both the PC and the iPhone (same account).
2. In `pc/`: `node install.mjs`. It adds the hooks and starts the server in the background. The server restarts itself when its files change (set `"autoUpdate": false` in `~/.claudecat.json` to stop that), and cloud chats fetch the newest `cloud/hook.mjs` from this repo about once an hour.
   If the server is ever not running, the next Claude Code event starts it.
3. Install `ClaudeCat.ipa` from the latest release with AltStore.
4. Open the app, tap the gear, enter the address and code. Add the widget.

Questions come to the phone when **Away** is on, or when the PC has had no keyboard or mouse input for 60 seconds.
Touching the PC hands them back, unless Away is on. In `%USERPROFILE%\.claudecat.json`: `"idleSeconds"` changes the
wait and `"autoAway": false` turns this off. `pc\claudecat.log` records where each question went and why
(never its contents, though it does include chat names).

## Cloud chats (optional)
Run `node install.mjs --cloud` in an administrator PowerShell and follow what it prints. It uses Tailscale Funnel to give
your PC a public address that only accepts questions from your cloud chats, protected by its own secret. That address cannot
list chats, read files or approve anything. The PC must be on.
Cloud chats reliably run only hooks committed to the repository, so also merge `cloud/repo-settings.json` into the project's
`.claude/settings.json`. It holds no secrets and does nothing where ClaudeCat is not set up. Turn it off with `node install.mjs --no-cloud`.

## Telegram alerts (optional)
Create a bot with @BotFather, send it a message, and put its token and your chat id under `telegram`
in `%USERPROFILE%\.claudecat.json`, then restart the server. Command text is sent through Telegram;
set `"includeDetails": false` to keep it off, which also removes the Allow buttons there.

## Auto-dismiss

A finished chat waits for your reply, then lets go by itself. Choose how long in the app under Settings, from 30 seconds to 1 hour (10 minutes unless you change it). Questions and approvals are not affected.

## Limits
- **Live updates** keeps the app awake in the background using location (never read, saved or sent), or by playing silence if you decline. Without it, or after swiping the app away, iOS decides when the widget refreshes.
- A question already on the PC's screen cannot be moved to the phone.
- Widgets cannot take typing; "Other" opens the app.
- With a free Apple ID the app must be re-signed every 7 days (AltStore does this on the same Wi-Fi).
- Uninstall the hooks with `node pc/install.mjs --remove`.
