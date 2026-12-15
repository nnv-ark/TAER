# TAER Mobile v1 — Spec

**Status:** accepted 2026-12-15; spike passed on the owner's iPhone 15 Pro Max (iOS 27.2.1)
**Owner:** NNV
**Repo:** `nnv-ark/TAER` (same app family)
**Platforms:** iPhone + iPad, iOS/iPadOS 18.0+, universal. Bundle ID `is.nnv.taer`.
**Mode:** Large; first deliverable is an on-device spike that can stop the project if the
platform cannot evict.

## Problem Statement

TAER works on the Mac, but the owner wants to run it on an iPhone and an iPad too. iOS is not
macOS: a third-party app cannot enumerate the iCloud Drive root, gets no login item, cannot
schedule a guaranteed 03:00 run, and has no equivalent of Spotlight's "last opened" for Files
provider documents. The mobile version must therefore be honest about what it can do instead
of pretending to be the Mac app.

Confirmed facts (see `docs/adr/0004` and `docs/adr/0005`):

- Access is folder-scoped: the user picks one or more iCloud Drive folders with the document
  picker; the app receives security-scoped URLs and may persist bookmarks. Access is
  revocable in Settings.
- `FileManager.evictUbiquitousItem(at:)` is public on iOS/iPadOS and Apple DTS says it can
  evict an iCloud file, but only for a URL the app can access. It cannot target Apple's
  iCloud Drive FileProvider domain as a whole.
- There is no login-item concept and BGTaskScheduler/BGProcessingTask is opportunistic. A
  Shortcuts personal automation can call an App Intent, but Apple does not guarantee a
  fixed wall-clock run.
- `kMDItemLastUsedDate` / Finder "Last opened" is not available for Files documents.

## Solution

**TAER Mobile** is a universal SwiftUI app (iPhone + iPad) sharing TaerKit's pure rules and
eviction runner. The user grants one or more iCloud Drive folders once; TAER remembers them
via security-scoped bookmarks, scans only those folders, Preview/Run Now evicts eligible
files through the public iOS eviction API, oldest first, with the Mac's safety rules and
revalidation before each eviction.

In the spike the picker also accepted the iCloud Drive container itself (the stored grant's
folder name was `com~apple~CloudDocs`). TAER treats that as just another granted folder; the
model remains folder-scoped and the app does not claim automatic whole-Drive access.

The mobile `touched` definition is **last modification only** (the owner accepted this
deviation) because there is no last-opened data. TAER Mobile runs best-effort background
processing and offers an App Intent for Shortcuts; the UI says clearly that iOS decides when
background work runs. There is no "whole iCloud Drive" claim and no login item.

## User Stories

1. As an iPhone/iPad user, I want to choose one or more iCloud Drive folders once and have
   TAER remember them, so that I do not re-pick them every run.
2. As a user, I want every operation confined to the folders I granted, so that TAER cannot
   touch anything else.
3. As a user, I want Preview to show how many files would move and how much space would be
   freed, without evicting anything.
4. As a user, I want Run Now to evict the oldest eligible files first and show progress.
5. As a user, I want the retention window to default to 30 days and be adjustable.
6. As a user, I want files modified inside the window, already cloud-only, not uploaded, or
   with a current pin (if detectable) left alone, so that unsynced work is never at risk.
7. As a user, I want each candidate re-checked immediately before eviction, including that
   it is still inside a granted folder and not a symlink.
8. As a user, I want my last run summary and errors kept in the app, so that a background
   run is not invisible.
9. As a user, I want a best-effort background run around a chosen daily time and an App
   Intent I can use in Shortcuts, while the UI is honest that iOS decides the exact time.
10. As a user, I want TAER to work on both iPhone and iPad layouts, including a wide iPad
    presentation that is not a stretched phone form.
11. As a user, I want to remove a granted folder and have TAER stop using it.
12. As a user, I want to be told when a bookmark is stale or access was revoked, so that I
    can re-grant the folder.
13. As a maintainer, I want the same selection/schedule/runner seams tested for both
    platforms and the iOS-specific scanner/validator tested through the same interfaces.
14. As a maintainer, I want a documented spike result on a real device before the full UI is
    claimed to work.
15. As a maintainer, I want CI to build both the macOS app and the iOS simulator target.

## Implementation Decisions

**Shared kit.** `TaerKit` becomes multiplatform: add iOS 18.0 while keeping macOS 14.0.
Platform-neutral types stay shared (SelectionPolicy, DailySchedule, Models, EvictionRunner,
EvictionBackend protocols, FileManagerEvictionBackend, EvictionValidating protocol). macOS-only
code is compiled behind `#if os(macOS)`: CloudScanner (MDItem/xattr/brctl), the macOS
validator and the brctl backend/resolver. EvictionRunner requires explicit scanner, backend
and validator (no macOS defaults); the Mac app and mobile app each wire their own.

**Mobile access.** A `MobileFolderGrant` holds a bookmark, display name and optional
last-known path. Folders are chosen via the system document picker (folders, multiple
selection); bookmarks are stored in Application Support. At app start and after folder
changes each bookmark is resolved and `startAccessingSecurityScopedResource` is called; the
current implementation holds that access for the app session and stops it when the folder is
removed. A stale/unresolvable bookmark is surfaced; the user removes and re-adds the folder.
The app never reconstructs URLs by string paths; it uses the security-scoped URLs from
resolution.

Observed spike: selecting iCloud Drive in the picker returned a folder named
`com~apple~CloudDocs`. The final UI shows that name as "iCloud Drive". Users may grant the
whole container, individual folders, or both.

