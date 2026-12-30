#!/usr/bin/env python3
"""Push TAER's App Store listing through the App Store Connect API.

Requirements:
  pip install pyjwt certifi

Credentials (never commit them):
  export ASC_KEY_ID=...        # App Store Connect API key id
  export ASC_ISSUER_ID=...     # issuer id for the same key
  # optional: ASC_KEY_PATH=~/.appstoreconnect/private_keys/AuthKey_<id>.p8

Usage:
  python3 AppStore/asc_release.py status
  python3 AppStore/asc_release.py metadata
  python3 AppStore/asc_release.py screenshots
  python3 AppStore/asc_release.py all

The app record for is.nnv.taer must already exist in App Store Connect; Apple's
public API does not allow creating the app record itself.
"""

from __future__ import annotations

import hashlib
import json
import os
import ssl
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

import certifi
import jwt

ROOT = Path(__file__).resolve().parent.parent
META = ROOT / "AppStore" / "metadata" / "en-US"
SCREENSHOTS = ROOT / "docs" / "appstore" / "screenshots"
BUNDLE_ID = "is.nnv.taer"
LOCALE = "en-US"
VERSION = os.environ.get("ASC_VERSION", "1.0.0")

KEY_ID = os.environ.get("ASC_KEY_ID")
ISSUER_ID = os.environ.get("ASC_ISSUER_ID")
KEY_PATH = Path(
    os.environ.get(
        "ASC_KEY_PATH",
        str(Path.home() / ".appstoreconnect" / "private_keys" / f"AuthKey_{KEY_ID}.p8"),
    )
).expanduser()


def fail(message: str) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(1)


def check_credentials() -> None:
    if not KEY_ID or not ISSUER_ID:
        fail("Set ASC_KEY_ID and ASC_ISSUER_ID (see AppStore/README.md).")
    if not KEY_PATH.is_file():
        fail(f"App Store Connect API key not found at {KEY_PATH}")


