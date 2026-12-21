# Contributing

Requires macOS 26 or later and Swift 6.2 or later. The app currently builds for
Apple Silicon. The Swift package has no third-party package dependencies.

```sh
swift build -c release -Xswiftc -warnings-as-errors
swift run -c release AgentNotch --self-test
swift run -c release AgentNotch --regression-test
zsh -n scripts/build-app.sh scripts/install-local.sh scripts/configure-claude.sh
```

The four original self-tests cover parsing and date formatting. The portable
regression runner covers 24 baseline scenarios plus request transport, hook
configuration, question replies, layout, synthesized audio, completion deduplication,
workspace protocol, persistence and streamed subprocess checks. It works with Command Line
Tools alone. With full Xcode selected, `swift test` wraps the same suite in XCTest.
For UI, keyboard or speech changes, include a
reproduction and test the affected behavior in an installed GUI build. Use
synthetic text in an isolated editor; never test pasting into a live terminal
command or a real message composer.

`AgentNotch --render-interface-previews /tmp/agentnotch-previews` renders synthetic
dashboard, approval and question fixtures without connecting providers or hooks.
Inspect these at the normal and minimum window sizes when changing request UI.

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
