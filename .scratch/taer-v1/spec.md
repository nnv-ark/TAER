# TAER v1 — Spec

**Status:** accepted 2026-12-15
**Owner:** NNV
**Repo:** `nnv-ark/TAER`
**Mode:** Small feature loop (fits one context; no ticket split)

## Problem Statement

iCloud Drive holds ~284 GB locally on this Mac. "Optimize Mac Storage" is off and, even when
on, has no age threshold: it gives no guarantee that a file untouched for 30 days becomes
cloud-only. Removing downloads by hand, file by file, is tedious and easy to forget. An
earlier LaunchAgent prototype proved the rules and the `brctl` path, but it lives in a user
folder, needs a LaunchAgent and cannot be developed or distributed like an app.

## Solution

TAER is a macOS menu-bar app that makes the Mac *tær*: files in iCloud Drive that have been
untouched for longer than the retention window (default 30 days) are evicted — their local
copy is removed while the iCloud copy remains — oldest first. It runs daily, starts at login
through a login item, and guides the user through the two one-time permissions. A Preview
shows the plan without evicting. The user can change the retention window and daily hour.

## User Stories

1. As a Mac owner, I want stale iCloud Drive files to become cloud-only automatically after
   30 days, so that I reclaim disk space without thinking about it.
2. As a user, I want the oldest files handled first, so that the most clearly stale files are
   the first to leave the disk.
3. As a user, I want a Preview that tells me how many files would move and how much space
   would be freed, so that I can trust the rules before the first run.
4. As a user, I want to choose how many untouched days count as stale, so that I can tune
   TAER to my work habits.
5. As a user, I want a daily run at a hour I choose (default 03:00) and a catch-up after
   login or wake, so that a sleeping Mac does not skip a day.
6. As a user, I want TAER to start at login, so that I never have to launch it myself.
7. As a user, I want guided setup that opens the right System Settings panes and shows me
   where to allow iCloud Drive access and turn on Open at Login, so that setup is not guesswork.
8. As a user, I want to see progress (files checked, files moved, current age) and the last
   run's result, so that I know what happened and how long it took.
9. As a user, I want files I marked "Keep Downloaded" to be left alone, so that TAER does
   not fight my explicit choice.
10. As a user, I want files that were modified or opened within the window, files not fully
    uploaded, and files already in the cloud to be skipped, so that no unsynced work is at
    risk and work is not repeated.
11. As a user, I want evicted files to download again when I open them, so that nothing is
    lost and normal use continues.
12. As a user, I want failed evictions counted and logged, so that TAER never pretends a
    run was perfect.
13. As a maintainer, I want the selection rules, the schedule and the scan→rank→evict flow
    covered by tests, so that future changes are safe.
14. As a maintainer, I want a README, glossary, ADRs and this spec, so that the project can
    be picked up months from now.
15. As a maintainer, I want CI to lint, build, test the kit and build the app with warnings
    as errors, so that the repo does not rot.
16. As a future macOS user, I want the eviction mechanism isolated behind a backend
    interface with a fallback, so that removal of `brctl` does not immediately break TAER.
17. As a user, I want each candidate re-checked immediately before its local copy is removed,
    so that a file I edited, opened or pinned while the run is in progress stays on disk.

## Implementation Decisions

**Modules.** A pure Swift kit (`TaerKit`, local Swift package) and the SwiftUI app (`TAER`).
No external packages. The app owns UI, settings persistence, scheduling and login-item
guidance; the kit owns rules, scanning, eviction and run bookkeeping.

**Domain terms** are defined in `GLOSSARY.md`: touched, retention window, eligible file,
candidate, package, oldest-first, eviction, backend, Preview, run, Run Summary, setup,
login item, iCloud Drive access, readiness, revalidation.

