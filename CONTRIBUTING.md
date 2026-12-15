# Contributing

TAER is small on purpose. Keep it that way: one menu-bar app, one pure kit, no external
packages. Read `GLOSSARY.md` and `docs/adr/` before changing behaviour.

## Develop

Requirements: macOS 14+, Xcode with Swift 6 (the project was developed with Xcode 27.2),
`brew install xcodegen`.

```sh
scripts/generate.sh        # writes TAER.xcodeproj (generated, not committed)
open TAER.xcodeproj        # or: xcodebuild -project TAER.xcodeproj -scheme TAER build
```

- App code lives in `TAER/`; it is default-MainActor (`SWIFT_DEFAULT_ACTOR_ISOLATION`).
- Pure rules, scanning, eviction and the run flow live in the `TaerKit` local package.
- `TAER/Info.plist`, `TAER.xcodeproj`, `build/` and `Config/Secrets.xcconfig` are generated or
  local; never commit them.

## Checks

```sh
scripts/check.sh            # format lint, TaerKit build/tests, app build (the CI gate)
scripts/check.sh --fast     # lint + TaerKit tests (used by the pre-commit hook)
scripts/install-hooks.sh    # installs the pre-commit hook
```

Warnings are errors in both the package and the app. Tests use Swift Testing.

The test seams, agreed with the owner, are:

1. `SelectionPolicy` — eligibility rules, `touched`, oldest-first ordering.
2. `DailySchedule` — due/next/most-recent occurrence arithmetic.
3. `EvictionRunner` — scan → rank → evict with an injected fake scanner and fake backend.

Do not "fix" a rule by changing a test fixture without changing the rule in
`SelectionPolicy`; the fixtures are the contract.

## Changing behaviour

- Write the spec change or ADR first when a decision is surprising or hard to reverse.
- Keep the oldest-first invariant: candidates are sorted by `touched`, then path, inside the
  runner as well as the scanner.
- Never evict on scan-time facts alone: every candidate goes through the validator immediately
  before the backend call; symlinks and paths outside the iCloud Drive root are refused.
- Never evict a file that is not uploaded, has a recent touch, or is pinned. Never delete
  content from iCloud; eviction only removes the local copy.
- One eviction backend per run: `brctl` when present, `FileManager` fallback otherwise. Add a
  new backend behind the protocol rather than special-casing in the UI.
- Keep UI text about permissions honest: iCloud Drive access (TCC) is the required permission;
  Full Disk Access is not requested.
- Update `GLOSSARY.md` when a domain term changes, and the spec when scope changes.

## Review style

Two axes, both expected on a behavioural change:

- **Standards:** glossary terms, concurrency cleanliness, warning-free build, no speculative
  abstractions; look for duplicated logic and repeated switches.
- **Spec/security:** compare with the spec; check file-safety rules, TCC, logging, and that no
  secrets or personal paths land in the repo.

## Commit bits

- Never break `scripts/check.sh`.
- Keep `TAER.xcodeproj` out of commits.
- Build machines may not have a Developer ID; CI uses ad-hoc signing. Do not commit
  `Config/Secrets.xcconfig`.
