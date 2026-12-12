#!/usr/bin/env python3
"""Ag47 App Store release helper.

Default mode is a local plan with no credentials, network, or mutations.
Supply --execute --build N to sync and submit the matching iOS version.
Canceling a review is a separate command with an explicit submission ID.
"""
import re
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

APP_ID = "6843315705"
VERSION_ID = "988f41b7-6a3a-46ba-8786-15e105e0838e"
APP_INFO_ID = "0b04e59b-3094-44ad-9489-4642b3541436"
IAP_ID = "6845508351"
NOMINATION_ID = "01c01ac6-e7ae-4478-bb0e-19d08d235f33"
def project_value(name):
    match = re.search(r"^\s*" + name + r':\s*"?([0-9.]+)"?\s*$', (ROOT / "project.yml").read_text(), re.M)
    if not match:
        raise RuntimeError(f"Cannot read {name} from project.yml")
    return match.group(1)


TARGET_BUILD = project_value("CURRENT_PROJECT_VERSION")
TARGET_VERSION = project_value("MARKETING_VERSION")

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
    from testflight_distribute_internal import make_token, DEFAULT_KEY_ID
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
        if len(builds) > 1:
            raise RuntimeError("Ambiguous build selection")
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


def review_state(token):
    _, res = api(token, "GET", f"/v1/apps/{APP_ID}/reviewSubmissions?filter[state]=WAITING_FOR_REVIEW,IN_REVIEW")
    if res.get("links", {}).get("next"):
        raise RuntimeError("Incomplete review list")
    return res["data"]


def version_state(token):
    _, res = api(token, "GET", f"/v1/appStoreVersions/{VERSION_ID}?include=app")
    item = res["data"]
    attrs = item["attributes"]
    if (item["relationships"]["app"]["data"]["id"] != APP_ID or attrs["platform"] != "IOS"
            or attrs["versionString"] != TARGET_VERSION):
        raise RuntimeError("Unexpected application, platform or version")
    return attrs["appStoreState"]


def cancel_active_review_submission(token, submission_id):
    active = review_state(token)
    if not submission_id or len(active) != 1 or active[0]["id"] != submission_id:
        raise RuntimeError("Expected a single matching submission")
    version_state(token)
    _, items = api(token, "GET", f"/v1/reviewSubmissions/{submission_id}/items?include=appStoreVersion,inAppPurchaseVersion")
    contents = items.get("included", [])
    versions = [item["id"] for item in contents if item["type"] == "appStoreVersions"]
    purchases = [item["id"] for item in contents if item["type"] == "inAppPurchaseVersions"]
    if (items.get("links", {}).get("next") or versions != [VERSION_ID] or len(purchases) > 1
            or len(items.get("data", [])) != 1 + len(purchases) or len(contents) != 1 + len(purchases)):
        raise RuntimeError("Review does not uniquely match the target version")
    if purchases:
        _, valid = api(token, "GET", f"/v2/inAppPurchases/{IAP_ID}/versions")
        if purchases[0] not in {row["id"] for row in valid["data"]}:
            raise RuntimeError("Review includes a different in-app purchase")
    api(token, "PATCH", f"/v1/reviewSubmissions/{submission_id}",
        {"data": {"type": "reviewSubmissions", "id": submission_id, "attributes": {"canceled": True}}})
    for _ in range(12):
        if version_state(token) in {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED"}:
            return
        time.sleep(5)
    raise TimeoutError("Cancellation not confirmed. No follow-up action taken.")


def preflight():
    core, expansion, extra = [json.loads(p.read_text(encoding="utf-8")) for p in (CORE_JSON, EXP6_JSON, EXTRA10_JSON)]
    for key in ("privacyPolicyUrl", "supportUrl", "marketingUrl"):
        if not expansion[key].strip():
            raise ValueError(key)
    assets = [IAP_PROMO_PNG]
    locales = set()
    for group in (core, expansion, extra):
        for item in group["locales"]:
            loc = item["ascLocale"]
            if group is core and loc == "ja":
                continue
            if loc in locales or not loc:
                raise ValueError(f"Duplicate or empty locale: {loc}")
            locales.add(loc)
            required = ["appName", "subtitle", "keywords", "promotionalText", "iapName", "iapDescription"]
            if group is not core:
                required.append("description")
            if any(not isinstance(item[k], str) for k in required):
                raise ValueError(f"Invalid metadata for {loc}")
            if group is expansion:
                assets.extend(SHOTS_ROOT / item["dirName"] / name for name in SLIDE_ORDER)
    if len(locales) != 19:
        raise ValueError("Expected all 19 storefronts")
    for path in assets:
        with path.open("rb") as image:
            if image.read(8) != bytes.fromhex("89504e470d0a1a0a") or path.stat().st_size < 33:
                raise ValueError(f"Missing or invalid PNG: {path.name}")
    return core, expansion, extra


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
    print(f"  Binding Build ID {build_id} to Version {TARGET_VERSION} ({VERSION_ID})...")
    api(
        token,
        "PATCH",
        f"/v1/appStoreVersions/{VERSION_ID}/relationships/build",
        {"data": {"type": "builds", "id": build_id}},
    )

    print(f"  Creating review submission for {TARGET_VERSION} and Ag47+...")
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
    parser.add_argument("--execute", action="store_true", help="Enable the explicitly selected remote operation")
    parser.add_argument("--build", help="Must match the project build for remote operations")
    parser.add_argument("--cancel-submission", metavar="ID", help="Cancel this review only, then exit")
    args = parser.parse_args()
    print(f"Ag47 iOS {TARGET_VERSION} ({TARGET_BUILD})", "cancel only" if args.cancel_submission else "metadata and submission")
    if not args.execute:
        print("Local plan only. No network or changes.")
        return
    if args.build != TARGET_BUILD:
        parser.error("An explicit, matching --build is required")
    if args.cancel_submission:
        cancel_active_review_submission(get_token(), args.cancel_submission)
        return
    core, exp6, extra10 = preflight()
    token = get_token()
    build_id = wait_for_build_valid(token, TARGET_BUILD, timeout_sec=args.wait_timeout)
    _, train = api(token, "GET", f"/v1/builds/{build_id}/preReleaseVersion")
    attrs = train["data"]["attributes"]
    if attrs["version"] != TARGET_VERSION or attrs["platform"] != "IOS":
        raise RuntimeError("Build is not for the expected release train")
    if review_state(token) or version_state(token) not in {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"}:
        raise RuntimeError("Review in progress or version not editable. Nothing was changed.")

    # Refresh existing localization maps
    _, ai_res = api(token, "GET", f"/v1/appInfos/{APP_INFO_ID}/appInfoLocalizations?limit=50")
    ai_map = {d["attributes"]["locale"]: d["id"] for d in ai_res.get("data", [])}

    _, v_res = api(token, "GET", f"/v1/appStoreVersions/{VERSION_ID}/appStoreVersionLocalizations?limit=50")
    v_map = {d["attributes"]["locale"]: d["id"] for d in v_res.get("data", [])}

    _, iap_res = api(token, "GET", f"/v2/inAppPurchases/{IAP_ID}/inAppPurchaseLocalizations?limit=50")
    iap_map = {d["attributes"]["locale"]: d["id"] for d in iap_res.get("data", [])}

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

    print(f"==> Bind Build {TARGET_BUILD} and submit Version {TARGET_VERSION} + IAP")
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