**Selection.** Eligibility is a pure function of file facts + now + retention window, in this
order: modified at or within the window (`modified >= cutoff`) → `modifiedRecently`; opened
at or within the window (`lastUsed >= cutoff`) → `openedRecently`;
pinned (xattr on the file or any ancestor) → `pinned`; not uploaded → `notUploaded`; no local
copy (download status `.notDownloaded`) → `alreadyInCloud`; otherwise eligible. Touched =
max(modified, last opened). Dates exactly at the cutoff are recent. Hidden files, symlinks
and non-iCloud files are not considered. Packages (the macOS package flag or the listed
extension set) are one candidate and are not descended into; their size is summed recursively
for the freed-bytes estimate.

**Scanning.** Live scanner enumerates the iCloud Drive root, reads resource values and reads
last-opened from Spotlight metadata. Scan progress is reported every 250 checked items.
Permission failure at the root is surfaced as a typed error so the app can show the iCloud
Drive access guidance.

**Eviction.** Backend interface with a primary `brctl evict` implementation and a fallback
`FileManager.evictUbiquitousItem` implementation. The default backend is chosen at run start:
`brctl` if the executable exists, else the fallback. See ADR 0002.

**Revalidation.** Immediately before each eviction the runner re-reads that file (resource
values, last-opened, pin xattr) and re-applies the eligibility rules with the current time; it
also refuses symlinks and paths outside the iCloud Drive root. A candidate that no longer
qualifies is skipped as `changedSinceScan` (logged as `changedDuringRun`) and never reaches
the backend.

**Run flow.** Scan off the main actor → sort candidates by touched ascending then path →
process in bounded parallel batches (default 8 concurrent evictions), revalidating each →
progress events → Run Summary. Preview skips the eviction stage, counts every candidate as
moved-in-plan and never updates `lastRunAt`. Failures are sampled (max 20 paths,
home-abbreviated, error text capped at 300 characters, in the persisted summary) and never
abort the run. Stream termination cancels a running scan cooperatively.

**Settings.** Persisted in UserDefaults: retention window (default 30, range 1…365), daily
hour (default 3, 0…23), last run time, last attempt time (retry throttle), last Run Summary
(JSON), and whether setup has been shown. A date computation tells whether a run is due (now
after the most recent scheduled occurrence and no run since) and the next occurrence.

**Scheduling.** While TAER runs (menu-bar app), a loop checks every 30 seconds whether a
scheduled run is due. Automatic runs are gated on readiness (iCloud Drive access present).
Preview and "Run Now" are disabled until readiness so the user fixes access instead of
collecting failed scans. A failed scan is retried no sooner than 10 minutes later; the
throttle timestamp is set at run start, refreshed on failure, persisted, cleared on success
and cleared on acquiring readiness so a due run starts on the next check. Run failures never
update `lastRunAt`; only a completed run (scan succeeded) does.

**Login item.** Registration uses `SMAppService.mainApp`. TAER does not enable it silently on
first launch: the setup window has an action that registers the app and, if macOS needs
approval, opens the Login Items settings pane; the setup text says exactly where to turn on
TAER. The app must live in `/Applications` for the login item to be reliable.

**Setup.** A setup window appears on first launch and is re-openable from the menu. It has
two steps with live status (iCloud Drive Access, Open at Login), buttons that request access
and open the relevant System Settings panes (Privacy & Security → Files & Folders for iCloud
Drive; Login Items for Open at Login) and a "Reveal TAER in Finder" helper. Reading the iCloud
Drive root is what lets macOS show its standard consent prompt; the app never circumvents TCC.
Access status is re-checked periodically while missing.

**Menu-bar UI.** A menu-bar item (no Dock icon, `LSUIElement`) shows: setup warning when
incomplete (iCloud Drive access or Open at Login); current activity (scanning with count, or
evicting with processed/total, evicted, failed and the touched date of the current oldest
file); idle state with last run summary (including duration), last Preview summary from this
session and next scheduled run; actions Run Now, Preview, Setup, Settings, Quit.

**Settings UI.** Retention window stepper, daily hour picker, Open at Login status and
guidance, iCloud Drive access status with "Check Again" and "Open Settings", Show Log, version.

