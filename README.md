# TAER

<img src="docs/icon.png" width="128" alt="TAER icon">

**TAER** makes your Apple devices *tær* — clear. The name is the Icelandic word for clear, as
in clear water; clear water reflects a cloudy sky. TAER moves files in iCloud Drive that you
have not touched for a while into the cloud, so the device becomes clear of local copies.
There is a macOS menu-bar app and a folder-scoped iPhone/iPad app.

A small menu-bar app for macOS. After 30 untouched days (configurable), a file's local copy is
evicted; the file stays in iCloud and downloads again when you open it. Files are always
handled **oldest first**. TAER starts at login, runs daily, and guides you through the two
one-time permissions instead of hiding them.

```
Files untouched for N days  →  sorted by touched (oldest first)  →  local copy evicted  →  iCloud copy remains
```

## What it does

- **30-day retention window** by default, adjustable from 1 to 365 days in Settings.
- **Touched** means the later of last content modification and last opened date. A file is
  skipped if either is inside the window; a file that was modified long ago but opened
  yesterday stays on disk.
- **Oldest first, every run.** Candidates are sorted by touched, then path.
- **Daily run** at a configurable hour (default 03:00), with catch-up after login or wake when
  the latest scheduled occurrence was missed.
- **Open at Login** via a login item, with guided setup.
- **Preview** (dry run) shows how many files would move and how much space would be freed
  without evicting anything.
- **Progress and history** in the menu bar: files checked, files moved, failures, last run,
  last Preview from this session, next run.

### Safety rules

TAER only evicts a file when **all** of these hold:

| Rule | Why |
| --- | --- |
| Untouched longer than the retention window | The user's rule: stale files leave the disk |
| Uploaded to iCloud (`isUploaded`) | Never remove the only local copy of unsynced work |
| Still has a local copy | Nothing to do otherwise; already-cloud files are counted and skipped |
| Re-checked right before eviction | The scan may be minutes old; edits, opens or a new pin since then cancel that file |
| Not pinned ("Keep Downloaded") | An ancestor folder's pin also protects the file |
| Not hidden, and an iCloud Drive item | Only the iCloud Drive root is considered |
| Package counted as one file | Pages, Keynote, Numbers, Photos libraries, RTFD, apps, … never descended into |

Eviction removes only the **local** copy. TAER never deletes a file from iCloud and has no
delete/trash action. Finder shows the download icon; opening the file downloads it again.

Just before each eviction, the runner re-reads the file and applies the same rules again; a
candidate that changed since the scan is skipped (`changedDuringRun`) and never reaches the
eviction backend. Symlinks and paths outside the iCloud Drive root are refused.

Exact boundary: a modification or open exactly at the cutoff counts as recent. A file must be
strictly untouched for longer than N days.

## Install

Requirements: macOS 14 or later for the Mac app, iOS/iPadOS 18 or later for the mobile app, a
signed-in iCloud account, Xcode with Swift 6 (developed with Xcode 27.2), and
[XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) to build from
source. There are no external Swift packages.

```sh
git clone https://github.com/nnv-ark/TAER.git
cd TAER
brew install xcodegen
scripts/install.sh
```

`scripts/install.sh` generates the Xcode project, builds Release, copies
`/Applications/TAER.app`, and opens it.

Signing:

- Without extra setup the app is **ad-hoc signed**. It works, but every rebuild is a new
  signature and macOS asks for iCloud Drive access again.
- For a stable local signature (and the release build), copy
  `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig` (untracked), set
  `DEVELOPMENT_TEAM` (your own Team ID) and
  `CODE_SIGN_IDENTITY = Developer ID Application`. This is also the path to a notarized
  release later.

PR builds with ad-hoc signing are expected; a publicly downloadable, notarized binary is not
shipped yet.

### First-run setup

TAER opens a setup window on first launch. The app's purpose is automation, so the steps are
one-time and short:

1. **Allow iCloud Drive Access.** The first time TAER reads iCloud Drive, macOS shows its
   standard prompt: *"TAER wants to access files managed by iCloud Drive."* Click **Allow**.
   The setup window can trigger the check and has a **Open Files & Folders Settings** button
   for the case where the prompt was previously denied
   (System Settings → Privacy & Security → Files & Folders → turn on iCloud Drive for TAER).
   Full Disk Access is **not** required.
2. **Turn on Open at Login.** Click **Enable Open at Login**. TAER registers itself as a login
   item (`SMAppService.mainApp`); if macOS wants approval it opens
   System Settings → General → Login Items, where TAER appears under **Open at Login** and
   you turn it on. The setup window says exactly that and has a button to reopen the pane.

