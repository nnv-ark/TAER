# ADR 0005 — Mobile background runs are best-effort (BGProcessingTask + Shortcuts App Intent)

**Status:** accepted (2026-12-15)

## Context

On macOS TAER runs at login, keeps a menu-bar item and checks every 30 seconds for a missed
daily run. iOS has no login item, no persistent menu-bar process and no API that guarantees a
run at 03:00. BGTaskScheduler requests are opportunistic: the system chooses when (and
whether) to launch BGAppRefreshTask/BGProcessingTask. A Shortcuts personal automation can
invoke an App Intent, but the user must create it and iOS may require the device to be
unlocked; Apple does not guarantee a fixed wall-clock run.

## Decision

- TAER Mobile schedules a **BGProcessingTask** for the next configured daily time (default
  03:00) using a permitted identifier. The request is re-scheduled after launch and after
  each run. Timing is best-effort and explicitly labelled as such in the UI and README.
- TAER Mobile exposes an **App Intent** ("Run TAER Now") that a user can add to a Shortcuts
  personal automation. The app does not create or enable automations itself.
- Background work uses the same engine and bookmarks as the foreground; if the system expires
  the task, the run is cancelled and whatever summary/error is available is recorded. No
  silent deletion and no claim of a completed run in that case.
- The app never claims "runs daily at 03:00" on iOS; the Mac app remains the only guaranteed
  daily scheduler.

## Consequences

- Users who need a guaranteed schedule should keep the Mac app as the primary automation or
  use Shortcuts and accept the platform's unlock/opportunistic constraints.
- Background tasks can be disabled by the user (background app refresh) or by low power;
  the UI should show a hint, not a false guarantee.
- An App Intent that opens TAER to run is reliable when the app can open; a headless scan
  remains bounded by iOS's background time budget. Implementations must pick the honest
  variant and test it on a device.
- This is a platform limitation, not a temporary bug; the docs and UI must not overpromise.

## Alternatives considered

- **Claim daily 03:00 and hope:** misleading; rejected.
- **Silent push / server scheduling:** requires a server and still does not guarantee app
  execution; rejected for v1.
- **Shortcuts only:** no background attempt unless the user creates an automation; BGTask is
  a useful best-effort default.
- **Remote Mac trigger:** separate feature; keeps the Mac rules but needs Mac availability and
  a CloudKit/LAN channel.
