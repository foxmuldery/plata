#!/usr/bin/env python3
"""
Create/refresh App Store distribution provisioning profiles for Ag47 + Ag47WidgetsExtension
via App Store Connect API, verify `group.com.plata.darkroom` entitlement is present in both,
install profiles locally, archive Release, export signed IPA, and upload to Apple ITMS.
"""

import base64
import hashlib
import json
import os
import plistlib
import shutil
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from testflight_distribute_internal import make_token, DEFAULT_KEY_ID  # noqa: E402

TEAM_ID = "4V3S2T3VFY"
DIST_CERT_ID = "UY2U9K6853"  # Apple Distribution: zhe yuan (exp 2027-11-19, unlocked private key in local Keychain)
DIST_CERT_SHA1 = "9F856427A7B75C21A39FE6C4901289A54CC2F689"
APP_GROUP = "group.com.plata.darkroom"

TARGETS = [
    {
        "bundle_id_res": "63GU9T2N9F",
        "bundle_id": "com.plata.darkroom",
        "profile_name": "Ag47 AppStore Dist",
    },
    {
        "bundle_id_res": "9RXGWVC846",
        "bundle_id": "com.plata.darkroom.widgets",
        "profile_name": "Ag47 Widgets AppStore Dist",
    },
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


def decode_profile_info(raw_bytes: bytes) -> dict:
    cms = subprocess.run(["security", "cms", "-D"], input=raw_bytes, capture_output=True, check=True)
    return plistlib.loads(cms.stdout)


def verify_bundle_has_app_groups(token: str, target: dict):
    _, caps = api(token, "GET", f"/v1/bundleIds/{target['bundle_id_res']}/bundleIdCapabilities")
    cap_types = {c["attributes"].get("capabilityType") for c in caps.get("data", [])}
    if "APP_GROUPS" not in cap_types:
        raise RuntimeError(
            f"Bundle ID '{target['bundle_id']}' is missing APP_GROUPS capability (found={sorted(t for t in cap_types if t)}). "
            "Refusing to delete existing active profile."
        )


def recreate_profile(token: str, target: dict) -> dict:
    _, existing = api(token, "GET", f"/v1/profiles?filter[name]={urllib.request.quote(target['profile_name'])}")
    raw = None
    info = None
    outdated_ids = []
    for p in existing.get("data", []):
        if p["attributes"]["name"] == target["profile_name"] and p["attributes"].get("profileState") == "ACTIVE":
            cand = base64.b64decode(p["attributes"]["profileContent"])
            cinfo = decode_profile_info(cand)
            cert_sha1s = [hashlib.sha1(c).hexdigest().upper() for c in cinfo.get("DeveloperCertificates", [])]
            if APP_GROUP in cinfo.get("Entitlements", {}).get("com.apple.security.application-groups", []) and DIST_CERT_SHA1 in cert_sha1s:
                raw, info = cand, cinfo
                print(f"Reusing active profile {p['id']} ({target['profile_name']}, UUID={info['UUID']})")
                break
            else:
                outdated_ids.append((p["id"], cert_sha1s))

    if raw is None:
        # Verify Bundle ID capability BEFORE deleting any existing active profile.
        verify_bundle_has_app_groups(token, target)
        for pid, cert_sha1s in outdated_ids:
            print(f"Deleting outdated profile {pid} ({target['profile_name']}, certs={cert_sha1s})...")
            api(token, "DELETE", f"/v1/profiles/{pid}")

    if raw is None:
        print(f"Creating IOS_APP_STORE profile '{target['profile_name']}' for {target['bundle_id']}...")
        _, created = api(
            token,
            "POST",
            "/v1/profiles",
            {
                "data": {
                    "type": "profiles",
                    "attributes": {
                        "name": target["profile_name"],
                        "profileType": "IOS_APP_STORE",
                    },
                    "relationships": {
                        "bundleId": {"data": {"type": "bundleIds", "id": target["bundle_id_res"]}},
                        "certificates": {"data": [{"type": "certificates", "id": DIST_CERT_ID}]},
                    },
                }
            },
        )
        raw = base64.b64decode(created["data"]["attributes"]["profileContent"])
        info = decode_profile_info(raw)

    uuid = info["UUID"]
    entitlements = info.get("Entitlements", {})
    groups = entitlements.get("com.apple.security.application-groups", [])
    print(f"  Verified UUID={uuid} | app-groups={groups}")
    if APP_GROUP not in groups:
        raise RuntimeError(
            f"Profile '{target['profile_name']}' ({target['bundle_id']}) is MISSING App Group '{APP_GROUP}'! "
            f"Found groups={groups}. Please check Apple Developer Portal -> Bundle ID -> App Groups -> Configure."
        )

    # Install into Xcode 16+ canonical provisioning profiles directory only (avoids migration race)
    prof_dir = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
    prof_dir.mkdir(parents=True, exist_ok=True)
    (prof_dir / f"{uuid}.mobileprovision").write_bytes(raw)
    return {"uuid": uuid, "name": target["profile_name"], "bundle_id": target["bundle_id"]}


def main():
    check_only = "--check-only" in sys.argv
    token = get_token()
    installed = {}
    for t in TARGETS:
        installed[t["bundle_id"]] = recreate_profile(token, t)

    if check_only:
        print("CHECK ONLY PASSED: Both profiles include", APP_GROUP)
        return

    # Write temporary xcconfig for manual archive signing per target via xcodebuild settings
    # Since both targets have different PROVISIONING_PROFILE_SPECIFIER, set them temporarily in project.yml?
    # Better: use an xcarchive with CODE_SIGN_STYLE=Manual is tricky when 2 targets need different profiles,
    # UNLESS we pass CODE_SIGN_IDENTITY and let project.yml temporarily specify Release profiles OR use a tiny xcconfig?
    # Actually xcodebuild archive only accepts global overrides, NOT per-target overrides on CLI!
    # Solution: temporarily patch PLATA.xcodeproj/project.pbxproj? Even cleaner: archive with signing disabled? NO!
    # Wait: Xcode DOES support per-target settings in project.yml (Release config ONLY), leaving Debug Automatic!
    # Let's verify: setting CODE_SIGN_STYLE=Manual + PROVISIONING_PROFILE_SPECIFIER per target ONLY in Release
    # keeps Debug 100% Automatic while making Release 100% deterministic with our ASC API profiles!
    proj_yml = ROOT / "project.yml"
    orig_yml = proj_yml.read_text(encoding="utf-8")

    app_prof = installed["com.plata.darkroom"]["name"]
    wid_prof = installed["com.plata.darkroom.widgets"]["name"]

    # Inject Release-only manual signing into a temporary copy? No, let's inject Release config cleanly into project.yml
    # only if not already present, or restore after upload so repo stays clean!
    app_anchor = "        INFOPLIST_KEY_UIViewControllerBasedStatusBarAppearance: NO\n"
    wid_anchor = '        LD_RUNPATH_SEARCH_PATHS: "$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks"\n'
    if orig_yml.count(app_anchor) != 1 or orig_yml.count(wid_anchor) != 1:
        raise RuntimeError(
            f"Unexpected project.yml signing anchor count: app={orig_yml.count(app_anchor)}, widget={orig_yml.count(wid_anchor)}"
        )
    patched = orig_yml.replace(
        app_anchor,
        app_anchor
        + "      configs:\n"
        + "        Release:\n"
        + "          CODE_SIGN_STYLE: Manual\n"
        + f"          CODE_SIGN_IDENTITY: \"{DIST_CERT_SHA1}\"\n"
        + f"          PROVISIONING_PROFILE_SPECIFIER: \"{app_prof}\"\n",
    ).replace(
        wid_anchor,
        wid_anchor
        + "      configs:\n"
        + "        Release:\n"
        + "          CODE_SIGN_STYLE: Manual\n"
        + f"          CODE_SIGN_IDENTITY: \"{DIST_CERT_SHA1}\"\n"
        + f"          PROVISIONING_PROFILE_SPECIFIER: \"{wid_prof}\"\n",
    )

    archive_path = Path("/tmp/PLATA_Release.xcarchive")
    export_dir = Path("/tmp/PLATA_Export")
    export_plist = Path("/tmp/PLATA_ExportManual.plist")
    if archive_path.exists():
        shutil.rmtree(archive_path)
    if export_dir.exists():
        shutil.rmtree(export_dir)

    export_plist.write_text(
        f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>destination</key>
    <string>export</string>
    <key>method</key>
    <string>app-store-connect</string>
    <key>signingStyle</key>
    <string>manual</string>
    <key>signingCertificate</key>
    <string>{DIST_CERT_SHA1}</string>
    <key>teamID</key>
    <string>{TEAM_ID}</string>
    <key>uploadSymbols</key>
    <true/>
    <key>provisioningProfiles</key>
    <dict>
        <key>com.plata.darkroom</key>
        <string>{app_prof}</string>
        <key>com.plata.darkroom.widgets</key>
        <string>{wid_prof}</string>
    </dict>
</dict>
</plist>
""",
        encoding="utf-8",
    )

    try:
        proj_yml.write_text(patched, encoding="utf-8")
        subprocess.run(["/opt/homebrew/bin/xcodegen", "generate"], cwd=ROOT, check=True)

        print("==> Archiving PLATA (Release, Manual AppStore profiles)...")
        subprocess.run(
            [
                "xcodebuild",
                "-project", "PLATA.xcodeproj",
                "-scheme", "PLATA",
                "-configuration", "Release",
                "-destination", "generic/platform=iOS",
                "-archivePath", str(archive_path),
                "archive",
            ],
            cwd=ROOT,
            check=True,
        )

        print("==> Exporting signed PLATA.ipa...")
        subprocess.run(
            [
                "xcodebuild",
                "-exportArchive",
                "-archivePath", str(archive_path),
                "-exportPath", str(export_dir),
                "-exportOptionsPlist", str(export_plist),
            ],
            cwd=ROOT,
            check=True,
        )
    finally:
        # Restore clean project.yml and regenerated xcodeproj
        proj_yml.write_text(orig_yml, encoding="utf-8")
        subprocess.run(["/opt/homebrew/bin/xcodegen", "generate"], cwd=ROOT, check=True)

    ipas = list(export_dir.glob("*.ipa"))
    if not ipas:
        raise RuntimeError(f"No .ipa found in {export_dir}")
    ipa = ipas[0]
    issuer_id = Path.home().joinpath(".appstoreconnect/issuer_id").read_text().strip()

    print(f"==> Uploading {ipa.name} ({ipa.stat().st_size // 1024} KB) to Apple ITMS...")
    env = os.environ.copy()
    env["JAVA_TOOL_OPTIONS"] = "-Djava.net.useSystemProxies=false -Dhttp.nonProxyHosts=*"
    subprocess.run(
        [
            "/Applications/Transporter.app/Contents/itms/bin/iTMSTransporter",
            "-m", "upload",
            "-assetFile", str(ipa),
            "-apiKey", DEFAULT_KEY_ID,
            "-apiIssuer", issuer_id,
            "-v", "informational",
        ],
        env=env,
        check=True,
    )
    print("==> Build upload succeeded!")


if __name__ == "__main__":
    main()