**Mobile scanner.** Implements CloudScanning over the granted roots. `lastUsed` is always nil
so `touched = modified`. It reads upload/download/package/symlink resource values, rejects
symlinks and non-package directories, treats packages as one candidate, skips hidden files,
and reports scan progress. It counts skip reasons exactly as the Mac scanner does.

**Mobile eviction.** `FileManagerEvictionBackend` (already in TaerKit) is the only backend;
no brctl. A mobile validator re-reads each candidate before eviction, checks it is still
under a granted root, rejects symlinks, and re-applies SelectionPolicy. Any failure is a
counted, sampled run failure; never abort the run.

**Spike gate — passed on iPhone (2026-12-15).** A minimal iOS target on the physical iPhone 15
Pro Max (iOS 27.2.1) proved:
(a) a picked iCloud Drive folder returns usable security-scoped URLs,
(b) `contentModificationDate`, `isUploaded` and `ubiquitousItemDownloadingStatus` are
available/meaningful (2 test files: ubiquitous true, uploaded true, real download status;
package/symlink handling uses the standard resource keys and is not yet separately tested), and
(c) `evictUbiquitousItem` succeeded on the locally downloaded screenshot and the refreshed
diagnostic showed `NSURLUbiquitousItemDownloadingStatusNotDownloaded`.
The evicted file's re-download on open is checked manually in Files; the iPad repeat is
pending a connected iPad. If a future OS removes (c), stop and replan rather than shipping a
button that cannot work.

**UI.** A single-window SwiftUI app (`NavigationStack`/`Form` with a max width on iPad and a
wide two-column-like card layout where useful). Sections: status/recent run; folders (add /
remove / re-pick); rules (retention days, touched=modified footnote); actions Preview / Run
Now with progress; limitations (only granted folders, best-effort background, iOS decides);
about.
No Mac menu-bar item, no login item, no hidden background deletion.

**Background.** A BGProcessingTask with identifier `is.nnv.taer.processing` is scheduled for
the next configured daily time (default 03:00) with no guarantee; it is re-scheduled after
each launch/run. It runs the same engine with the same bookmarks. An App Intent ("Run TAER
Now") is exposed to Shortcuts; the user creates any personal automation. The UI and README
state that exact-time background execution is not guaranteed by iOS. If BGTask cancellation
fires, the running scan/eviction is cancelled and a summary/error is recorded where possible.

**Persistence and logging.** UserDefaults: retention days (1…365, default 30), daily hour
(0…23, default 3) and last Run Summary (JSON). Application Support: bookmark records.
`os.Logger` subsystems `is.nnv.taer` categories `mobile`/`background`; no third-party network
calls. No file log is required in v1; the in-app last run/error is the visible evidence.

**Identity and target.** XcodeGen adds a `TAERMobile` target (`type: application`,
`platform: iOS`, `deploymentTarget: 18.0`, `TARGETED_DEVICE_FAMILY: 1,2`, product name TAER)
with its own Info.plist (`UILaunchScreen`, `BGTaskSchedulerPermittedIdentifiers`,
`UIBackgroundModes: [processing]`), the shared Icon Composer `TAER.icon`, and automatic Apple
Development signing driven by the untracked Secrets xcconfig. No team id is committed. The
Mac target stays unchanged except for explicit EvictionRunner wiring.

**Docs/process.** This spec, ADR 0004 (folder-scoped access) and ADR 0005 (best-effort
background), updated GLOSSARY (granted folder, bookmark, mobile touched), README section
"iPhone and iPad", and CI building the iOS simulator target in addition to the existing Mac
checks.

## Testing Decisions

- Reuse the three confirmed seams: SelectionPolicy, DailySchedule, EvictionRunner. Their
  existing tests stay; add a test that a candidate rejected by the validator never reaches
  the backend (already covered) and that the shared code builds for iOS.
- The iOS scanner/validator/bookmark handling is not unit-testable without iCloud and a
  user-granted folder; the on-device spike and then repeatable manual checks on iPhone/iPad
  are the evidence. Document what was run and the result.
- CI: Mac checks as before plus an iOS Simulator build (no signing, generic destination); the
  simulator cannot prove iCloud eviction, so that remains a manual device check.
- Failure cases to exercise on device: denied/unavailable folder, cloud-only file, locally
  downloaded file, alias/non-evictable file, revalidation skip while a run is active.

## Out of Scope

- Accessing the whole iCloud Drive root without user-selected folders.
- `brctl`, `/usr/bin/brctl`, or any macOS-only process control on iOS.
- A guaranteed daily 03:00 run, login items, silent background deletion, or Shortcuts
  automation created automatically.
- iPad multitasking layouts beyond a good adaptive single-window UI; Stage Manager specific
  design.
- Remote control of the Mac from the phone (separate future feature; see roadmap).
- Android, Windows, web, or App Store submission/notarization; other cloud providers.
- Reading/building any file not inside a granted folder.

## Further Notes

- The Mac app remains the primary automation: full Drive access, last-opened metadata,
  brctl, login item and catch-up. Mobile is folder-scoped and best-effort by platform
  necessity.
- On iOS, the "Keep Downloaded" pin xattr may or may not be exposed; the spike records it.
  Until verified, the mobile UI must state that pin detection is best-effort and that users
  should not rely on Keep Downloaded on iOS.
- The user may later ask for a remote companion (status/trigger Mac from iPhone/iPad). That
  is a separate spec and needs CloudKit or LAN; not part of v1.
