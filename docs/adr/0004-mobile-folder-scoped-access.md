# ADR 0004 — iPhone/iPad version uses folder-scoped access, not whole iCloud Drive

**Status:** accepted (2026-12-15)
**Spike evidence (2026-12-15):** on an iPhone 15 Pro Max (iOS 27.2.1), a user-granted folder
reported `isUbiquitousItem = true`, `isUploaded = true` and a download status for two files;
`FileManager.evictUbiquitousItem` succeeded and the refreshed status was
`NSURLUbiquitousItemDownloadingStatusNotDownloaded`.

## Context

The owner wants TAER on iPhone and iPad. On iOS/iPadOS a third-party app is sandboxed:
there is no public entitlement to enumerate the iCloud Drive root or to manage Apple's
iCloud Drive FileProvider domain. The only route to iCloud Drive content outside the app's
own ubiquity container is user selection through the document picker, which returns a
security-scoped folder URL that can be persisted as a bookmark and revoked by the user.

`FileManager.evictUbiquitousItem(at:)` is public on iOS/iPadOS and removes only the local
copy. Apple DTS indicates it can be used for iCloud files, but the app still needs an
accessible URL; it cannot be applied to arbitrary iCloud Drive items. There is no
last-opened metadata for Files provider documents (no MDItem/Finder "Last opened"), and no
login item/guaranteed background run.

## Decision

- The mobile app is **folder-scoped**: the user picks one or more iCloud Drive folders with
  the system picker; TAER stores security-scoped bookmarks and only ever scans/evicts inside
  those granted roots.
- `touched` on mobile is **last modification only**. This is a documented deviation from the
  Mac (which also uses Spotlight last-opened), accepted by the owner because the data does not
  exist in the Files provider API.
- Eviction uses `FileManager.evictUbiquitousItem(at:)` through the shared backend interface;
  revalidation before each eviction re-reads the item, applies the same rules and checks the
  granted-root containment and symlink rejection.
- A physical-device spike must prove folder selection, resource values and eviction before
  the full UI is claimed to work. If eviction is not possible, stop and replan; do not ship a
  misleading button.
- The kickoff spike also showed the Files picker can return the iCloud Drive container itself
  (`com~apple~CloudDocs`). That is still a user grant; TAER treats it as one folder and does
  not present whole-Drive access as an automatic entitlement.
- No whole-Drive claim, no remote-Mac functionality in this feature. A remote companion is a
  separate future feature.

## Consequences

- The mobile version cannot be the same one-button whole-Drive tool as the Mac. Users must
  grant folders once; access can be revoked; stale bookmarks need re-picking.
- The retention rule is slightly different on mobile (modification date only); a file read
  often but not modified for 30 days can be evicted and will download again when opened.
- No data is deleted from iCloud by TAER; only the local copy is evicted. Opening a file
  downloads it again.
- The Mac app remains the primary automatic solution. Mobile is a useful companion for the
  same rules on granted folders.

## Alternatives considered

- **Whole iCloud Drive on iOS:** impossible with public APIs.
- **Remote companion only:** preserves the Mac's rules but does not run TAER on the phone.
  Owner chose the folder-scoped mobile app; remote remains a later option.
- **Own iCloud container only (no picker):** only files copied into the app would be
  manageable; not the user's iCloud Drive.
- **Jailbreak/entitlement tricks or undocumented FileProvider targeting:** rejected; not
  distributable, and against the platform security model.
