# ADR 0003 — Unsandboxed, hardened runtime, iCloud Drive access by TCC

**Status:** accepted (2026-12-15)
**Supersedes:** the first draft of this ADR, which assumed Full Disk Access was required.

## Context

TAER reads and evicts files under `~/Library/Mobile Documents/com~apple~CloudDocs`, launches
`/usr/bin/brctl`, and writes its own log/settings. iCloud Drive is protected by TCC
(`kTCCServiceFileProviderDomain`). On macOS 27.2 an interactive app that reads the iCloud Drive
root receives the standard prompt:

> "TAER.app" wants to access files managed by "iCloud Drive". [Don't Allow] [Allow]

The earlier LaunchAgent prototype could not show that prompt and failed with `EPERM` until it
was granted Full Disk Access. That was a property of a launchd child, not a requirement for
an interactive app. Full Disk Access also grants the access, but is a much broader permission.

The app is distributed outside the Mac App Store. Sandboxing a utility that must enumerate
iCloud Drive and exec a system tool adds entitlement friction without a product benefit.

## Decision

- App Sandbox **off**; hardened runtime **on**; no special entitlements in v1.
- The required permission is **iCloud Drive access**, granted through macOS's standard consent
  prompt when TAER first reads the iCloud Drive root. The setup window explains the prompt,
  can trigger it, and links to System Settings → Privacy & Security → Files & Folders for
  changing a denial.
- Full Disk Access is not requested in v1. It remains a manual, broader fallback if a future
  macOS makes the scoped permission unavailable.
- The app never tries to bypass TCC or pre-approve itself; it re-checks readiness periodically
  and resumes automatically once access is granted.
- `brctl` runs as a child of TAER and inherits the app's TCC context.

## Consequences

- The first run (normally the first launch after install) shows one macOS prompt. The user
  clicks **Allow**; that is the whole permission step. If they click Don't Allow, they must
  turn on iCloud Drive for TAER under Files & Folders before a run can start.
- The grant is tied to the app's signature. Ad-hoc rebuilds change it and cause a fresh
  prompt; a Developer ID signature keeps it stable across local rebuilds. A different
  machine or a distributed copy needs its own grant.
- A login-item launch is still an interactive GUI launch, so the prompt can appear at login
  on first use; the setup window and menu-bar warning explain it.
- App Store review is out of scope; a sandboxed variant would need a different eviction
  strategy and probably a helper.

## Alternatives considered

- **Full Disk Access:** works and is what the launchd prototype needed, but it is broader than
  the task and harder to justify in onboarding. Rejected as the primary ask.
- **Bundled LaunchAgent helper:** cannot show the consent prompt; the prototype needed FDA
  for that reason. Rejected.
- **Sandboxed app:** would need file-picker grants or a helper for the whole iCloud Drive root;
  not worth it for a personal utility.
