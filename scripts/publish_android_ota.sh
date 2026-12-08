#!/usr/bin/env bash
set -euo pipefail

# Hardened Ag47 Android OTA build & GitHub Releases publisher (Full APK + Byte-Exact Incremental Delta Patches).
# Usage:
#   AG47_KEYSTORE_PATH=... AG47_KEYSTORE_PASSWORD=... AG47_KEY_ALIAS=... AG47_KEY_PASSWORD=... \
#     bash scripts/publish_android_ota.sh "<release_notes>"
# Optional flags:
#   --allow-debug-beta   Explicitly allow debug-signed direct beta build (legacy debug-signed testers only; NEVER production)
#   --force-overwrite    Explicitly allow overwriting an existing GitHub release tag (default: refuse clobber)

ALLOW_DEBUG_BETA=false
FORCE_OVERWRITE=false
NOTES=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --allow-debug-beta)
      ALLOW_DEBUG_BETA=true
      shift
      ;;
    --force-overwrite)
      FORCE_OVERWRITE=true
      shift
      ;;
    -h|--help)
      sed -n '4,12p' "$0"
      exit 0
      ;;
    *)
      if [[ -z "$NOTES" ]]; then
        NOTES="$1"
      else
        NOTES="$NOTES $1"
      fi
      shift
      ;;
  esac
done

NOTES="${NOTES:-Ag47 Android 常规优化与修复}"
REPO="foxmuldery/plata"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ANDROID_DIR="$ROOT_DIR/android"
DELTA_TOOL="$ROOT_DIR/scripts/apk_delta.py"
MAX_DELTA_BASES=3

export JAVA_HOME="/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
export ANDROID_HOME="$HOME/Library/Android/sdk"
export PATH="$JAVA_HOME/bin:/opt/homebrew/bin:$PATH"

BUILD_TOOLS_DIR="$ANDROID_HOME/build-tools/35.0.0"
APKSIGNER="$BUILD_TOOLS_DIR/apksigner"
AAPT2="$BUILD_TOOLS_DIR/aapt2"
if [[ ! -x "$APKSIGNER" || ! -x "$AAPT2" ]]; then
  echo "ERROR: Missing Android build-tools 35.0.0 (apksigner/aapt2) at $BUILD_TOOLS_DIR" >&2
  exit 1
fi

VER_NAME="$(grep 'versionName = ' "$ANDROID_DIR/app/build.gradle.kts" | sed -E 's/.*"([^"]+)".*/\1/')"
VER_CODE="$(grep 'versionCode = ' "$ANDROID_DIR/app/build.gradle.kts" | sed -E 's/[^0-9]*([0-9]+).*/\1/')"
TAG="android-v${VER_NAME}-b${VER_CODE}"
APK_NAME="Ag47-Android-v${VER_NAME}-Build${VER_CODE}.apk"
APK_OUT="$ANDROID_DIR/$APK_NAME"
MANIFEST_OUT="$ANDROID_DIR/plata-android-latest.json"
DELTA_DIR="$ANDROID_DIR/.deltas_b${VER_CODE}"

HAS_RELEASE_KEYSTORE=false
if [[ -n "${AG47_KEYSTORE_PATH:-}" && -n "${AG47_KEYSTORE_PASSWORD:-}" && -n "${AG47_KEY_ALIAS:-}" && -n "${AG47_KEY_PASSWORD:-}" ]]; then
  if [[ ! -f "$AG47_KEYSTORE_PATH" ]]; then
    echo "ERROR: AG47_KEYSTORE_PATH does not exist: $AG47_KEYSTORE_PATH" >&2
    exit 1
  fi
  HAS_RELEASE_KEYSTORE=true
fi

if [[ "$HAS_RELEASE_KEYSTORE" == "true" ]]; then
  BUILD_TASK="assembleDirectRelease"
  BUILT_APK="$ANDROID_DIR/app/build/outputs/apk/direct/release/app-direct-release.apk"
  echo "==> Mode: PRODUCTION SIGNED RELEASE (directRelease)"
elif [[ "$ALLOW_DEBUG_BETA" == "true" ]]; then
  BUILD_TASK="assembleDirectDebug"
  BUILT_APK="$ANDROID_DIR/app/build/outputs/apk/direct/debug/app-direct-debug.apk"
  echo "==> WARNING: --allow-debug-beta set; building debug-signed legacy beta APK (NOT for production distribution)"
else
  echo "ERROR: Refusing to publish unsigned/debug APK!" >&2
  echo "Set AG47_KEYSTORE_PATH, AG47_KEYSTORE_PASSWORD, AG47_KEY_ALIAS, AG47_KEY_PASSWORD for production release signing," >&2
  echo "or pass --allow-debug-beta explicitly for legacy debug-signed internal testers only." >&2
  exit 1
fi

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  if [[ "$FORCE_OVERWRITE" != "true" ]]; then
    echo "ERROR: GitHub release tag ${TAG} already exists! Refusing to clobber immutable release assets." >&2
    echo "Bump versionCode/versionName, or pass --force-overwrite if explicitly intended." >&2
    exit 1
  fi
  echo "==> WARNING: --force-overwrite enabled for existing release tag ${TAG}"
fi

echo "==> Running unit tests (direct + play) and building Ag47 Android v${VER_NAME} (Build ${VER_CODE})..."
cd "$ANDROID_DIR"
"$HOME/.gradle/tools/gradle-8.7/bin/gradle" testDirectDebugUnitTest testPlayDebugUnitTest "$BUILD_TASK" --no-daemon --offline

if [[ ! -f "$BUILT_APK" ]]; then
  echo "ERROR: Built APK not found at $BUILT_APK" >&2
  exit 1
fi
cp "$BUILT_APK" "$APK_OUT"

echo "==> Running hard APK signing & manifest assertions..."
SIGN_OUT="$("$APKSIGNER" verify --verbose --print-certs "$APK_OUT")"
echo "$SIGN_OUT"
CERT_SHA256="$(echo "$SIGN_OUT" | grep -m1 'Signer #1 certificate SHA-256 digest:' | awk '{print $NF}')"
SIGNER_DN="$(echo "$SIGN_OUT" | grep -m1 'Signer #1 certificate DN:' || true)"

BADGING="$("$AAPT2" dump badging "$APK_OUT")"
PKG_NAME="$(echo "$BADGING" | grep -m1 "^package:" | sed -E "s/.*name='([^']+)'.*/\1/")"
APK_VER_CODE="$(echo "$BADGING" | grep -m1 "^package:" | sed -E "s/.*versionCode='([^']+)'.*/\1/")"

