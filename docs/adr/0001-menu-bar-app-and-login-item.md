# ADR 0001 — Menu-bar app, login item and in-app daily scheduler

**Status:** accepted (2026-12-15)

## Context

TAER is a small background utility: it must start without the user remembering it, run once a
day, catch up after sleep, and be understandable and stoppable. The earlier prototype used a
user LaunchAgent. A real app needs a supported launch path that survives macOS updates and
can be developed, signed and distributed.

## Decision

TAER is a SwiftUI menu-bar app (`MenuBarExtra`, `LSUIElement`) that:

- starts at login through the login item APIs (`SMAppService.mainApp`),
- stays resident while running and checks every 30 seconds whether the daily run (default
  03:00) is due, catching up after login/wake if the latest scheduled occurrence was missed,
- shows status, progress and last/preview results in the menu bar, with Settings and a
  setup window,
- guides the user through enabling Open at Login and iCloud Drive access instead of enabling
  them silently.

No bundled LaunchAgent helper is shipped in v1.

## Consequences

- One moving part: the app itself. Settings, logs and status are in one place.
- Scheduling depends on the app staying running; quitting TAER pauses automatic runs until
  the next login. The menu bar makes this visible.
- Login item registration is user-facing (System Settings may show an approval step). The
  setup window explains it rather than hiding it.
- If a future requirement needs runs while the UI is closed, an `SMAppService.agent` helper
  can be added behind the same scheduler abstractions. This is a two-way door.

## Alternatives considered

- **Bundled LaunchAgent** (the prototype): proven, but duplicates status/config/logs, needs
  a separate plist lifecycle and was the part most likely to need hand-holding across
  updates.
- **Bare background daemon**: smaller, but no trustworthy way to show progress or explain
  permissions, and unusable for a human without a UI.
- **Shortcuts automation**: depends on Shortcuts and shell permissions; not a self-contained
  app.