def token() -> str:
    key = KEY_PATH.read_text(encoding="utf-8")
    now = int(time.time())
    return jwt.encode(
        {"iss": ISSUER_ID, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
        key,
        algorithm="ES256",
        headers={"kid": KEY_ID, "typ": "JWT"},
    )


def api(method: str, path: str, body=None, params=None):
    url = "https://api.appstoreconnect.apple.com" + path
    if params:
        url += "?" + urllib.parse.urlencode(params, doseq=True)
    data = json.dumps(body).encode("utf-8") if body is not None else None
    request = urllib.request.Request(
        url,
        data=data,
        method=method,
        headers={
            "Authorization": "Bearer " + token(),
            "Content-Type": "application/json",
        },
    )
    context = ssl.create_default_context(cafile=certifi.where())
    try:
        with urllib.request.urlopen(request, context=context) as response:
            return response.status, json.loads(response.read() or b"{}")
    except urllib.error.HTTPError as error:
        return error.code, json.loads(error.read() or b"{}")


def call(method: str, path: str, body=None, params=None):
    status, payload = api(method, path, body, params)
    if status >= 300:
        detail = json.dumps(payload.get("errors", payload), ensure_ascii=False)
        fail(f"{method} {path} -> HTTP {status}: {detail}")
    return payload


def read_meta(name: str) -> str:
    return (META / f"{name}.txt").read_text(encoding="utf-8").strip()


def find_app() -> dict:
    payload = call(
        "GET",
        "/v1/apps",
        params={"filter[bundleId]": BUNDLE_ID, "fields[apps]": "name,bundleId,sku,primaryLocale"},
    )
    if not payload.get("data"):
        fail(
            "No App Store Connect app record for is.nnv.taer.\n"
            "Create it in App Store Connect (Apps → + → New App): platform iOS, "
            "bundle ID is.nnv.taer, name TAER, SKU NNV-TAER-2601, English (U.S.)."
        )
    return payload["data"][0]


def app_info(app_id: str) -> dict:
    payload = call("GET", f"/v1/apps/{app_id}/appInfos", params={"limit": "10"})
    infos = payload.get("data", [])
    if not infos:
        fail("No app info found for the app record.")
    editable = [i for i in infos if i["attributes"].get("state") == "PREPARE_FOR_SUBMISSION"]
    return (editable or infos)[0]


def ensure_version(app_id: str) -> str:
    payload = call(
        "GET",
        f"/v1/apps/{app_id}/appStoreVersions",
        params={"filter[platform]": "IOS", "limit": "50"},
    )
    for version in payload.get("data", []):
        if version["attributes"].get("versionString") == VERSION:
            return version["id"]
    created = call(
        "POST",
        "/v1/appStoreVersions",
        {
            "data": {
                "type": "appStoreVersions",
                "attributes": {"platform": "IOS", "versionString": VERSION},
                "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
            }
        },
    )
    return created["data"]["id"]


def ensure_version_localization(version_id: str) -> str:
    payload = call(
        "GET",
        f"/v1/appStoreVersions/{version_id}/appStoreVersionLocalizations",
        params={"limit": "50"},
    )
    loc_id = None
    for loc in payload.get("data", []):
        if loc["attributes"].get("locale") == LOCALE:
            loc_id = loc["id"]
    if loc_id is None:
        created = call(
            "POST",
            "/v1/appStoreVersionLocalizations",
            {
                "data": {
                    "type": "appStoreVersionLocalizations",
                    "attributes": {"locale": LOCALE},
                    "relationships": {
                        "appStoreVersion": {
                            "data": {"type": "appStoreVersions", "id": version_id}
                        }
                    },
                }
            },
        )
        loc_id = created["data"]["id"]
    call(
        "PATCH",
        f"/v1/appStoreVersionLocalizations/{loc_id}",
        {
            "data": {
                "type": "appStoreVersionLocalizations",
                "id": loc_id,
                "attributes": {
                    "description": read_meta("description"),
                    "keywords": read_meta("keywords"),
                    "promotionalText": read_meta("promotional_text"),
                    "supportUrl": read_meta("support_url"),
                },
            }
        },
    )
    return loc_id


def ensure_app_info_localization(info_id: str) -> None:
    payload = call(
        "GET",
        f"/v1/appInfos/{info_id}/appInfoLocalizations",
        params={"limit": "50"},
    )
    loc_id = None
    for loc in payload.get("data", []):
        if loc["attributes"].get("locale") == LOCALE:
            loc_id = loc["id"]
    attributes = {
        "name": read_meta("name"),
        "subtitle": read_meta("subtitle"),
        "privacyPolicyUrl": read_meta("privacy_url"),
    }
    if loc_id is None:
        created = call(
            "POST",
            "/v1/appInfoLocalizations",
            {
                "data": {
                    "type": "appInfoLocalizations",
                    "attributes": {"locale": LOCALE, **attributes},
                    "relationships": {
                        "appInfo": {"data": {"type": "appInfos", "id": info_id}}
                    },
                }
            },
        )
        loc_id = created["data"]["id"]
    call(
        "PATCH",
        f"/v1/appInfoLocalizations/{loc_id}",
        {
            "data": {
                "type": "appInfoLocalizations",
                "id": loc_id,
                "attributes": attributes,
            }
        },
    )


def ensure_review_detail(version_id: str) -> None:
    payload = call(
        "GET",
        f"/v1/appStoreVersions/{version_id}/appStoreReviewDetail",
    )
    notes = read_meta("review_notes")
    detail = payload.get("data")
    if detail:
        call(
            "PATCH",
            f"/v1/appStoreReviewDetails/{detail['id']}",
            {
                "data": {
                    "type": "appStoreReviewDetails",
                    "id": detail["id"],
                    "attributes": {"notes": notes},
                }
            },
        )
        return
    contact = {
        "contactFirstName": os.environ.get("ASC_REVIEW_FIRST", ""),
        "contactLastName": os.environ.get("ASC_REVIEW_LAST", ""),
        "contactPhone": os.environ.get("ASC_REVIEW_PHONE", ""),
        "contactEmail": os.environ.get("ASC_REVIEW_EMAIL", ""),
    }
    if not all(contact.values()):
        print(
            "warning: review detail has no contact yet; set ASC_REVIEW_FIRST/"
            "LAST/PHONE/EMAIL and re-run to create it with notes."
        )
        return
    call(
        "POST",
        "/v1/appStoreReviewDetails",
        {
            "data": {
                "type": "appStoreReviewDetails",
                "attributes": {
                    **contact,
                    "demoAccountRequired": False,
                    "notes": notes,
                },
                "relationships": {
                    "appStoreVersion": {
                        "data": {"type": "appStoreVersions", "id": version_id}
                    }
                },
            }
        },
    )


def push_metadata() -> None:
    app = find_app()
    app_id = app["id"]
    info = app_info(app_id)
    version_id = ensure_version(app_id)
    loc_id = ensure_version_localization(version_id)
    ensure_app_info_localization(info["id"])
    ensure_review_detail(version_id)
    print(f"Metadata pushed for TAER {VERSION} (app {app_id}, version {version_id}, locale {LOCALE}).")


def upload_screenshot(loc_id: str, set_type: str, files: list[Path], replace: bool) -> None:
    from PIL import Image

    sets = call(
        "GET",
        f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets",
        params={"limit": "50"},
    )
    set_obj = next(
        (s for s in sets.get("data", []) if s["attributes"].get("screenshotDisplayType") == set_type),
        None,
    )
    if set_obj is None:
        set_obj = call(
            "POST",
            "/v1/appScreenshotSets",
            {
                "data": {
                    "type": "appScreenshotSets",
                    "attributes": {"screenshotDisplayType": set_type},
                    "relationships": {
                        "appStoreVersionLocalization": {
                            "data": {
                                "type": "appStoreVersionLocalizations",
                                "id": loc_id,
                            }
                        }
                    },
                }
            },
        )["data"]
    else:
        existing = call(
            "GET",
            f"/v1/appScreenshotSets/{set_obj['id']}/appScreenshots",
            params={"limit": "50"},
        )
        if existing.get("data"):
            if not replace:
                print(
                    f"{set_type}: {len(existing['data'])} screenshots already exist; skipping "
                    "(use --replace to upload the current set)."
                )
                return
            for shot in existing["data"]:
                call("DELETE", f"/v1/appScreenshots/{shot['id']}")

    for path in files:
        with Image.open(path) as image:
            width, height = image.size
            mode = image.mode
        if mode not in ("RGB", "L"):
            fail(f"{path.name} must be RGB with no alpha (got {mode}).")
        data = path.read_bytes()
        md5 = hashlib.md5(data).hexdigest()
        reserved = call(
            "POST",
            "/v1/appScreenshots",
            {
                "data": {
                    "type": "appScreenshots",
                    "attributes": {"fileName": path.name, "fileSize": len(data)},
                    "relationships": {
                        "appScreenshotSet": {
                            "data": {"type": "appScreenshotSets", "id": set_obj["id"]}
                        }
                    },
                }
            },
        )["data"]
        screenshot_id = reserved["id"]
        for operation in reserved["attributes"].get("uploadOperations", []):
            chunk = data[operation["offset"] : operation["offset"] + operation["length"]]
            request = urllib.request.Request(
                operation["url"],
                data=chunk,
                method=operation["method"],
                headers={h["name"]: h["value"] for h in operation.get("requestHeaders", [])},
            )
            with urllib.request.urlopen(request) as response:
                if response.status not in (200, 201, 204):
                    fail(f"Screenshot chunk upload failed: HTTP {response.status}")
        call(
            "PATCH",
            f"/v1/appScreenshots/{screenshot_id}",
            {
                "data": {
                    "type": "appScreenshots",
                    "id": screenshot_id,
                    "attributes": {"uploaded": True, "sourceFileChecksum": md5},
                }
            },
        )
        print(f"  uploaded {path.name} ({width}×{height}, {screenshot_id})")


def push_screenshots(replace: bool) -> None:
    app = find_app()
    version_id = ensure_version(app["id"])
    loc_id = ensure_version_localization(version_id)
    upload_screenshot(
        loc_id,
        "APP_IPHONE_61",
        [SCREENSHOTS / "iphone-6.3-main.png", SCREENSHOTS / "iphone-6.3-last-run.png"],
        replace,
    )
    upload_screenshot(
        loc_id,
        "APP_IPAD_PRO_3GEN_129",
        [SCREENSHOTS / "ipad-13-main.png", SCREENSHOTS / "ipad-13-last-run.png"],
        replace,
    )


def show_status() -> None:
    app = find_app()
    app_id = app["id"]
    print(f"app: {app_id} — {app['attributes'].get('name')} ({app['attributes'].get('bundleId')})")
    info = app_info(app_id)
    print(f"appInfo: {info['id']} — {info['attributes'].get('state')}")
    versions = call(
        "GET",
        f"/v1/apps/{app_id}/appStoreVersions",
        params={"limit": "20", "filter[platform]": "IOS"},
    )
    for version in versions.get("data", []):
        attrs = version["attributes"]
        print(f"version: {attrs.get('versionString')} — {attrs.get('appStoreState')} ({version['id']})")
    localizations = call(
        "GET",
        f"/v1/appStoreVersions/{ensure_version(app_id)}/appStoreVersionLocalizations",
    )
    print("localizations:", [l["attributes"].get("locale") for l in localizations.get("data", [])])


def main() -> None:
    check_credentials()
    command = sys.argv[1] if len(sys.argv) > 1 else "status"
    replace = "--replace" in sys.argv
    if command == "status":
        show_status()
    elif command == "metadata":
        push_metadata()
    elif command == "screenshots":
        push_screenshots(replace)
    elif command == "all":
        push_metadata()
        push_screenshots(replace)
    else:
        fail(__doc__ or "unknown command")


if __name__ == "__main__":
    main()
