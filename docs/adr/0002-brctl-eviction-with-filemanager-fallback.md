# ADR 0002 — Evict via `brctl evict`, with a FileManager fallback backend

**Status:** accepted (2026-12-15)

## Context

TAER must turn a downloaded iCloud Drive file into a cloud-only placeholder. Two mechanisms
were tried on macOS 27.2.1:

- `FileManager.evictUbiquitousItem(at:)` (and the same Foundation path from a compiled Swift
  binary) failed for every one of 1,787 attempted files with
  `NSFileProviderErrorDomain -2008` — "The file … cannot be evicted." The files were reported
  as uploaded, current and unpinned.
- `/usr/bin/brctl evict <path>` succeeded immediately (`evicted content of …`, file blocks
  became 0, Finder/NSURL reports `NSURLUbiquitousItemDownloadingStatusNotDownloaded`).

`brctl` is an Apple command-line tool in the CloudDocs/FileProvider system, not a documented
public API. Reports on the web say it has been removed or hidden in some macOS releases. That
is a platform risk TAER has to contain.

## Decision

Define an eviction backend seam:

- **Primary:** `brctl evict <path>` via `Process`, used when `/usr/bin/brctl` is executable.
- **Fallback:** `FileManager.evictUbiquitousItem(at:)`, used only when the primary executable
  is unavailable.
- The backend is chosen at run start and recorded in the Run Summary. Failures are per-file,
  counted and sampled; they never abort the run.
- The runner revalidates each candidate immediately before calling the backend (see
  GLOSSARY: revalidation), so stale scan facts never evict a file that was changed, opened or
  pinned in the meantime.
- The app is not sandboxed and does not depend on `brctl` being documented. A future
  macOS release needs only a new backend implementation, not changes to selection or UI.

## Consequences

- Eviction works on the machine we have, with verified evidence.
- The behavior depends on an unsupported executable; macOS updates can break it. The fallback
  is best-effort (it is currently rejected for iCloud Drive here) and CI cannot catch a
  removed binary, so the manual smoke test after each macOS update is mandatory.
- `brctl` runs as a child of TAER and inherits TAER's TCC context; TAER's iCloud Drive access
  grant covers the child.
- If Apple changes this again, add a new backend and a unit-tested selection rule; keep the
  two existing implementations as evidence.

## Alternatives considered

- **Only Foundation API:** clean, but currently non-evictable for iCloud Drive.
- **Only `brctl`:** matches current reality but makes a future removal fatal with no fallback.
- **Finder automation (AppleScript UI):** brittle, accessibility permissions, localizable UI
  text; rejected.
- **Turning on "Optimize Mac Storage":** no age threshold and changes a global system
  setting; rejected as the mechanism (the app must own the 30-day rule).