You can close the setup window and come back via **Set Up TAER…** in the menu bar. The menu
bar shows a warning while either step is incomplete. TAER must be in `/Applications` for the
login item to be reliable. The app does not enable the login item silently.

## Use

Click the TAER cloud icon in the menu bar:

- **Run Now** — scan and evict immediately (oldest first).
- **Preview** — scan only; no files are touched.
- **Set Up TAER…** — reopen the setup window.
- **Settings…** — retention days, daily hour, Open at Login, iCloud Drive status, log, version.
- **Quit** — automatic runs pause until the next launch/login.

Settings details:

- **Untouched days** — 1…365, default 30.
- **Daily run** — 00:00…23:00, default 03:00. The scheduler checks every 30 seconds whether a
  run is due and catches up if the Mac slept through the scheduled time.
- **Show Log in Finder** — opens `~/Library/Logs/TAER.log`.

Log: a start line and an appended summary line per run (scheduled/manual/preview, counts,
freed MB, backend, skip counts including `changedDuringRun`), plus individual failures (up to
20 per run; home-abbreviated paths and error text capped at 300 characters). The log file is
created with owner-only permissions and is never truncated while appending. `os.Logger` uses
subsystem `is.nnv.taer` with private interpolation for error text.

## iPhone and iPad

`TAERMobile` is a universal iOS/iPadOS app with the same rules, oldest-first order and
`TaerKit` engine. iOS is not macOS: a third-party app cannot enumerate the whole iCloud Drive
without user selection, has no login item and no guaranteed daily run. TAER Mobile therefore
works **folder-scoped**:

- Choose one or more folders in the system Files picker once. TAER stores security-scoped
  bookmarks and only ever reads/evicts inside those folders. The picker may also offer the
  iCloud Drive container itself; that is simply treated as one granted folder and shown as
  "iCloud Drive". Removing a folder revokes its access.
- On iPhone/iPad, **touched = last modified only**. Files exposes no last-opened date for
  iCloud Drive documents; this is a documented deviation from the Mac.
- Same safety rules and revalidation before each eviction; eviction uses the public
  `FileManager.evictUbiquitousItem` API (no `brctl`). Nothing is deleted from iCloud and an
  evicted file downloads again when opened.
- **Preview** and **Run Now** with the same progress and a persisted last-run summary.
- **Background:** a BGProcessingTask is requested for the configured daily hour and an App
  Intent ("Run TAER Now") is exposed to Shortcuts. Neither is guaranteed at 03:00: iOS
  chooses when background work runs, and a Shortcuts automation that opens TAER may require
  the device to be unlocked. The UI always describes this as best effort.

Build/run: run `scripts/generate.sh`, open `TAER.xcodeproj`, pick the `TAERMobile` scheme and
your iPhone/iPad. Device signing uses the Apple Development identity and the team from the
untracked `Config/Secrets.xcconfig`; no team ID is committed. The target builds for the iOS
simulator in `scripts/check.sh` (without signing).

Verified on an iPhone 15 Pro Max (iOS 27.2.1): a folder granted through the picker reported
two iCloud files as `isUbiquitousItem = true`, `isUploaded = true` and a real download status;
`evictUbiquitousItem` succeeded and the file became
`NSURLUbiquitousItemDownloadingStatusNotDownloaded`. The same universal target is built for
iPad and its layout was checked in the iPad simulator; the on-device iPad repeat is still
pending a connected iPad. Scanning the whole iCloud Drive container on iPhone took more than
five minutes for ~21k items in our test, so prefer granting specific folders for phone runs
and keep the app open until the run finishes.

### App Store status (iPhone/iPad)

The iPhone/iPad app is being prepared for its first App Store release, version 1.0.0. The
listing copy, privacy manifest, privacy/support pages, screenshots, distribution profile and
archive/upload scripts are in [`AppStore/`](AppStore/README.md). App Store Connect now has the
app record, version 1.0.0, listing text, screenshots and build 1 attached. App Privacy,
price, availability and Content Rights are complete, and version 1.0.0 was submitted for
App Review on 2027-01-02 (now `WAITING_FOR_REVIEW`, free in 174 countries/regions excluding
China mainland). The Mac app is not part of the App Store submission because it is
unsandboxed and uses the undocumented `brctl` tool.

## How it works

`TaerKit` (local Swift package, no dependencies) holds the rules and the run:

