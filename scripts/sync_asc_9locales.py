#!/usr/bin/env python3
"""
One-command App Store Connect 6-locale expansion sync script for Ag47 (App ID 6843315705).
Syncs `ja`, `ko`, `fr-FR`, `es-ES`, `it`, `zh-Hant`:
  1. App Info Localizations (appName, subtitle, privacyPolicyUrl)
  2. Editable App Store Version Localizations (description, keywords, promotionalText, supportUrl, marketingUrl)
  3. IAP Localizations for `com.plata.darkroom.ag47plus` (ID 6845508351)
  4. 36 Native 6.9-inch (`APP_IPHONE_67`, 1320x2868) Localized App Store Screenshots

Usage:
  python3 scripts/sync_asc_9locales.py --dry-run
  python3 scripts/sync_asc_9locales.py
"""

import argparse
import hashlib
import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from testflight_distribute_internal import make_token, DEFAULT_KEY_ID  # noqa: E402

META_JSON = ROOT / "launch-kit/01_store_metadata/appstore_metadata_6locales_expansion.json"
SHOTS_ROOT = ROOT / "launch-kit/03_appstore_screenshots"
SLIDE_ORDER = [
    "01_camera_hero.png",
    "02_film_cabinet.png",
    "03_optical_filters.png",
    "04_darkroom_enlarger.png",
    "05_toning_card_box.png",
    "06_print_room_mount.png",
]


def build_token() -> str:
    issuer_id = Path.home().joinpath(".appstoreconnect/issuer_id").read_text().strip()
    key_path = Path.home().joinpath(".appstoreconnect/private_keys/AuthKey_AX72ZJB496.p8")
    return make_token(DEFAULT_KEY_ID, issuer_id, key_path)


def api(token: str, method: str, path: str, payload=None):
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urllib.request.Request(
        f"https://api.appstoreconnect.apple.com{path}",
        data=data,
        method=method,
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            raw = resp.read().decode("utf-8")
            return resp.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"{method} {path} -> HTTP {e.code}: {e.read().decode('utf-8', 'replace')}")


