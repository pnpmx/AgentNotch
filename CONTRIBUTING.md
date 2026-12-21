# Contributing

Requires macOS 26 or later and Swift 6.2 or later. The app currently builds for
Apple Silicon. The Swift package has no third-party package dependencies.

```sh
swift build -c release -Xswiftc -warnings-as-errors
swift run -c release AgentNotch --self-test
swift run -c release AgentNotch --regression-test
python3 scripts/check-strings.py
zsh -n scripts/*.sh
```

The four original self-tests cover parsing and date formatting. The portable
regression runner covers 24 baseline scenarios plus request transport, hook
configuration, question replies, layout, synthesized audio, completion deduplication,
workspace protocol, persistence, agent states, shared files, connections and
streamed subprocess checks. It works with Command Line
Tools alone. With full Xcode selected, `swift test` wraps the same suite in XCTest.
For UI, keyboard or speech changes, include a
reproduction and test the affected behavior in an installed GUI build. Use
synthetic text in an isolated editor; never test pasting into a live terminal
command or a real message composer.

`AgentNotch --render-interface-previews /tmp/agentnotch-previews` renders synthetic
previews of the notch, the chat window and Settings without connecting agents or
hooks, and checks the chat's Return key with real key events. Add
`-uiLanguage es` to see another language. Look at them when changing the
interface; German and Spanish run longest.

Set `AGENTNOTCH_SUPPORT_DIR` to a temporary folder to keep a test away from your
own sessions and chats. New text goes through `tr("…")` with an entry for every
language in `L10n.swift`, one line per string.

`AgentNotch --workspace-smoke-test` is an explicit live integration check. It
uses the installed agents and their configured accounts in a fresh temporary
project, asks for a token without tools, then restarts and resumes each chat to
verify context. It consumes a small amount of agent usage. It never approves
tools. This command is separate from offline regression tests.

Read [AUDIT.md](AUDIT.md) for open defects and required regression checks.
Keep runtime data, app bundles, screenshots of private applications and signing
credentials out of patches. Use synthetic fixtures. Contributions are under
the project's MIT license; include attribution and compatible license notices
when adding third-party code or assets.
