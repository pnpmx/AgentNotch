# Changelog

## 1.0.0

A new interface, and an audit of the whole app. The findings are in
[AUDIT.md](AUDIT.md).

**The notch says one thing at a time**

- Left of the camera: what your agents need. It names the project, and says
  whether it is working, finished, asking something or waiting for you.
- Right of the camera: how much of your Codex and Claude limits you have used,
  with names and bars instead of rings.
- The walking robots and the companion are gone.
- Colours mean one thing each: amber needs you, green finished, red failed.
  Text is larger throughout.

**It tells the truth about your agents**

- A turn that ends while background agents are still working is no longer
  announced as finished.
- A reply that ends with a question shows as a question.
- Pressing Esc, an API error or a closed terminal no longer leave an agent
  "working". Claude Code 2.1.335 or later; press **Update** once.
- A finished task isn't announced a second time a minute later.
- Codex sessions open their own terminal tab, even when several run in the same
  folder. Claude desktop chats open in the desktop app.

**Requests you can read**

- Commands and file changes come first, in plain view, with every other
  argument listed below. The untouched request is one click away.
- The chat window shows formatted replies, code you can copy, tables, and tool
  calls folded into steps. Return sends. Chats can be renamed and deleted.
- One Settings window replaces the notch gear and the chat window's menu, with one
  Connect button for each agent.
- The whole app is translated, including the chat window and macOS permission
  prompts: English, Spanish, Italian, French, German and Portuguese.

**Fixes**

- Used about 17% of a processor core all day to animate. It now does nothing
  when nothing happens.
- Could quit without warning when an agent closed while it was being written to.
- Dictation removed real words as if they were hesitations: "este" in Spanish,
  "um" and "em" in Portuguese, "um" in German.
- Opening a session's tab failed when Terminal's settings window was open.
- Hooks running at the same time could lose alerts, and a file read at the
  wrong moment could look empty.
- Claude Code's default effort was saved where current models ignore it.
- An unreadable settings or chat file could be replaced with an empty one, and
  a settings file linked from a dotfiles folder lost its link.
- Editing `settings.json` no longer rewrites every `/` as `\/`.
- Agents run by the chat window no longer ask for approval twice.
- Opening at login is off until you choose it. Existing choices are kept.

## 0.9.3

- Restore the original compact notch height. Fit smaller robots into the existing
  Codex and Claude wings, with usage on one line above them; remove the added row
  below the camera. Agent count and alerts never increase the compact footprint.
- Keep individual colors, walking, completion signs and direct request/chat actions.
  Place requests first when a crowded wing needs horizontal scrolling.
- Verify unchanged compact geometry with zero, six and thirteen agents and a
  pending question, alongside the existing request and navigation checks.

## 0.9.2

- Replace the orange/mint light trails with walking robots: blue Codex and orange
  Claude, one per terminal agent or active workspace chat, with no four-agent cap.
- Match terminal processes to sessions by tab and deduplicate workspace hook records.
  Park robots with attention or completion signs; clicking opens the matching
  request, result or workspace chat. Reading one alert preserves unrelated alerts.
- Freeze motion without hiding state when effects are disabled or Reduce Motion
  is on. Keep the dashboard companion; remove the extra generic notch mascot.
- Cache the vector poses and animate their positions instead of repainting the
  detailed artwork on every frame.
- Add per-agent identity, stale-event, completion, navigation and motion checks,
  plus synthetic compact-notch previews with walking and stopped robots.

## 0.9.1

- New conversation opens a chat immediately. Projects are optional; general chats
  use a private working folder. Attach or change a project before the first message,
  or start a separate project chat afterward without changing an existing session.
- Bring back a quiet yellow rover companion in the dashboard and notch. It responds
  to hover, a greeting click and agent state; it has no sound or recurring idle animation.
  Companion visibility and motion can be switched off independently.
- Check general-chat creation, folder permissions, project attachment and persistence.

## 0.9.0

- Replace the read-only dashboard with an agent workspace: project selection,
  Claude and Codex chat, streaming replies, tool activity, approvals, questions
  and Stop. Save conversations and drafts locally; resume their agent history.
- Branch terminal conversations into a separate workspace chat with their context.
- Remove the mascot and its greeting sound. Sounds now default to off.
- Fix recurring completion sounds and finish effects caused by status-line
  refreshes changing the last-activity timestamp. Track actual completion time.
- Add protocol, persistence, streaming, cancellation and quiet-completion tests,
  plus an explicit live connection/resume check and synthetic workspace previews.

## 0.8.0

- Native dashboard for sessions, latest responses, usage and pending requests.
- Approve once or deny Claude Code and Codex permission requests from the notch
  or dashboard. Show full tool arguments and bounded, labeled change previews.
- Answer Claude Code questions with single/multiple choices or custom text.
- Per-invocation request queue with expiration, disconnect cleanup, private local
  transport and terminal fallback. Hook setup backs up settings and preserves
  unrelated commands, including commands sharing the same hook group.
- Orbit, a native animated companion with reactive expressions, orbital particles
  and original synthesized cues. Independent sound/motion controls and support
  for Reduce Motion; ordinary answer typing bypasses Space-to-Speak.
- Regression checks for concurrent requests, stale clicks, timeouts, shutdown,
  protocol output, safe configuration updates, question drafts and sound decoding.

