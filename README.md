# AgentNotch

[![CI](https://github.com/pnpmx/AgentNotch/actions/workflows/ci.yml/badge.svg)](https://github.com/pnpmx/AgentNotch/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Your Claude Code and Codex agents, in the Mac's notch. See what they are doing,
approve what they ask, keep an eye on your limits, and dictate by holding Space.

![The notch showing one agent at work, one that needs you, and one that has finished](docs/notch.png)

[Website](https://agentnotch.vercel.app) ·
[Download](https://github.com/pnpmx/AgentNotch/releases/latest/download/AgentNotch-mac.dmg) ·
[Windows and Linux](https://github.com/pnpmx/AgentNotch-Windows)

## What it does

| | |
| --- | --- |
| **Agents** | Every session at once: working, finished, asking something or waiting for you. Open its terminal tab or desktop chat with a click. |
| **Requests** | Read the exact command or change, then allow it once or deny it. Answer questions without leaving what you are doing. |
| **Limits** | How much of each Codex and Claude window is used, when it resets, and when it will run out at the current pace. |
| **Voice** | Hold Space in a terminal or code editor and speak. The text is typed for you. Everything happens on your Mac. |
| **Chats** | Talk to Claude or Codex in a window of their own, with or without a project, or pick up a terminal session there. |
| **Your week** | Tasks, lines, cost and hours in an image you can share. |

<p>
  <img src="docs/request.png" width="49%" alt="A request to run a command, with buttons to deny it or allow it once">
  <img src="docs/limits.png" width="49%" alt="Limits for Codex and Claude, with the time each one resets">
</p>

![A chat with Claude](docs/chats.png)

## Install

You need an Apple Silicon Mac with macOS 26 or later, and Claude Code or Codex
installed and signed in.

1. Download [`AgentNotch-mac.dmg`](https://github.com/pnpmx/AgentNotch/releases/latest/download/AgentNotch-mac.dmg)
   and drag AgentNotch to Applications.
2. Open it. The app is not notarized yet, so macOS asks once: go to
   **System Settings → Privacy & Security** and press **Open Anyway**.
3. Click the notch and press **Connect**. In your next Codex session, type
   `/hooks` and trust AgentNotch.

Sessions that were already open appear once you start them again.

### Build it yourself

This also avoids the macOS warning. It needs Swift 6.2 (Xcode or its Command
Line Tools).

```sh
git clone https://github.com/pnpmx/AgentNotch.git
cd AgentNotch
scripts/install-local.sh
```

## How it works

**Connecting** adds AgentNotch to the agents' own settings: hooks and a status
line in `~/.claude/settings.json`, and a notify program and an approval hook in
`~/.codex`. A backup is kept, your other hooks stay, and an existing status line
or notify program is never replaced.

**Requests** wait up to two minutes in the notch, then return to the agent's own
prompt. If AgentNotch is closed, the agent simply asks as usual. "Allow once"
never changes a permission rule. A request too long to show in full can be
denied or answered in the terminal, but not approved from the notch.

**Opening a session** selects its exact tab in Terminal and iTerm2, and its chat
in the Claude desktop app. Other terminals come to the front.

**Codex** reports when a turn ends and when it needs approval, not each step in
between, so its sessions don't show live activity.

**Dictation** works in Terminal, iTerm2, Ghostty, Warp, WezTerm, kitty,
Alacritty, VS Code, Cursor, Windsurf, Zed, and the Codex and Claude apps. Space
behaves normally everywhere else, and when tapped.

## Privacy

There is no account, no analytics and no server. Your voice is transcribed by
macOS on your Mac. Prompts, replies and statistics stay in
`~/Library/Application Support/AgentNotch`, readable only by you. The agents
themselves talk to their own services with your account, as they always do.
More in [SECURITY.md](SECURITY.md).

## Uninstall

Turn off **Open at login** in Settings, quit AgentNotch and move it to the
Trash. Then remove the entries that mention `AgentNotch` from
`~/.claude/settings.json`, `~/.codex/hooks.json` and `~/.codex/config.toml`, or
restore the backups beside them. The app's data is in
`~/Library/Application Support/AgentNotch`.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md) and
[THIRD_PARTY.md](THIRD_PARTY.md). The product film in [demo/](demo/README.md) is
a separate project with its own dependencies.

[MIT](LICENSE). Independent project, not affiliated with Apple, OpenAI or
Anthropic. macOS frameworks and speech models, Claude and Codex have their own
terms.
