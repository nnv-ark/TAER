# GLOSSARY

Canonical terms for TAER. Use these exact words in code, specs, tickets, PRs and chat.

## TAER

The name of the app and repo. From Icelandic *tær* ("clear", as in clear water) — clear water
reflects a cloudy sky, and the app moves old files into the cloud so the Mac becomes "TAER"
(clear of local copies). Not an acronym. Bundle ID: `is.nnv.taer`.

## touched

A file's last touch is the later of its last content modification and its last opened date
(Spotlight's `kMDItemLastUsedDate`, Finder's "Last opened"). A file is **untouched for N days**
when `touched` is older than N days. A date exactly at the cutoff counts as recent: the file
must be strictly older. Note the contrast: checking both dates means a file that was modified
long ago but opened yesterday is *touched*.

On iOS/iPadOS there is no last-opened data for Files provider documents, so mobile `touched`
is the modification date alone. The owner accepted this as a documented platform deviation.

## retention window

The configured number of days (default **30**) that a file must be untouched to become a
candidate.

## eligible file

An iCloud Drive file that is:

- uploaded to iCloud,
- still has a local copy (download status other than `.notDownloaded`),
- not pinned ("Keep Downloaded", xattr `com.apple.fileprovider.pinned` on the file or an
  ancestor),
- not hidden, and
- untouched for longer than the retention window.

A **package** (Pages, Keynote, Numbers, Photos library, RTFD, app, …) counts as one file; TAER
never descends into a package.

## candidate

An eligible file. The run's plan is the list of candidates.

## revalidation

Immediately before evicting one candidate, TAER re-reads that file and applies the eligibility
rules again with the current time (and refuses symlinks or paths outside the iCloud Drive
root). A candidate that no longer qualifies is skipped as `changedSinceScan` (logged as
`changedDuringRun`) and never reaches the backend. This closes the gap between a scan that can
take minutes and the eviction of an item later in the plan.

## oldest-first

Candidates are sorted by `touched` ascending (oldest touch first). Ties are broken by path so
the order is deterministic. Every run, including Preview, uses this order.

## eviction

Removing a file's local copy while the iCloud copy remains. The file shows the cloud/download
icon in Finder and downloads again when opened. Eviction deletes no user data.

## backend

The mechanism that performs one eviction. Primary backend: `brctl evict`. Fallback backend:
`FileManager.evictUbiquitousItem` (used only if `brctl` is unavailable, e.g. after a future
macOS removes it).

## granted folder

An iCloud Drive folder (or the iCloud Drive container, if the picker offers it) that the user
selected with the system document picker. TAER Mobile can only read and evict inside granted
folders. Mobile uses `FileManager.evictUbiquitousItem` as its backend; there is no `brctl` on
iOS.

## bookmark

The security-scoped bookmark stored for a granted folder. Resolving it and calling
`startAccessingSecurityScopedResource` gives TAER access for the run. A stale or revoked
bookmark is surfaced and the user re-picks the folder.

## best-effort background run

An iOS BGProcessingTask or Shortcuts-launched run. iOS chooses the actual time and may skip or
delay it; it is not the Mac's guaranteed daily scheduler, and it is always described that way
in the UI and README.

## Preview

A scan-only run: computes the plan (candidate count, oldest-first order, freed bytes) and
evicts nothing. Also called a dry run.

## run

One scan followed by eviction of candidates, oldest first. A run ends with a **Run Summary**.

## scheduled run

An automatic run, once per day at the configured hour (default **03:00**), or a catch-up run
after login/wake when the latest scheduled occurrence was missed.

## Run Summary

The result of a run: start/end time, retention window, candidate/evicted/failed counts, freed
bytes, skipped counts, backend name and a bounded sample of failures. Persisted as the last
manual or scheduled run.

## setup

The one-time guidance TAER shows on first launch:

1. **iCloud Drive access** — the macOS consent prompt: "TAER wants to access files managed by
   iCloud Drive." Granted by clicking Allow; managed under Privacy & Security → Files & Folders.
2. **Open at Login** — the login item registration via `SMAppService.mainApp`; TAER opens the
   Login Items settings pane if macOS requires approval.

## login item

The macOS registration that launches TAER at login. Shown under
System Settings → General → Login Items → Open at Login.

## iCloud Drive access

The TCC permission (`kTCCServiceFileProviderDomain`) that lets TAER read
`~/Library/Mobile Documents/com~apple~CloudDocs`. macOS asks once when TAER first reads iCloud
Drive; clicking Allow records the grant. After a denial, turn on iCloud Drive for TAER under
System Settings → Privacy & Security → Files & Folders. Full Disk Access also covers it but is
a broader permission TAER does not ask for.

## readiness

The setup state in which iCloud Drive access is granted. Automatic runs are gated on readiness.
Until then, setup and the menu bar show the permission guidance, and Preview / "Run Now" are
disabled so the user fixes access instead of collecting failed scans.