## 0.7.0

- Orbiting lights: one comet circles the notch for each live agent type,
  orange for Claude Code and mint for Codex, detected from running terminal
  sessions. It speeds up while its agent works and pulses while one waits.
- Jump to a session's terminal: double-click it (or use its jump button) to
  select that exact tab in Terminal or iTerm2, or bring other terminals
  forward. The first use asks for permission to control the terminal.
- Clicking outside the expanded notch closes it. Fixed clicks being swallowed
  in the Sessions tab.

## 0.6.0

- Compact panel: one tab at a time (**Sessions · Limits · Voice**), opening on
  Sessions when there is activity. Agent alerts merge into their session row as
  an unread mark with a badge on the tab; rows are one line with details on
  demand; at most four sessions show, and ones finished over an hour ago hide.
- Replies are shown as plain text (Markdown tables and emphasis, and Codex JSON
  replies, are cleaned). No "+0/−0" for tasks that changed no lines.
- Setup buttons only appear when something still needs connecting.
- Live dictation text only appears while dictating; past dictations and the
  language menus live in the Voice tab.

## 0.5.0

- Sessions panel: every Claude Code and Codex session at once, with project,
  model, state and live activity ("editing auth.ts", "running npm test").
  Adds `UserPromptSubmit` and `PreToolUse` hooks (press **Enable agent
  alerts** again to add them); only a short description of each action is
  kept, never file contents. Parallel hooks write under a file lock.
- The notch shows the overall state: a moving glow while working, a breathing
  outline while an agent waits, a flash and a trackpad tap when one finishes.
- Drop files on the notch to paste their paths where you are typing.
- Last response of each session with copy, and "Continue in Codex/Claude",
  which copies a handoff prompt with the project, the request and the progress.
- Cost per task ($, time, lines added/removed) on finished alerts.
- Countdown when a limit is nearly used up, and a notice when it is available.
- One reminder when a session has been waiting for you for three minutes.
- "Your week": a shareable weekly summary image saved to the Desktop.

## 0.4.1

- Downloadable disk image: each release now includes `AgentNotch-mac.dmg`,
  built by GitHub Actions. Drag AgentNotch to Applications; no Xcode needed.
- App icon.
- Release workflow signs with Developer ID and notarizes automatically when
  signing secrets are configured; until then builds are ad-hoc signed and
  macOS asks once to confirm under Privacy & Security.

## 0.4.0

- Agent alerts: Claude Code hooks and Codex's notify program report when an
  agent finishes, needs approval or is waiting; a dot pulses in the notch and
  the panel lists what happened per project. **Enable agent alerts** installs
  both, preserving existing hooks and never replacing another notify program.
- Default model and effort for new Claude Code and Codex sessions from the
  settings (gear). Codex options come from the models Codex itself lists.
- Live Claude Code session line: model, effort, cost and context used.
- Limit alerts at 80% and 95%, a notice when a limit resets, and a pace
  projection ("at this pace: 100% at 16:40").
- Dictation: custom vocabulary passed to SpeechAnalyzer as contextual
  strings, optional Enter after pasting, filler-word removal, and a history
  of recent dictations.
- The panel accepts keyboard input only while settings are open.

## 0.3.0

- Localize the interface in English, Spanish, Italian, French, German and
  Portuguese. It follows the macOS language by default; an **Interface
  language** menu (panel and menu bar) overrides it and applies immediately.
  Dictation language remains a separate setting.
- Usage-window labels are derived from stable ids, so snapshots cached in an
  earlier language render in the current one.
- Regression suite checks every string has all translations with matching
  format specifiers.

## 0.2.1

- Show a small blinking red microphone in the compact panel's Codex wing while
  listening, safely outside the camera cutout. Preparation and transcription use
  orange indicators; idle restores the usage ring without resizing the panel.
- Respect Reduce Motion with a steady recording indicator.

## 0.2.0

- Fix stale `@Published` reads causing clipped expansion, delayed resizing and
  black space after collapse. Measure SwiftUI content and reserve the actual
  camera exclusion area.
- Respect modified Space shortcuts; preserve typing order and cancel a held
  press when focus/session changes. Retry permission checks in the GUI process.
- Add explicit voice-permission setup and sanitized GUI diagnostics.
- Allow retry after voice errors, cancel preparation on release and avoid
  automatic panel expansion during voice startup.
- Convert native microphone audio to the analyzer format, clean up partial
  startup/finalization and propagate analysis failures.
- Validate the original paste destination, preserve clipboard representations
  and keep a Copy fallback. Label synthetic insertion as an attempted paste.
- Show usage source, age, stale state and refresh errors. Harden numeric parsing
  and empty Codex bucket fallback; bound/drain/cancel usage subprocesses.
- Preserve login preference and manage fallback registration. Stop the installed
  process before replacing it and launch one updated copy.
- Add twelve portable behavioral regressions plus an XCTest wrapper. The four
  original parser/format tests remain.

Validation: release build with warnings as errors, portable regressions, parser
tests and installed-GUI layout checks. Real microphone dictation, physical
shortcut behavior and next-login launch still need user/device validation.
The final installed GUI confirmed Accessibility, microphone and speech permission
plus an active event tap. OS approval cannot be supplied by the application or
inferred from a separate terminal process.
