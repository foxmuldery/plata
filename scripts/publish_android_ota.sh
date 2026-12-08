#!/usr/bin/env bash
set -euo pipefail

# Hardened Ag47 Android OTA build & GitHub Releases publisher (Full APK + Byte-Exact Incremental Delta Patches).
#
# Production Release Mode (default):
#   AG47_KEYSTORE_PATH=... AG47_KEYSTORE_PASSWORD=... AG47_KEY_ALIAS=... AG47_KEY_PASSWORD=... \
#   AG47_EXPECTED_CERT_SHA256=... AG47_MANIFEST_SIGNING_KEY_PEM=... \
#     bash scripts/publish_android_ota.sh "<release_notes>"
#   - Requires clean git working tree (binds tag to exact audited git commit)
#   - Requires production keystore, expected signing cert SHA-256, and ECDSA P-256 manifest signing key
#   - Refuses to overwrite ANY existing production release tag (strictly immutable releases)
#   - Stages APK + deltas + manifest + manifest.sig in a draft release, verifies every staged asset size/SHA-256,
#     and ONLY then promotes draft -> published latest
#
# Isolated Debug Beta Mode (legacy debug-signed internal testers ONLY):
#   bash scripts/publish_android_ota.sh --allow-debug-beta "<release_notes>"
#   - Uses completely isolated tag `android-beta-v<ver>-b<code>`, prerelease (`--prerelease --latest=false`),
#     and manifest `plata-android-beta-latest.json` — NEVER touches production `plata-android-latest.json` or GitHub `latest`!

ALLOW_DEBUG_BETA=false
NOTES=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --allow-debug-beta)
      ALLOW_DEBUG_BETA=true
      shift
      ;;
    -h|--help)
      sed -n '4,22p' "$0"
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

cd "$ROOT_DIR"
GIT_COMMIT="$(git rev-parse HEAD)"

