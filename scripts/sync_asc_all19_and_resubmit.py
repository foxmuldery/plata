#!/usr/bin/env python3
"""
End-to-end App Store Connect 1.0 (Build 56) Global 19-Storefront Release & Nomination Pipeline.

Safety Guarantee (Zero Downtime):
  - NEVER cancels the active 1.0 (Build 55) review submission until Build 56 is verified `VALID` in ASC!

Pipeline Steps:
  1. Verify Build 56 (`processingState == "VALID"`).
  2. Cancel active `WAITING_FOR_REVIEW` review submission so Version 1.0, AppInfo, and IAP unlock.
  3. Upgrade core 3 storefronts (`zh-Hans`, `en-US`, `de-DE`) with high-intent ASO metadata.
  4. Sync 6 high-ARPU storefronts (`ja`, `ko`, `fr-FR`, `es-ES`, `it`, `zh-Hant`) + 36 native 1320x2868 screenshots.
  5. Sync remaining 10 App-supported storefronts (`pt-BR`, `ru`, `tr`, `th`, `id`, `vi`, `nl-NL`, `pl`, `sv`, `ar-SA`).
  6. Upload 1024x1024 Promoted IAP artwork to `Ag47+` (`6845508351`).
  7. Bind Build 56 to Version 1.0 (`988f41b7-6a3a-46ba-8786-15e105e0838e`).
  8. Create & submit ONE unified Review Submission containing BOTH Version 1.0 AND IAP `6845508351`.
  9. Update & formally SUBMIT Apple Editorial Featuring Nomination (`01c01ac6-e7ae-4478-bb0e-19d08d235f33`).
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

APP_ID = "6843315705"
VERSION_ID = "988f41b7-6a3a-46ba-8786-15e105e0838e"
APP_INFO_ID = "0b04e59b-3094-44ad-9489-4642b3541436"
IAP_ID = "6845508351"
NOMINATION_ID = "01c01ac6-e7ae-4478-bb0e-19d08d235f33"
TARGET_BUILD = "56"

CORE_JSON = ROOT / "launch-kit/01_store_metadata/appstore_metadata_core4_aso_upgrade.json"
EXP6_JSON = ROOT / "launch-kit/01_store_metadata/appstore_metadata_6locales_expansion.json"
EXTRA10_JSON = ROOT / "launch-kit/01_store_metadata/appstore_metadata_10locales_extra.json"
SHOTS_ROOT = ROOT / "launch-kit/03_appstore_screenshots"
IAP_PROMO_PNG = ROOT / "launch-kit/05_asc_marketing_assets/ag47plus_iap_promotion_1024x1024.png"

SLIDE_ORDER = [
    "01_camera_hero.png",
    "02_film_cabinet.png",
    "03_optical_filters.png",
    "04_darkroom_enlarger.png",
    "05_toning_card_box.png",
    "06_print_room_mount.png",
]


def get_token() -> str:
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


def upload_binary_operations(ops: list, raw: bytes):
    for op in ops:
        chunk = raw[op["offset"] : op["offset"] + op["length"]]
        headers = {h["name"]: h["value"] for h in op["requestHeaders"]}
        req = urllib.request.Request(op["url"], data=chunk, method=op["method"], headers=headers)
        with urllib.request.urlopen(req, timeout=45) as resp:
            if resp.status not in (200, 201, 204):
                raise RuntimeError(f"Chunk upload failed: HTTP {resp.status}")


def wait_for_build_valid(token: str, build_num: str, timeout_sec: int = 900) -> str:
    deadline = time.time() + timeout_sec
    while time.time() < deadline:
        _, res = api(token, "GET", f"/v1/builds?filter[app]={APP_ID}&filter[version]={build_num}&limit=5")
        builds = res.get("data", [])
        if builds:
            b = builds[0]
            state = b["attributes"].get("processingState")
            print(f"  Build {build_num}: id={b['id']} processingState={state}")
            if state == "VALID":
                return b["id"]
            if state in ("FAILED", "INVALID"):
                raise RuntimeError(f"Build {build_num} entered terminal state: {state}")
        else:
            print(f"  Build {build_num}: not visible in ASC yet, waiting 15s...")
        time.sleep(15)
    raise RuntimeError(f"Timed out waiting for Build {build_num} to become VALID")


def cancel_active_review_submission(token: str):
    _, res = api(token, "GET", f"/v1/apps/{APP_ID}/reviewSubmissions?filter[state]=WAITING_FOR_REVIEW,IN_REVIEW")
    subs = res.get("data", [])
    if not subs:
        print("  No active WAITING_FOR_REVIEW submission found (already unlocked).")
        return
    for s in subs:
        sid = s["id"]
        print(f"  Canceling review submission {sid} (state={s['attributes'].get('state')})...")
        api(
            token,
            "PATCH",
            f"/v1/reviewSubmissions/{sid}",
            {"data": {"type": "reviewSubmissions", "id": sid, "attributes": {"canceled": True}}},
        )
    # Wait up to 60s for version to become PREPARE_FOR_SUBMISSION
    for _ in range(12):
        _, v = api(token, "GET", f"/v1/appStoreVersions/{VERSION_ID}")
        st = v["data"]["attributes"].get("appStoreState")
        print(f"  Version 1.0 appStoreState={st}")
        if st in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED"):
            return
        time.sleep(5)


def upsert_app_info_loc(token: str, existing: dict, loc: str, name: str, subtitle: str, privacy_url: str):
    if loc in existing:
        lid = existing[loc]
        api(
            token,
            "PATCH",
            f"/v1/appInfoLocalizations/{lid}",
            {
                "data": {
                    "type": "appInfoLocalizations",
                    "id": lid,
                    "attributes": {"name": name, "subtitle": subtitle, "privacyPolicyUrl": privacy_url},
                }
            },
        )
    else:
        _, created = api(
            token,
            "POST",
            "/v1/appInfoLocalizations",
            {
                "data": {
                    "type": "appInfoLocalizations",
                    "attributes": {"locale": loc, "name": name, "subtitle": subtitle, "privacyPolicyUrl": privacy_url},
                    "relationships": {"appInfo": {"data": {"type": "appInfos", "id": APP_INFO_ID}}},
                }
            },
        )
        existing[loc] = created["data"]["id"]


def upsert_version_loc(token: str, existing: dict, loc: str, attrs: dict) -> str:
    if loc not in existing:
        # Creating an appInfoLocalization often auto-creates a matching appStoreVersionLocalization in ASC
        _, v_res = api(token, "GET", f"/v1/appStoreVersions/{VERSION_ID}/appStoreVersionLocalizations?limit=50")
        for d in v_res.get("data", []):
            existing[d["attributes"]["locale"]] = d["id"]
    if loc in existing:
        lid = existing[loc]
        api(
            token,
            "PATCH",
            f"/v1/appStoreVersionLocalizations/{lid}",
            {"data": {"type": "appStoreVersionLocalizations", "id": lid, "attributes": attrs}},
        )
        return lid
    payload_attrs = {"locale": loc, **attrs}
    _, created = api(
        token,
        "POST",
        "/v1/appStoreVersionLocalizations",
        {
            "data": {
                "type": "appStoreVersionLocalizations",
                "attributes": payload_attrs,
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": VERSION_ID}}},
            }
        },
    )
    lid = created["data"]["id"]
    existing[loc] = lid
    return lid


def upsert_iap_loc(token: str, existing: dict, loc: str, name: str, desc: str):
    if loc in existing:
        lid = existing[loc]
        api(
            token,
            "PATCH",
            f"/v1/inAppPurchaseLocalizations/{lid}",
            {
                "data": {
                    "type": "inAppPurchaseLocalizations",
                    "id": lid,
                    "attributes": {"name": name, "description": desc},
                }
            },
        )
    else:
        _, created = api(
            token,
            "POST",
            "/v1/inAppPurchaseLocalizations",
            {
                "data": {
                    "type": "inAppPurchaseLocalizations",
                    "attributes": {"locale": loc, "name": name, "description": desc},
                    "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": IAP_ID}}},
                }
            },
        )
        existing[loc] = created["data"]["id"]


def sync_screenshots(token: str, ver_loc_id: str, shot_dir: Path):
    _, sets = api(token, "GET", f"/v1/appStoreVersionLocalizations/{ver_loc_id}/appScreenshotSets")
    set_id = None
    for s in sets.get("data", []):
        if s["attributes"]["screenshotDisplayType"] == "APP_IPHONE_67":
            set_id = s["id"]
            break
    if not set_id:
        _, created = api(
            token,
            "POST",
            "/v1/appScreenshotSets",
            {
                "data": {
                    "type": "appScreenshotSets",
                    "attributes": {"screenshotDisplayType": "APP_IPHONE_67"},
                    "relationships": {
                        "appStoreVersionLocalization": {
                            "data": {"type": "appStoreVersionLocalizations", "id": ver_loc_id}
                        }
                    },
                }
            },
        )
        set_id = created["data"]["id"]

    # Check if already has 6 complete screenshots with matching filenames
    _, existing_shots = api(token, "GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots")
    existing_names = [s["attributes"]["fileName"] for s in existing_shots.get("data", [])]
    if existing_names == SLIDE_ORDER:
        print(f"    Screenshots already synced (6/6) for set {set_id}, skipping re-upload.")
        return

    for s in existing_shots.get("data", []):
        api(token, "DELETE", f"/v1/appScreenshots/{s['id']}")

    for fname in SLIDE_ORDER:
        p = shot_dir / fname
        raw = p.read_bytes()
        md5 = hashlib.md5(raw).hexdigest()
        _, reserve = api(
            token,
            "POST",
            "/v1/appScreenshots",
            {
                "data": {
                    "type": "appScreenshots",
                    "attributes": {"fileSize": len(raw), "fileName": fname},
                    "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}},
                }
            },
        )
        sid = reserve["data"]["id"]
        upload_binary_operations(reserve["data"]["attributes"]["uploadOperations"], raw)
        api(
            token,
            "PATCH",
            f"/v1/appScreenshots/{sid}",
            {
                "data": {
                    "type": "appScreenshots",
                    "id": sid,
                    "attributes": {"uploaded": True, "sourceFileChecksum": md5},
                }
            },
        )
    print(f"    Uploaded 6 screenshots from {shot_dir.name} -> set {set_id}")


def upload_iap_promo_image(token: str):
    _, existing = api(token, "GET", f"/v2/inAppPurchases/{IAP_ID}/images")
    if existing.get("data"):
        print(f"  IAP promotional image already present ({existing['data'][0]['id']}), skipping.")
        return
    raw = IAP_PROMO_PNG.read_bytes()
    md5 = hashlib.md5(raw).hexdigest()
    _, reserve = api(
        token,
        "POST",
        "/v1/inAppPurchaseImages",
        {
            "data": {
                "type": "inAppPurchaseImages",
                "attributes": {"fileName": IAP_PROMO_PNG.name, "fileSize": len(raw)},
                "relationships": {"inAppPurchase": {"data": {"type": "inAppPurchases", "id": IAP_ID}}},
            }
        },
    )
    img_id = reserve["data"]["id"]
    upload_binary_operations(reserve["data"]["attributes"]["uploadOperations"], raw)
    api(
        token,
        "PATCH",
        f"/v1/inAppPurchaseImages/{img_id}",
        {
            "data": {
                "type": "inAppPurchaseImages",
                "id": img_id,
                "attributes": {"uploaded": True, "sourceFileChecksum": md5},
            }
        },
    )
    print(f"  Uploaded 1024x1024 Promoted IAP artwork -> {img_id}")


def submit_version_and_iap(token: str, build_id: str) -> str:
    print(f"  Binding Build ID {build_id} to Version 1.0 ({VERSION_ID})...")
    api(
        token,
        "PATCH",
        f"/v1/appStoreVersions/{VERSION_ID}/relationships/build",
        {"data": {"type": "builds", "id": build_id}},
    )

    print("  Creating unified Review Submission (Version 1.0 + IAP Ag47+)...")
    _, sub = api(
        token,
        "POST",
        "/v1/reviewSubmissions",
        {
            "data": {
                "type": "reviewSubmissions",
                "attributes": {"platform": "IOS"},
                "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}},
            }
        },
    )
    sub_id = sub["data"]["id"]

    api(
        token,
        "POST",
        "/v1/reviewSubmissionItems",
        {
            "data": {
                "type": "reviewSubmissionItems",
                "relationships": {
                    "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub_id}},
                    "appStoreVersion": {"data": {"type": "appStoreVersions", "id": VERSION_ID}},
                },
            }
        },
    )
    _, iap_vers = api(token, "GET", f"/v2/inAppPurchases/{IAP_ID}/versions")
    iap_ver_id = iap_vers["data"][0]["id"]
    api(
        token,
        "POST",
        "/v1/reviewSubmissionItems",
        {
            "data": {
                "type": "reviewSubmissionItems",
                "relationships": {
                    "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub_id}},
                    "inAppPurchaseVersion": {"data": {"type": "inAppPurchaseVersions", "id": iap_ver_id}},
                },
            }
        },
    )

    api(
        token,
        "PATCH",
        f"/v1/reviewSubmissions/{sub_id}",
        {"data": {"type": "reviewSubmissions", "id": sub_id, "attributes": {"submitted": True}}},
    )
    print(f"  Submitted unified Review Submission: {sub_id}")
    return sub_id


def submit_featuring_nomination(token: str):
    desc = (
        "Ag47 is a 100% offline monochrome silver-gelatin camera, mechanical darkroom, and museum print room "
        "built in Metal and SwiftUI. Instead of desaturation presets, Ag47 computes 81-wavelength (380-780 nm) "
        "spectral integration with 8 emulsions (including 720nm infrared), 6 optical glass filters, and 5-octave "
        "fractal silver grain—with zero AI over-sharpening. Photographers retain lossless color negatives for "
        "non-destructive darkroom reprinting, save up to 10 toning cards pinned to R1-R3 quick slots, share "
        "offline QR recipes, and mount prints in 7 museum frames. Launch 1.0 deeply integrates iOS hardware and "
        "system surfaces: pure museum Gallery Print Frame widgets (7 mounts, iOS 18 Tinted/Clear glass ready), "
        "a red-safelight StandBy darkroom clock, iOS 18 Control Center & Action Button triggers, Camera Control "
        "hardware dialing, and 19 native localized storefronts. One-time Ag47+ lifetime purchase, zero subscriptions."
    )
    assert len(desc) <= 1000, f"Nomination description too long: {len(desc)}"
    _, res = api(
        token,
        "PATCH",
        f"/v1/nominations/{NOMINATION_ID}",
        {
            "data": {
                "type": "nominations",
                "id": NOMINATION_ID,
                "attributes": {
                    "name": "Ag47 1.0 Launch: 81λ Silver Camera, Darkroom & Widgets",
                    "description": desc,
                    "submitted": True,
                },
            }
        },
    )
    print(f"  Featuring Nomination {NOMINATION_ID} -> state={res['data']['attributes'].get('state')}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--wait-timeout", type=int, default=900)
    parser.add_argument("--skip-nomination", action="store_true")
    args = parser.parse_args()

    token = get_token()

    print(f"==> Step 1: Verify Build {TARGET_BUILD} is VALID in ASC...")
    build_id = wait_for_build_valid(token, TARGET_BUILD, timeout_sec=args.wait_timeout)

    print("==> Step 2: Cancel old review submission so 1.0 + IAP unlock...")
    cancel_active_review_submission(token)

    # Refresh existing localization maps
    _, ai_res = api(token, "GET", f"/v1/appInfos/{APP_INFO_ID}/appInfoLocalizations?limit=50")
    ai_map = {d["attributes"]["locale"]: d["id"] for d in ai_res.get("data", [])}

    _, v_res = api(token, "GET", f"/v1/appStoreVersions/{VERSION_ID}/appStoreVersionLocalizations?limit=50")
    v_map = {d["attributes"]["locale"]: d["id"] for d in v_res.get("data", [])}

    _, iap_res = api(token, "GET", f"/v2/inAppPurchases/{IAP_ID}/inAppPurchaseLocalizations?limit=50")
    iap_map = {d["attributes"]["locale"]: d["id"] for d in iap_res.get("data", [])}

    core = json.loads(CORE_JSON.read_text(encoding="utf-8"))
    exp6 = json.loads(EXP6_JSON.read_text(encoding="utf-8"))
    extra10 = json.loads(EXTRA10_JSON.read_text(encoding="utf-8"))

    privacy_url = exp6["privacyPolicyUrl"]
    support_url = exp6["supportUrl"]
    marketing_url = exp6["marketingUrl"]

    print("==> Step 3: Upgrade core 3 storefronts (zh-Hans, en-US, de-DE) ASO metadata...")
    for item in core["locales"]:
        loc = item["ascLocale"]
        if loc == "ja":
            continue  # handled in Step 4 with full description + screenshots
        upsert_app_info_loc(token, ai_map, loc, item["appName"], item["subtitle"], privacy_url)
        upsert_version_loc(
            token,
            v_map,
            loc,
            {"keywords": item["keywords"], "promotionalText": item["promotionalText"]},
        )
        upsert_iap_loc(token, iap_map, loc, item["iapName"], item["iapDescription"])
        print(f"  Upgraded core storefront: {loc}")

    print("==> Step 4: Sync 6 high-ARPU storefronts + 36 native localized screenshots...")
    for item in exp6["locales"]:
        loc = item["ascLocale"]
        upsert_app_info_loc(token, ai_map, loc, item["appName"], item["subtitle"], privacy_url)
        vlid = upsert_version_loc(
            token,
            v_map,
            loc,
            {
                "description": item["description"],
                "keywords": item["keywords"],
                "promotionalText": item["promotionalText"],
                "supportUrl": support_url,
                "marketingUrl": marketing_url,
            },
        )
        upsert_iap_loc(token, iap_map, loc, item["iapName"], item["iapDescription"])
        sync_screenshots(token, vlid, SHOTS_ROOT / item["dirName"])
        print(f"  Synced high-ARPU storefront + 6 native screenshots: {loc}")

    print("==> Step 5: Sync remaining 10 App-supported storefronts...")
    for item in extra10["locales"]:
        loc = item["ascLocale"]
        upsert_app_info_loc(token, ai_map, loc, item["appName"], item["subtitle"], privacy_url)
        upsert_version_loc(
            token,
            v_map,
            loc,
            {
                "description": item["description"],
                "keywords": item["keywords"],
                "promotionalText": item["promotionalText"],
                "supportUrl": support_url,
                "marketingUrl": marketing_url,
            },
        )
        upsert_iap_loc(token, iap_map, loc, item["iapName"], item["iapDescription"])
        print(f"  Synced extra storefront: {loc}")

    print("==> Step 6: Upload 1024x1024 Promoted IAP artwork...")
    upload_iap_promo_image(token)

    print("==> Step 7 & 8: Bind Build 56 and submit Version 1.0 + IAP together...")
    sub_id = submit_version_and_iap(token, build_id)

    if not args.skip_nomination:
        print("==> Step 9: Update & SUBMIT Apple Editorial Featuring Nomination...")
        submit_featuring_nomination(token)

    # Final verification
    _, v_chk = api(token, "GET", f"/v1/appStoreVersions/{VERSION_ID}")
    _, iap_chk = api(token, "GET", f"/v2/inAppPurchases/{IAP_ID}")
    _, vlocs_chk = api(token, "GET", f"/v1/appStoreVersions/{VERSION_ID}/appStoreVersionLocalizations?limit=50")
    _, iaplocs_chk = api(token, "GET", f"/v2/inAppPurchases/{IAP_ID}/inAppPurchaseLocalizations?limit=50")
    print("\n=== FINAL VERIFICATION ===")
    print(f"  Version 1.0 state     : {v_chk['data']['attributes'].get('appStoreState')}")
    print(f"  IAP 6845508351 state  : {iap_chk['data']['attributes'].get('state')}")
    print(f"  Review Submission ID  : {sub_id}")
    print(f"  Version Locales Count : {len(vlocs_chk.get('data', []))}")
    print(f"  IAP Locales Count     : {len(iaplocs_chk.get('data', []))}")


if __name__ == "__main__":
    main()
