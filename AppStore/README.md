# TAER — App Store release

**Scope: iPhone and iPad (iOS/iPadOS) only.**

The Mac app is intentionally not part of this submission. It is unsandboxed and uses the
undocumented `brctl` tool to evict whole-iCloud-Drive files, which is incompatible with Mac
App Store requirements. A Mac App Store version would need a separate sandboxed design
(folder picker, public eviction path) and is not covered here.

- Listing name: **TAER**
- Bundle ID: `is.nnv.taer` (registered as UNIVERSAL)
- First App Store version: **1.0.0** (build 1)
- Team: supplied by the untracked `Config/Secrets.xcconfig`; never commit the team id.
- Distribution profile: **TAER iOS App Store** (`IOS_APP_STORE`), bundle ID
  `is.nnv.taer`, certificate *Apple Distribution: NNV.ehf*.
  The local file installed in Xcode was issued 2026-12-28; the profile itself is not committed.
- Privacy manifest: `TAERMobile/PrivacyInfo.xcprivacy`
  (`NSPrivacyTracking=false`, no collected data; required reasons `CA92.1` for UserDefaults
  and `3B52.1` for file metadata of user-granted documents).

## What is ready in the repo

| Item | Where |
| --- | --- |
| Listing copy (en-US) | `AppStore/metadata/en-US/` |
| Privacy policy and support pages | `docs/privacy.html`, `docs/support.html` |
| Screenshots, iPhone 6.3" (1206×2622) | `docs/appstore/screenshots/iphone-6.3-main.png`, `iphone-6.3-last-run.png` |
| Screenshots, iPad 13" (2064×2752) | `docs/appstore/screenshots/ipad-13-main.png`, `ipad-13-last-run.png` |
| Export options | `AppStore/ExportOptions.plist` |
| Archive + export IPA | `AppStore/archive-ios.sh` |
| Upload IPA | `AppStore/upload.sh` |
| Push listing fields + screenshots | `AppStore/asc_release.py` |

Screenshots were rendered from the real SwiftUI app in the iPhone 17 Pro and iPad Pro 13"
simulators with a DEBUG-only in-memory snapshot dataset (`TAER_SNAPSHOT=1`). The Release build
does not contain that fixture. Logo/icon: the Icon Composer document `TAER/Resources/TAER.icon`.

The live pages are <https://nordnordvestur.com/TAER/privacy.html> and
<https://nordnordvestur.com/TAER/support.html> (GitHub Pages, source in `docs/`).

## One-time setup (completed 1 January 2027, except the owner-only fields below)

### 1. Create the app record in App Store Connect

Apple's public App Store Connect API cannot create an app record (`POST /v1/apps` is not
allowed), so this one step is done by the owner in the web UI:

1. Open <https://appstoreconnect.apple.com> → **Apps** → **+** → **New App**.
2. Platform: **iOS**.
3. Name: **TAER**.
4. Primary language: **English (U.S.)**.
5. Bundle ID: **is.nnv.taer** (it is now registered; refresh the list if needed).
6. SKU: **NNV-TAER-2601**.
7. User access: Full Access.
8. Create.

If the name “TAER” is unavailable on the store, choose a temporary store name (the bundle ID
and SKU stay the same) and update `AppStore/metadata/en-US/name.txt` and the localized name.

### 2. API credentials for the listing/screenshot script

The script reads these environment variables (never commit them):

```sh
export ASC_KEY_ID=...          # App Store Connect API key id
export ASC_ISSUER_ID=...       # issuer id for the key
# optional: export ASC_KEY_PATH=~/.appstoreconnect/private_keys/AuthKey_<id>.p8
```

`pyjwt` and `certifi` must be importable by `python3`.

### 3. Distribution profile

The profile name `TAER iOS App Store` must be installed under
`~/Library/Developer/Xcode/UserData/Provisioning Profiles/`. Create it through the App Store
Connect API (`POST /v1/profiles`, profileType `IOS_APP_STORE`, bundle ID `is.nnv.taer`,
certificate *Apple Distribution: NNV.ehf*) or through Xcode's signing UI, then download and
double-click it. The current profile expires 2027-09-02; regenerate it when it expires.

### 4. App Privacy and Age Rating (App Store Connect UI)

- **App Privacy:** “Data Not Collected”. TAER makes no network requests, collects no data,
  has no tracking, no advertising, no analytics, and no third-party SDK. The privacy manifest
  states the same. The privacy policy is `docs/privacy.html`.