if [[ "$PKG_NAME" != "com.plata.darkroom" ]]; then
  echo "ERROR: Unexpected packageName '$PKG_NAME' (expected com.plata.darkroom)" >&2
  exit 1
fi
if [[ "$APK_VER_CODE" != "$VER_CODE" ]]; then
  echo "ERROR: APK versionCode '$APK_VER_CODE' != build.gradle.kts versionCode '$VER_CODE'" >&2
  exit 1
fi
if [[ -z "$CERT_SHA256" ]]; then
  echo "ERROR: Could not extract Signer #1 SHA-256 digest from apksigner" >&2
  exit 1
fi
if [[ "$HAS_RELEASE_KEYSTORE" == "true" ]]; then
  if echo "$BADGING" | grep -q "application-debuggable"; then
    echo "ERROR: Release APK MUST NOT be application-debuggable!" >&2
    exit 1
  fi
  if echo "$SIGNER_DN" | grep -qi "CN=Android Debug"; then
    echo "ERROR: Release APK MUST NOT be signed with CN=Android Debug!" >&2
    exit 1
  fi
fi
if [[ -n "${AG47_EXPECTED_CERT_SHA256:-}" ]]; then
  ACTUAL_CERT_LOWER="$(printf '%s' "$CERT_SHA256" | tr '[:upper:]' '[:lower:]')"
  EXPECTED_CERT_LOWER="$(printf '%s' "$AG47_EXPECTED_CERT_SHA256" | tr '[:upper:]' '[:lower:]')"
  if [[ "$ACTUAL_CERT_LOWER" != "$EXPECTED_CERT_LOWER" ]]; then
    echo "ERROR: Signing cert SHA-256 ($CERT_SHA256) != AG47_EXPECTED_CERT_SHA256 ($AG47_EXPECTED_CERT_SHA256)" >&2
    exit 1
  fi
fi
echo "==> Assertions PASSED: pkg=$PKG_NAME versionCode=$APK_VER_CODE certSha256=$CERT_SHA256"

SHA256="$(shasum -a 256 "$APK_OUT" | awk '{print $1}')"
SIZE_BYTES="$(stat -f%z "$APK_OUT")"
RELEASED_AT="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
APK_URL="https://github.com/${REPO}/releases/download/${TAG}/${APK_NAME}"

rm -rf "$DELTA_DIR"
mkdir -p "$DELTA_DIR"

echo "==> Generating byte-exact incremental delta patches (up to last ${MAX_DELTA_BASES} builds)..."
python3 - "$ANDROID_DIR" "$DELTA_TOOL" "$APK_OUT" "$VER_CODE" "$VER_NAME" "$RELEASED_AT" "$APK_URL" "$SHA256" "$SIZE_BYTES" "$NOTES" "$REPO" "$TAG" "$DELTA_DIR" "$MANIFEST_OUT" "$MAX_DELTA_BASES" "$CERT_SHA256" <<'PY'
import glob, json, os, re, subprocess, sys