def upload_screenshot(token: str, set_id: str, png_path: Path):
    raw = png_path.read_bytes()
    md5 = hashlib.md5(raw).hexdigest()
    _, reserve = api(
        token,
        "POST",
        "/v1/appScreenshots",
        {
            "data": {
                "type": "appScreenshots",
                "attributes": {"fileSize": len(raw), "fileName": png_path.name},
                "relationships": {
                    "appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}
                },
            }
        },
    )
    shot_id = reserve["data"]["id"]
    for op in reserve["data"]["attributes"]["uploadOperations"]:
        chunk = raw[op["offset"] : op["offset"] + op["length"]]
        headers = {h["name"]: h["value"] for h in op["requestHeaders"]}
        req = urllib.request.Request(op["url"], data=chunk, method=op["method"], headers=headers)
        with urllib.request.urlopen(req, timeout=30) as resp:
            if resp.status not in (200, 201, 204):
                raise RuntimeError(f"Chunk upload failed: HTTP {resp.status}")
    api(
        token,
        "PATCH",
        f"/v1/appScreenshots/{shot_id}",
        {
            "data": {
                "type": "appScreenshots",
                "id": shot_id,
                "attributes": {"uploaded": True, "sourceFileChecksum": md5},
            }
        },
    )
    return shot_id


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true", help="Validate files and ASC editability without writing")
    parser.add_argument("--skip-screenshots", action="store_true", help="Sync text metadata only")
    args = parser.parse_args()

    cfg = json.loads(META_JSON.read_text(encoding="utf-8"))
    app_id = cfg["appId"]
    iap_id = cfg["iapId"]

    # Validate local PNGs first
    missing = []
    for loc in cfg["locales"]:
        for fname in SLIDE_ORDER:
            p = SHOTS_ROOT / loc["dirName"] / fname
            if not p.exists():
                missing.append(str(p))
    if missing:
        raise SystemExit(f"Missing screenshot files:\n" + "\n".join(missing))

    token = build_token()
    _, infos = api(token, "GET", f"/v1/apps/{app_id}/appInfos?include=appInfoLocalizations")
    editable_info = next(
        (d for d in infos["data"] if d["attributes"]["state"] in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED")),
        None,
    )
    _, vers = api(token, "GET", f"/v1/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=10")
    editable_ver = next(
        (v for v in vers["data"] if v["attributes"]["appStoreState"] in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED")),
        None,
    )
    _, iap_res = api(token, "GET", f"/v2/inAppPurchases/{iap_id}?include=inAppPurchaseLocalizations")
    iap_state = iap_res["data"]["attributes"]["state"]

    print(f"Editable AppInfo : {editable_info['id'] if editable_info else 'LOCKED (review in progress)'}")
    print(f"Editable Version : {editable_ver['attributes']['versionString'] + ' (' + editable_ver['id'] + ')' if editable_ver else 'LOCKED (review in progress)'}")
    print(f"IAP {iap_id} state: {iap_state}")
    print(f"Locales prepared : {[l['ascLocale'] for l in cfg['locales']]} (36/36 screenshots verified on disk)")

    if args.dry_run:
        print("DRY-RUN COMPLETE.")
        return

    if not editable_info or not editable_ver:
        raise SystemExit(
            "App Store Connect version/appInfo is currently locked in review. "
            "Wait for Version 1.0 to clear review (or create Version 1.0.1 in PREPARE_FOR_SUBMISSION), then re-run."
        )

    # 1. Sync AppInfoLocalizations
    _, existing_info_locs = api(token, "GET", f"/v1/appInfos/{editable_info['id']}/appInfoLocalizations?limit=50")
    info_by_loc = {x["attributes"]["locale"]: x["id"] for x in existing_info_locs["data"]}
    for loc in cfg["locales"]:
        code = loc["ascLocale"]
        attrs = {
            "name": loc["appName"],
            "subtitle": loc["subtitle"],
            "privacyPolicyUrl": cfg["privacyPolicyUrl"],
        }
        if code in info_by_loc:
            api(token, "PATCH", f"/v1/appInfoLocalizations/{info_by_loc[code]}", {
                "data": {"type": "appInfoLocalizations", "id": info_by_loc[code], "attributes": attrs}
            })
        else:
            api(token, "POST", "/v1/appInfoLocalizations", {
                "data": {
                    "type": "appInfoLocalizations",
                    "attributes": {"locale": code, **attrs},
                    "relationships": {"appInfo": {"data": {"type": "appInfos", "id": editable_info["id"]}}},
                }
            })
        print(f"[AppInfo] synced {code}")

    # 2. Sync AppStoreVersionLocalizations + Screenshots
    _, existing_ver_locs = api(token, "GET", f"/v1/appStoreVersions/{editable_ver['id']}/appStoreVersionLocalizations?limit=50")
    ver_by_loc = {x["attributes"]["locale"]: x["id"] for x in existing_ver_locs["data"]}
    for loc in cfg["locales"]:
        code = loc["ascLocale"]
        attrs = {
            "description": loc["description"],
            "keywords": loc["keywords"],
            "promotionalText": loc["promotionalText"],
            "supportUrl": cfg["supportUrl"],
            "marketingUrl": cfg["marketingUrl"],
        }
        if code in ver_by_loc:
            vloc_id = ver_by_loc[code]
            api(token, "PATCH", f"/v1/appStoreVersionLocalizations/{vloc_id}", {
                "data": {"type": "appStoreVersionLocalizations", "id": vloc_id, "attributes": attrs}
            })
        else:
            _, created = api(token, "POST", "/v1/appStoreVersionLocalizations", {
                "data": {
                    "type": "appStoreVersionLocalizations",
                    "attributes": {"locale": code, **attrs},
                    "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": editable_ver["id"]}}},
                }
            })
            vloc_id = created["data"]["id"]
        print(f"[VersionLoc] synced {code} ({vloc_id})")

        if not args.skip_screenshots:
            _, sets_res = api(token, "GET", f"/v1/appStoreVersionLocalizations/{vloc_id}/appScreenshotSets?limit=20")
            s67 = next((s for s in sets_res["data"] if s["attributes"]["screenshotDisplayType"] == "APP_IPHONE_67"), None)
            if s67:
                set_id = s67["id"]
                _, old_shots = api(token, "GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots?limit=20")
                for old in old_shots["data"]:
                    api(token, "DELETE", f"/v1/appScreenshots/{old['id']}")
            else:
                _, created_set = api(token, "POST", "/v1/appScreenshotSets", {
                    "data": {
                        "type": "appScreenshotSets",
                        "attributes": {"screenshotDisplayType": "APP_IPHONE_67"},
                        "relationships": {
                            "appStoreVersionLocalization": {
                                "data": {"type": "appStoreVersionLocalizations", "id": vloc_id}
                            }
                        },
                    }
                })
                set_id = created_set["data"]["id"]
            for fname in SLIDE_ORDER:
                shot_id = upload_screenshot(token, set_id, SHOTS_ROOT / loc["dirName"] / fname)
                print(f"  [Shot {code}] uploaded {fname} -> {shot_id}")

    # 3. Sync IAP Localizations (if IAP is editable)
    if iap_state in ("READY_TO_SUBMIT", "MISSING_METADATA", "APPROVED", "DEVELOPER_ACTION_NEEDED"):
        _, existing_iap_locs = api(token, "GET", f"/v2/inAppPurchases/{iap_id}/inAppPurchaseLocalizations?limit=50")
        iap_by_loc = {x["attributes"]["locale"]: x["id"] for x in existing_iap_locs["data"]}
        for loc in cfg["locales"]:
            code = loc["ascLocale"]
            attrs = {"name": loc["iapName"], "description": loc["iapDescription"]}
            if code in iap_by_loc:
                api(token, "PATCH", f"/v1/inAppPurchaseLocalizations/{iap_by_loc[code]}", {
                    "data": {"type": "inAppPurchaseLocalizations", "id": iap_by_loc[code], "attributes": attrs}
                })
            else:
                api(token, "POST", "/v1/inAppPurchaseLocalizations", {
                    "data": {
                        "type": "inAppPurchaseLocalizations",
                        "attributes": {"locale": code, **attrs},
                        "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap_id}}},
                    }
                })
            print(f"[IAPLoc] synced {code}")
    else:
        print(f"[IAPLoc] skipped because IAP state is {iap_state}")

    print("ALL 6 LOCALES SYNCED SUCCESSFULLY.")


if __name__ == "__main__":
    main()