VER_NAME="$(grep 'versionName = ' "$ANDROID_DIR/app/build.gradle.kts" | sed -E 's/.*"([^"]+)".*/\1/')"
VER_CODE="$(grep 'versionCode = ' "$ANDROID_DIR/app/build.gradle.kts" | sed -E 's/[^0-9]*([0-9]+).*/\1/')"

if [[ "$ALLOW_DEBUG_BETA" == "true" ]]; then
  IS_PRODUCTION=false
  TAG="android-beta-v${VER_NAME}-b${VER_CODE}"
  APK_NAME="Ag47-Android-beta-v${VER_NAME}-Build${VER_CODE}.apk"
  MANIFEST_NAME="plata-android-beta-latest.json"
  BUILD_TASK="assembleDirectDebug"
  BUILT_APK="$ANDROID_DIR/app/build/outputs/apk/direct/debug/app-direct-debug.apk"
  echo "==> Mode: ISOLATED DEBUG BETA (tag=${TAG}, prerelease, NEVER touches production latest)"
else
  IS_PRODUCTION=true
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "ERROR: Production release requires a 100% clean git working tree! Commit or stash changes first." >&2
    exit 1
  fi
  for req_var in AG47_KEYSTORE_PATH AG47_KEYSTORE_PASSWORD AG47_KEY_ALIAS AG47_KEY_PASSWORD AG47_EXPECTED_CERT_SHA256 AG47_MANIFEST_SIGNING_KEY_PEM; do
    if [[ -z "${!req_var:-}" ]]; then
      echo "ERROR: Production release requires environment variable ${req_var} to be set." >&2
      exit 1
    fi
  done
  if [[ ! -f "$AG47_KEYSTORE_PATH" ]]; then
    echo "ERROR: AG47_KEYSTORE_PATH does not exist: $AG47_KEYSTORE_PATH" >&2
    exit 1
  fi
  if [[ ! -f "$AG47_MANIFEST_SIGNING_KEY_PEM" ]]; then
    echo "ERROR: AG47_MANIFEST_SIGNING_KEY_PEM does not exist: $AG47_MANIFEST_SIGNING_KEY_PEM" >&2
    exit 1
  fi
  TAG="android-v${VER_NAME}-b${VER_CODE}"
  APK_NAME="Ag47-Android-v${VER_NAME}-Build${VER_CODE}.apk"
  MANIFEST_NAME="plata-android-latest.json"
  BUILD_TASK="assembleDirectRelease"
  BUILT_APK="$ANDROID_DIR/app/build/outputs/apk/direct/release/app-direct-release.apk"
  echo "==> Mode: PRODUCTION SIGNED RELEASE (directRelease, commit=${GIT_COMMIT}, tag=${TAG})"
fi

APK_OUT="$ANDROID_DIR/$APK_NAME"
MANIFEST_OUT="$ANDROID_DIR/$MANIFEST_NAME"
MANIFEST_SIG_OUT="${MANIFEST_OUT}.sig"
DELTA_DIR="$ANDROID_DIR/.deltas_b${VER_CODE}"

# Strictly immutable releases: NEVER overwrite an existing release tag!
if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  echo "ERROR: GitHub release tag ${TAG} already exists! Immutable release policy forbids clobbering published tags." >&2
  echo "Bump versionCode/versionName in android/app/build.gradle.kts before publishing." >&2
  exit 1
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

if [[ "$IS_PRODUCTION" == "true" ]]; then
  if echo "$BADGING" | grep -q "application-debuggable"; then
    echo "ERROR: Production Release APK MUST NOT be application-debuggable!" >&2
    exit 1
  fi
  if echo "$SIGNER_DN" | grep -qi "CN=Android Debug"; then
    echo "ERROR: Production Release APK MUST NOT be signed with CN=Android Debug!" >&2
    exit 1
  fi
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
python3 - "$ANDROID_DIR" "$DELTA_TOOL" "$APK_OUT" "$VER_CODE" "$VER_NAME" "$RELEASED_AT" "$APK_URL" "$SHA256" "$SIZE_BYTES" "$NOTES" "$REPO" "$TAG" "$DELTA_DIR" "$MANIFEST_OUT" "$MAX_DELTA_BASES" "$CERT_SHA256" "$GIT_COMMIT" "$IS_PRODUCTION" <<'PY'
import glob, json, os, re, subprocess, sys

(
    android_dir, delta_tool, new_apk, ver_code_s, ver_name, released_at,
    apk_url, target_sha, target_size_s, notes, repo, tag, delta_dir, manifest_out, max_bases_s, cert_sha, git_commit, is_prod_s
) = sys.argv[1:]

ver_code = int(ver_code_s)
target_size = int(target_size_s)
max_bases = int(max_bases_s)
is_prod = (is_prod_s == "true")

patterns = ("Ag47-Android-v*-Build*.apk",) if is_prod else ("Ag47-Android-beta-v*-Build*.apk", "PLATA-Android-v*-Build*.apk")
prev_candidates = []
for pattern in patterns:
    for path in glob.glob(os.path.join(android_dir, pattern)):
        m = re.search(r"Build(\d+)\.apk$", os.path.basename(path))
        if not m:
            continue
        code = int(m.group(1))
        if code < ver_code:
            prev_candidates.append((code, path))

by_code = {}
for code, path in prev_candidates:
    if code not in by_code or os.path.basename(path).startswith("Ag47-"):
        by_code[code] = path

selected_bases = sorted(by_code.items(), key=lambda x: x[0], reverse=True)[:max_bases]

deltas = []
for base_code, base_path in selected_bases:
    prefix = "Ag47-Android-delta" if is_prod else "Ag47-Android-beta-delta"
    patch_name = f"{prefix}-b{base_code}-to-b{ver_code}.agdelta"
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
    "gitCommit": git_commit,
    "channel": "production" if is_prod else "beta-debug",
    "apkUrl": apk_url,
    "sha256": target_sha,
    "signerCertSha256": cert_sha.lower(),
    "sizeBytes": target_size,
    "notes": notes,
    "deltas": deltas,
}
with open(manifest_out, "w", encoding="utf-8") as f:
    json.dump(payload, f, ensure_ascii=False, indent=2, sort_keys=True)
print(json.dumps(payload, ensure_ascii=False, indent=2, sort_keys=True))
PY

rm -f "$MANIFEST_SIG_OUT"
if [[ -n "${AG47_MANIFEST_SIGNING_KEY_PEM:-}" && -f "${AG47_MANIFEST_SIGNING_KEY_PEM:-}" ]]; then
  echo "==> Signing ${MANIFEST_NAME} with ECDSA P-256..."
  openssl dgst -sha256 -sign "$AG47_MANIFEST_SIGNING_KEY_PEM" "$MANIFEST_OUT" | openssl base64 -A > "$MANIFEST_SIG_OUT"
  if [[ ! -s "$MANIFEST_SIG_OUT" ]]; then
    echo "ERROR: Manifest ECDSA signature file is empty!" >&2
    exit 1
  fi
fi

echo "==> Staging immutable release assets in DRAFT release ${TAG} (target=${GIT_COMMIT})..."
gh release create "$TAG" \
  --repo "$REPO" \
  --target "$GIT_COMMIT" \
  --draft \
  --title "Ag47 Android v${VER_NAME} (Build ${VER_CODE})" \
  --notes "$NOTES"

STAGED_FILES=("$APK_OUT")
for p in "$DELTA_DIR"/*.agdelta; do
  if [[ -f "$p" ]]; then
    STAGED_FILES+=("$p")
  fi
done
STAGED_FILES+=("$MANIFEST_OUT")
if [[ -f "$MANIFEST_SIG_OUT" ]]; then
  STAGED_FILES+=("$MANIFEST_SIG_OUT")
fi

for f in "${STAGED_FILES[@]}"; do
  gh release upload "$TAG" "$f" --repo "$REPO"
done

echo "==> Verifying EVERY staged draft asset name, byte size, and SHA-256 before promotion..."
gh release view "$TAG" --repo "$REPO" --json assets,targetCommitish > "$DELTA_DIR/staged_release.json"
python3 - "$DELTA_DIR/staged_release.json" "$GIT_COMMIT" "${STAGED_FILES[@]}" <<'PY'
import hashlib, json, os, sys

meta_path, expected_commit = sys.argv[1], sys.argv[2]
local_files = sys.argv[3:]
meta = json.load(open(meta_path, "r", encoding="utf-8"))
remote_by_name = {a["name"]: a for a in meta.get("assets", [])}

for path in local_files:
    name = os.path.basename(path)
    if name not in remote_by_name:
        raise SystemExit(f"ERROR: Staged asset missing on GitHub draft release: {name}")
    r = remote_by_name[name]
    local_size = os.path.getsize(path)
    if int(r.get("size", -1)) != local_size:
        raise SystemExit(f"ERROR: Asset size mismatch for {name}: local={local_size}, remote={r.get('size')}")
    digest = r.get("digest") or ""
    if digest.startswith("sha256:"):
        h = hashlib.sha256(open(path, "rb").read()).hexdigest()
        if digest.split(":", 1)[1].lower() != h.lower():
            raise SystemExit(f"ERROR: Asset SHA-256 mismatch for {name}: local={h}, remote={digest}")
print(f"==> Verified all {len(local_files)} staged draft assets cleanly.")
PY

if [[ "$IS_PRODUCTION" == "true" ]]; then
  echo "==> Promoting verified production release ${TAG} to LATEST..."
  gh release edit "$TAG" --repo "$REPO" --draft=false --latest --title "Ag47 Android v${VER_NAME} (Build ${VER_CODE})" --notes "$NOTES"
  echo "==> Verifying live production OTA manifest & signature URLs..."
  curl --http1.1 -fsSL "https://github.com/${REPO}/releases/latest/download/${MANIFEST_NAME}"
  echo ""
  curl --http1.1 -fsSL "https://github.com/${REPO}/releases/latest/download/${MANIFEST_NAME}.sig" >/dev/null
else
  echo "==> Publishing isolated prerelease ${TAG} (--prerelease --latest=false; production latest untouched)..."
  gh release edit "$TAG" --repo "$REPO" --draft=false --prerelease --latest=false --title "Ag47 Android Beta v${VER_NAME} (Build ${VER_CODE})" --notes "$NOTES"
fi

rm -rf "$DELTA_DIR"
echo "==> Android OTA Publish Complete: ${TAG}"