- **SelectionPolicy** — pure: file facts + now + retention window → eligible or one of
  `modifiedRecently`, `openedRecently`, `pinned`, `notUploaded`, `alreadyInCloud`.
  `touched = max(modified, lastUsed)`; candidates sorted by `(touched, path)`.
- **CloudScanner** — enumerates the iCloud Drive root, reads resource values, Spotlight's
  last-opened date and the pin xattr (on the file and ancestors). Reports progress every 250
  checked items. Packages are one item.
- **DailySchedule** — pure calendar arithmetic for the next/most-recent occurrence and due
  state.
- **EvictionRunner** — scan off the main actor, sort oldest first, evict through a bounded
  task group (8 concurrent by default), yield progress events, produce a `RunSummary`.
- **EvictionBackend** — protocol with two implementations. Primary: `/usr/bin/brctl evict`.
  Fallback: `FileManager.evictUbiquitousItem`, chosen only if `brctl` is missing.

The app (`TAER/`, SwiftUI, MainActor-default, Swift 6 strict concurrency) owns the menu bar,
setup window, Settings, UserDefaults persistence, the 30-second scheduler and login-item
guidance. It is unsandboxed with hardened runtime (ADR 0003).

Why `brctl` and not the Foundation API? On macOS 27.2 the Foundation call failed for every
attempted iCloud Drive file with `NSFileProviderErrorDomain -2008` ("cannot be evicted"),
while `brctl evict` succeeded. `brctl` is not a documented public API, so the protocol and
fallback exist to contain that risk. See ADR 0002.

### Measured behaviour

On the author's Mac (macOS 27.2, December 2026), the earlier prototype of the same rules found
43,831 files in iCloud Drive; 43,638 were older than 30 days. The first full Preview planned
**41,107 evictions (≈289 GB)** after skipping recently opened, not-yet-uploaded and already
cloud-only files. A scan of that tree took about three minutes; eviction runs at roughly 9
files/second with 8 concurrent `brctl` calls. Expect the first run to take a while; later runs
only scan and skip what is already in the cloud.

## Permissions and privacy

- **iCloud Drive access** (`kTCCServiceFileProviderDomain`) is the only permission required.
  macOS asks when TAER first reads the iCloud Drive root. The setup window and menu bar explain
  it; settings → Privacy & Security → Files & Folders is where a denial is changed.
- No Full Disk Access request, no sandbox escape, no helper daemon.
- TAER makes **no network requests** and has no telemetry, accounts or analytics. `brctl`
  talks to the local iCloud daemon; iCloud itself syncs as usual.
- Everything stays on the Mac: `~/Library/Logs/TAER.log` and UserDefaults for the app.

## Development

Layout:

| Path | What |
| --- | --- |
| `TaerKit/` | Multiplatform core: `SelectionPolicy`, `DailySchedule`, `CloudScanner` (macOS), `EvictionBackend`s, `EvictionRunner`, `RunSummary` |
| `TaerKit/Tests/` | Swift Testing tests for the three seams |
| `TAER/App/` | `TAERApp`, `AppDelegate`, `AppModel`, login item, log |
| `TAER/App/Views/` | `MenuBarView`, `SettingsView`, `SetupView` |
| `TAERMobile/` | iPhone/iPad app: folder bookmarks, mobile scanner/validator, model, BGProcessingTask, App Intent, `MobileRootView` |
| `TAER/Resources/TAER.icon` | Icon Composer source (Xcode compiles it to Assets.car + .icns fallback) |
| `project.yml` | XcodeGen spec (the `.xcodeproj` is generated, not committed) |
| `scripts/` | `generate.sh`, `check.sh`, `install.sh`, `install-hooks.sh` |
| `Config/` | `Base.xcconfig`; untracked `Secrets.xcconfig` for Developer ID |
| `docs/adr/` | Decisions 0001–0005 (Mac and mobile) |
| `.scratch/taer-v1/spec.md` | Mac v1: problem, stories, implementation and testing decisions |
| `.scratch/taer-mobile-v1/spec.md` | Mobile v1: folder-scoped access, spike result, background limits |
| `GLOSSARY.md` | Canonical terms (use these exact words) |

```sh
scripts/check.sh            # the CI gate: format lint, TaerKit tests, Mac app build, iOS simulator build
scripts/check.sh --fast     # lint + TaerKit tests (pre-commit hook)
scripts/install-hooks.sh    # install the pre-commit hook
swift test --package-path TaerKit
```