(
    android_dir, delta_tool, new_apk, ver_code_s, ver_name, released_at,
    apk_url, target_sha, target_size_s, notes, repo, tag, delta_dir, manifest_out, max_bases_s, cert_sha
) = sys.argv[1:]

ver_code = int(ver_code_s)
target_size = int(target_size_s)
max_bases = int(max_bases_s)

# Discover previous local release APKs strictly older than current build (both legacy PLATA-* and new Ag47-*)
prev_candidates = []
for pattern in ("Ag47-Android-v*-Build*.apk", "PLATA-Android-v*-Build*.apk"):
    for path in glob.glob(os.path.join(android_dir, pattern)):
        m = re.search(r"Build(\d+)\.apk$", os.path.basename(path))
        if not m:
            continue
        code = int(m.group(1))
        if code < ver_code:
            prev_candidates.append((code, path))

# Deduplicate by build number, preferring Ag47-* if both exist
by_code = {}
for code, path in prev_candidates:
    if code not in by_code or os.path.basename(path).startswith("Ag47-"):
        by_code[code] = path

selected_bases = sorted(by_code.items(), key=lambda x: x[0], reverse=True)[:max_bases]

deltas = []
for base_code, base_path in selected_bases:
    patch_name = f"Ag47-Android-delta-b{base_code}-to-b{ver_code}.agdelta"
    patch_path = os.path.join(delta_dir, patch_name)
    proc = subprocess.run(
        ["python3", delta_tool, "make", base_path, new_apk, patch_path],
        check=True,
        capture_output=True,
        text=True,
    )
    stats = json.loads(proc.stdout)
    patch_size = int(stats["patchSize"])
    if patch_size >= int(target_size * 0.78):
        print(f"    [skip] b{base_code} -> b{ver_code}: patch {patch_size}B >= 78% of full APK")
        os.remove(patch_path)
        continue
    patch_url = f"https://github.com/{repo}/releases/download/{tag}/{patch_name}"
    deltas.append({
        "fromVersionCode": base_code,
        "fromSha256": stats["baseSha256"],
        "patchUrl": patch_url,
        "patchSha256": stats["patchSha256"],
        "patchSizeBytes": patch_size,
    })
    print(f"    [OK] b{base_code} -> b{ver_code}: {patch_size / (1024*1024):.2f} MB (saved {stats['savingsPct']}%, verified in {stats['elapsedSec']}s)")

payload = {
    "versionCode": ver_code,
    "versionName": ver_name,
    "releasedAt": released_at,
    "apkUrl": apk_url,
    "sha256": target_sha,
    "signerCertSha256": cert_sha,
    "sizeBytes": target_size,
    "notes": notes,
    "deltas": deltas,
}
with open(manifest_out, "w", encoding="utf-8") as f:
    json.dump(payload, f, ensure_ascii=False, indent=2)
print(json.dumps(payload, ensure_ascii=False, indent=2))
PY

echo "==> Staging immutable release assets BEFORE updating latest pointer (${TAG})..."
if ! gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release create "$TAG" \
    --repo "$REPO" \
    --draft \
    --title "Ag47 Android v${VER_NAME} (Build ${VER_CODE})" \
    --notes "$NOTES"
fi

UPLOAD_FLAG=()
if [[ "$FORCE_OVERWRITE" == "true" ]]; then
  UPLOAD_FLAG=(--clobber)
fi

gh release upload "$TAG" "$APK_OUT" --repo "$REPO" "${UPLOAD_FLAG[@]}"
for p in "$DELTA_DIR"/*.agdelta; do
  if [[ -f "$p" ]]; then
    gh release upload "$TAG" "$p" --repo "$REPO" "${UPLOAD_FLAG[@]}"
  fi
done
gh release upload "$TAG" "$MANIFEST_OUT" --repo "$REPO" "${UPLOAD_FLAG[@]}"

echo "==> Publishing staged release ${TAG} as latest..."
gh release edit "$TAG" --repo "$REPO" --draft=false --latest --title "Ag47 Android v${VER_NAME} (Build ${VER_CODE})" --notes "$NOTES"

rm -rf "$DELTA_DIR"

echo "==> Verifying live OTA manifest URL..."
curl --http1.1 -fsSL "https://github.com/${REPO}/releases/latest/download/plata-android-latest.json"
echo ""
echo "==> Android OTA Publish Complete: ${TAG}"
