# Security and privacy

AgentNotch is an experimental macOS application. See [AUDIT.md](AUDIT.md) before
enabling global keyboard capture or dictation. A successful build or parser test
does not establish that microphone capture, permissions or pasting work safely.

## Data flow

- Speech recognition uses Apple's on-device SpeechAnalyzer. Language assets may
  need a network download. AgentNotch has no hosted speech API or analytics.
- Accessibility is used to intercept Space and synthesize keyboard events. The
  tap receives global key events, although the application filters its behavior
  by frontmost application. Do not log raw keystrokes or transcript contents.
- Dictation temporarily writes to the system clipboard and sends Command-V.
  It verifies the original process, targets that PID, preserves clipboard
  representations and restores them only if no intervening copy occurred. It
  cannot guarantee the target application accepts the synthetic paste request.
- Codex usage starts a locally installed `codex app-server`, which uses the CLI's
  existing account session and may contact its service. This is not offline usage.
- Claude usage reads a local status-line snapshot and optionally Claude Desktop's
  usage history. Connecting the bridge modifies `~/.claude/settings.json`, with
  a backup; an unrelated status-line command is preserved.
- Usage snapshots, and for each session the last prompt, the last reply and a
  short description of the current step, are stored under
  `~/Library/Application Support/AgentNotch`, readable only by their owner. File
  contents are never kept. Sessions expire after 12 hours. None of this, nor
  account settings, screenshots or signing material, may be committed.
- Opening a Codex session when several run in the same folder reads the text of
  those terminal tabs, to find the one showing the session's last reply. It
  happens only on that click, only in tabs that run Codex, and nothing is kept.
- Links in a reply open only if they are `http` or `https`.
- Terminal-hook approval/question inputs are held in memory, not written to session history.
  An owner-only Unix socket in a private directory accepts only same-user peers.
  Payloads, connections and wait times are bounded. The hook connection owns a
  unique request ID; replies never target a project name or a shared agent slot.
  App shutdown, expiration or unavailable transport returns control to the agent.
  Allow applies once and never changes persisted permission rules.
- Request setup preserves unrelated handlers and saves private backups. Codex
  requires its own review/trust step; AgentNotch does not bypass that review.
- Agents started by the chat window carry an environment variable that keeps
  AgentNotch's terminal hooks silent, so a request is only shown in its chat.
- Workspace conversations run installed agents through pipes with structured JSON.
  User messages are never interpolated into a shell command. Stop targets only
  the process owned by that conversation. Terminal imports fork session history.
  Codex starts with workspace-write sandboxing, network access off and untrusted
  command approvals; Claude uses its default permission mode. Existing explicit
  agent rules still apply. Unsupported requests fail without granting access.
- Workspace messages, tool activity and drafts are stored in `workspace.json`
  under the application support directory, with owner-only file permissions.
  The agents also retain their own histories. This file is not encrypted by the
  application. Pending approval IDs are never persisted or replayed on launch.
- Chats without a project use distinct owner-only folders under `Chats` in the
  application support directory. These folders are created on first send. A
  started conversation keeps its working directory; selecting a project then
  starts a separate chat. Deleting such a chat moves its folder to the Trash;
  a project folder is never touched.
- Sound cues are synthesized for playback and
  do not request microphone access. Synthetic preview rendering never starts
  account providers, reads session history or installs hooks.
- Personal builds are ad-hoc signed, not Developer ID signed or notarized.
- Optional `--diagnostics` writes sanitized GUI-process state to the local
  support directory. It excludes transcripts, clipboard data and account details.
  The menu can copy the same diagnostic state on demand.

## Reporting

Use [GitHub private vulnerability reporting](https://github.com/pnpmx/AgentNotch/security/advisories/new)
for security defects. Do not put credentials, transcripts, clipboard contents or
personal screenshots in public issues. If private reporting is temporarily
unavailable, open an issue asking for a private contact without including
exploit details or sensitive data. There is no guaranteed response-time SLA.

Security fixes target the latest source on `main`; historical personal builds
are not maintained separately.

## Release checks

Review the complete staged diff and tracked files, scan for secrets, build from
a clean checkout, and test the actual installed GUI process. Do not publish
local app bundles, account caches, usage snapshots or diagnostic captures.
