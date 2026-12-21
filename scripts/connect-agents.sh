#!/bin/zsh
# Connects Claude Code and Codex to the installed app, as the Connect buttons
# in Settings do. Existing settings are backed up and kept.
set -euo pipefail

for app in "$HOME/Applications/AgentNotch.app" "/Applications/AgentNotch.app"; do
  if [[ -x "$app/Contents/MacOS/AgentNotch" ]]; then
    exec "$app/Contents/MacOS/AgentNotch" --connect-agents
  fi
done
echo "Install AgentNotch first, for example with scripts/install-local.sh" >&2
exit 1