Warnings are errors; Swift 6 strict concurrency is on. CI runs on `macos-26` and selects the
newest Xcode the runner image has (currently 26.x); local development uses Xcode 27.2.
The test seams (agreed with the owner) and the test matrix are in the spec. Tests do not touch
TCC, real iCloud or real `brctl`; those are verified manually on a Mac (launch, allow the
prompt, Preview, small run, compare with Finder's Remove Download). After each macOS update,
do that smoke test: `brctl` is undocumented and could change.

See `CONTRIBUTING.md`, `AGENTS.md`, `GLOSSARY.md` and `docs/adr/`.

## Known limitations

- `brctl` is undocumented and has been reported removed/re-added across macOS versions. The
  Foundation fallback may itself return `nonEvictable` on current macOS; a future macOS update
  may need a new backend. The UI and tests are isolated from that detail.
- Automatic runs require the app to stay running. Quitting stops the scheduler; the next login
  starts it again.
- The iCloud Drive consent is per app signature. Ad-hoc rebuilds cause a fresh prompt; use the
  Developer ID config for a stable local install.
- One policy for the whole iCloud Drive. No per-folder rules, profiles, or other providers.
- No public notarized release or auto-updates yet. The iPhone/iPad app is being prepared for
  the App Store (see `AppStore/README.md`); the Mac app is not App Store-distributable as-is.
- Packages are treated as a single item; if a package's own resource values are unavailable it
  is left alone rather than partially processed.
- On iPhone/iPad only granted folders are visible; `touched` is modification-only; background
  and Shortcuts runs are best effort and may be delayed or require an unlocked device. There
  is no login item and no whole-Drive guarantee.
- A whole-Drive foreground scan on iPhone/iPad is slow (minutes for tens of thousands of
  files) and is suspended when the app is locked/backgrounded. Prefer specific folders on
  mobile; the Mac app is the fast full-Drive option.

## Roadmap

- Notarized GitHub release built in CI, then an update mechanism.
- An optional headless mode/helper for Macs where the menu-bar app is not running, using the
  same scheduler/runner seams.
- A remote companion (status and trigger the Mac from iPhone/iPad via CloudKit or LAN).
- More backends for other FileProvider locations (out of scope for v1).
- Richer run history and per-run details in the UI.

## Íslenska

**TAER** („tær“ — tært vatn speglar skýin) flytur skjöl í iCloud Drive sem hafa ekki verið
snert í 30 daga í skýið. Skjölin haldast óbreytt í iCloud og sækjast aftur þegar þeim er
opnuð. Alltaf er byrjað á elstu skjölunum. Mac-útgáfan opnast við innskráningu og keyrir
daglega (sjálfgefið kl. 03:00), en þú getur smellt á **Run Now** eða **Preview** í
valmyndarstikunni.

Frumstillingar:

1. Keyrðu `scripts/install.sh` (krefst Xcode og XcodeGen; `brew install xcodegen`).
2. Í uppsetningarglugganum: smelltu á **Allow** þegar macOS spyr hvort TAER megi opna skjöl
   sem iCloud Drive stjórnar.
3. Ýttu á **Enable Open at Login** og samþykktu TAER undir
   System Settings → General → Login Items → Open at Login ef macOS biður um það.

Stillingar: **Settings…** → „Untouched days“ (sjálfgefið 30) og „Daily run“ (sjálfgefið
03:00). Þú getur líka skoðað stöðuna, logg og opnað stillingasíður þaðan. Full Disk Access
er ekki krafist; aðeins iCloud Drive-aðgangur. Engin gögn eru eyðilögð og forritið sendir
ekkert út á netið.

**Á iPhone/iPad (iOS/iPadOS 18+)** er TAER Mobile: þú velur iCloud Drive möppur í skráavali
og TAER vistar bókamerki fyrir þær; forritið vinnur aðeins innan þeirra. Þar þýðir „óhreyft“
síðasta breytingu (Files gefur ekki „last opened“). Eviction notar opinbert iOS-API og
eyðir engu úr iCloud. Bakgrunnsvinna (`BGProcessingTask`) og Shortcuts-aðgerð eru
best-effort; iOS ákveður tímann og engin trygging er fyrir kl. 03:00. Byggðu með
`scripts/generate.sh` og opnaðu `TAER.xcodeproj` (scheme `TAERMobile`); þróunaraðgangur kemur
úr ósporuðu `Config/Secrets.xcconfig`.

## License

MIT — see `LICENSE`.