- **Age Rating:** utility with no objectionable content → 4+.
- **Pricing:** Free. Choose availability/countries.
- **Categories:** Utilities (primary), Productivity (secondary); also in `AppStore/metadata/`.
- **App Review contact:** use the existing NNV contact details from the other listings.
- **Export compliance:** `ITSAppUsesNonExemptEncryption` is `false` in the app's Info.plist.

## Build, export, upload

```sh
# 1. Checks (Mac + iOS simulator)
scripts/check.sh

# 2. Archive with the "TAER iOS App Store" profile and export the IPA
AppStore/archive-ios.sh
# -> build/AppStore/TAER-1.0.0-1.xcarchive
# -> build/AppStore/export-1.0.0-1/TAER.ipa

# 3. Upload to App Store Connect (creates a TestFlight build; submit to review separately)
ASC_KEY_ID=... ASC_ISSUER_ID=... AppStore/upload.sh build/AppStore/export-1.0.0-1/TAER.ipa

# 4. Push listing copy + screenshots (after the app record exists)
ASC_KEY_ID=... ASC_ISSUER_ID=... python3 AppStore/asc_release.py metadata
ASC_KEY_ID=... ASC_ISSUER_ID=... python3 AppStore/asc_release.py screenshots --replace
ASC_KEY_ID=... ASC_ISSUER_ID=... python3 AppStore/asc_release.py status
```

`asc_release.py metadata` sets the English (U.S.) name, subtitle, privacy URL, description,
keywords, promotional text, support URL and review notes. It creates the iOS version 1.0.0 and
localization if missing. The App Privacy questionnaire, age rating, pricing, availability and
categories are answered in the App Store Connect UI. Review notes are set; review contact
fields are filled when `ASC_REVIEW_FIRST/LAST/PHONE/EMAIL` are provided.

**Current status (2027-01-01):** the App Store Connect record **TAER** (app id
`6855244980`) exists. Version **1.0.0** is `PREPARE_FOR_SUBMISSION`, with build **1**
uploaded and Apple's processing state `VALID`, attached to the version. The listing text,
review notes and NNV review contact were pushed with `asc_release.py metadata`. Both
screenshot sets are `COMPLETE`: 2 × `APP_IPHONE_61` (1206×2622) and 2 ×
`APP_IPAD_PRO_3GEN_129` (2064×2752). App Info is rated `FOUR_PLUS`, categories are
`UTILITIES` / `PRODUCTIVITY`, and copyright is `2026 NNV ehf.`.

**Still to do by the owner (not submitted for review):**

- App Privacy questionnaire → **Data Not Collected** (Apple has no public API for this).
- Price → **Free** (recommended; not set yet).
- Availability → choose territories (e.g. all countries); not set yet.
- TestFlight internal testing, then the decision to **Submit for Review**.

Release type remains `AFTER_APPROVAL`, so if submitted it would release after approval. Change
that in App Store Connect if a manual release is preferred.

In App Store Connect now:

1. Version **1.0.0** already has the processed build 1 attached.
2. Finish App Privacy, price and availability.
3. Test the build in TestFlight on the owner's iPhone/iPad.
4. **Only the owner decides when to click “Submit for Review”.** This preparation does not
   submit anything for review.

## Regenerating screenshots

The DEBUG fixture lives in `TAERMobile/MobileModel.swift`, `FolderStore.swift` and
`MobileRootView.swift` under `#if DEBUG`; the release build omits it. To refresh, build the
iOS simulator target, install it on an iPhone 17 Pro simulator (1206×2622) and an iPad Pro
13-inch simulator (2064×2752), launch with `SIMCTL_CHILD_TAER_SNAPSHOT=1` (optionally
`SIMCTL_CHILD_TAER_SNAPSHOT_FOCUS=lastRun`), capture with `xcrun simctl io … screenshot`, and
flatten alpha to RGB PNG. Keep the same filenames under `docs/appstore/screenshots/`.

## Why the phone app is not the Mac app

The mobile app is folder-scoped because iOS does not let a third-party app enumerate the whole
iCloud Drive without the user selecting it. On iOS “untouched” means last modified (no
last-opened metadata exists in the Files provider API). Background processing is best-effort.
These are stated in the listing copy, review notes, and in-app Limits section. Review notes
explain the test flow and that only public APIs are used.