**Logging.** A single append-only log in `~/Library/Logs/TAER.log` with run start/finish
summaries, skip counts (including `changedDuringRun`), backend name and failure samples
(home-abbreviated paths, error text capped at 300 characters, up to 20); the file is created
with owner-only permissions and never truncated. `os.Logger` with subsystem `is.nnv.taer`
and private interpolation for error text. No other network or telemetry.

**Identity and platform.** App name TAER, repository `nnv-ark/TAER`, bundle ID
`is.nnv.taer`, macOS 14.0+, Swift 6 strict concurrency, MainActor default isolation in the
app, warnings as errors. XcodeGen project spec; the `.xcodeproj` is generated and not
committed. Unsandboxed with hardened runtime (ADR 0003). Default signing is ad-hoc for
development; an untracked secrets xcconfig can supply a Developer ID/team for release.

**Docs and process.** `README.md` (English, with an Icelandic summary), `GLOSSARY.md`,
`docs/adr/0001…0003`, this spec, `CONTRIBUTING.md`, `AGENTS.md` with pointers, `LICENSE` (MIT).
CI runs lint, kit tests and the app build on the newest GitHub macOS runner.

## Testing Decisions

Three seams, confirmed with the owner:

1. **SelectionPolicy** — pure rules. Tests cover every ineligibility reason, the exact
   boundary, the touched definition, oldest-first sort and deterministic tie-break. No
   filesystem, clock or iCloud.
2. **DailySchedule** — pure calendar arithmetic. Tests with a fixed UTC calendar cover
   most-recent occurrence before/at/after the hour, next occurrence, due/not-due and the
   first-run case.
3. **EvictionRunner** — the scan→rank→revalidate→evict flow with an injected fake scanner,
   fake backend and fake validator. Tests cover the full event sequence (scanning → scanned →
   progress → finished), oldest-first order with concurrency 1, the concurrency cap with
   concurrency 8, Preview making zero backend calls, per-file failure accounting, summary
   contents, failure sample cap and candidates rejected by revalidation never reaching the
   backend. Eligibility itself is tested at the SelectionPolicy seam.

Tests use Swift Testing, run with `swift test --package-path TaerKit`, and are part of the
single `scripts/check.sh` gate (format lint, kit build/test with warnings as errors, app
build with warnings as errors). Not automated: TCC/iCloud Drive access, real iCloud sync
and real `brctl` behaviour. Those are checked manually on a real Mac (app launch, Preview,
small manual run, Finder "Remove Download" comparison).

## Out of Scope

- Dropbox, OneDrive, Google Drive and other FileProvider locations.
- Deleting files from iCloud or the Trash; TAER only removes local copies.
- Per-folder rules, multiple profiles, a CLI, a bundled LaunchAgent/helper daemon, menu-bar
  progress glyphs.
- Changing "Optimize Mac Storage", Finder integration or a full-window main app.
- Sandboxed/App Store distribution; notarized public releases and Sparkle updates.
- iOS/iPadOS.

## Further Notes

- `brctl` is not a documented public API and has been reported removed/re-added across macOS
  releases. Foundation's eviction API returned `nonEvictable` for iCloud Drive files on this
  Mac (macOS 27.2), which is why `brctl` is primary. The backend interface keeps the blast
  radius small if Apple changes this.
- iCloud Drive is protected by TCC (`kTCCServiceFileProviderDomain`). An interactive app
  receives the standard "wants to access files managed by iCloud Drive" prompt; a launchd
  child (the prototype) could not show that prompt and got EPERM until Full Disk Access was
  granted. TAER's GUI relies on the prompt, not Full Disk Access. A fresh app signature needs
  a fresh grant.
- The old prototype LaunchAgent is retired locally when TAER
  takes over; do not run both, as they would race on the same candidates.
- Local install uses the Developer ID Application certificate supplied by the untracked
  `Config/Secrets.xcconfig`; CI builds ad-hoc. `SMAppService` and login-item behaviour are
  verified in `/Applications`. Notarization is a later release step.
