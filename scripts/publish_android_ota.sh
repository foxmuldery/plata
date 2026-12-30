#!/usr/bin/env bash
set -euo pipefail

# Hardened Ag47 Android OTA build & Dual-Origin (Volcengine TOS + GitHub Releases) publisher
# (Full APK + Byte-Exact Incremental Delta Patches).
#
# Production Release Mode (default):
#   AG47_KEYSTORE_PATH=... AG47_KEYSTORE_PASSWORD=... AG47_KEY_ALIAS=... AG47_KEY_PASSWORD=... \
#   AG47_EXPECTED_CERT_SHA256=... AG47_MANIFEST_SIGNING_KEY_PEM=... AG47_OTA_PUBKEY_B64=... \
#     bash scripts/publish_android_ota.sh "<release_notes>"
#   Optional Volcengine TOS overrides (auto-enabled when ~/.ag47-release-keys/tosutil.config exists):
#     AG47_TOS_BUCKET=foxlaoy-public-ota  AG47_TOS_PREFIX=ag47/ota
#     AG47_TOS_ENDPOINT=tos-cn-beijing.volces.com  AG47_TOS_CONFIG=~/.ag47-release-keys/tosutil.config
#     AG47_TOS_SKIP=1 (explicitly disable TOS upload if needed)
#   - Requires clean git working tree & asserts no pre-existing tag conflicts with HEAD
#   - Verifies AG47_MANIFEST_SIGNING_KEY_PEM is NIST P-256 (prime256v1) and derives exact SPKI == AG47_OTA_PUBKEY_B64
#   - Verifies AG47_OTA_PUBKEY_B64 is actually embedded inside the built APK classes*.dex
#   - Signs plata-android-latest.json and self-verifies with openssl dgst -sha256 -verify using the exact APK public key
#   - Refuses to overwrite ANY existing release tag (strictly immutable releases)
#   - Stages APK + deltas + manifest + .sig into a DRAFT release bound to HEAD, verifies targetCommitish == HEAD,
#     verifies EVERY staged asset exact set, size, and SHA-256 (downloading draft asset when API omits digest),
#     and ONLY then promotes draft -> published latest.
#
# Isolated Debug Beta Mode (legacy debug-signed internal testers ONLY):
#   bash scripts/publish_android_ota.sh --allow-debug-beta "<release_notes>"
#   - Uses completely isolated tag `android-beta-v<ver>-b<code>`, prerelease (`--prerelease --latest=false`),
#     and manifest `plata-android-beta-latest.json` — NEVER touches production `plata-android-latest.json` or GitHub `latest`!

ALLOW_DEBUG_BETA=false
OTA_TRACK="pro"
LEGACY_FREE_TAG=false
NOTES=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --allow-debug-beta)
      ALLOW_DEBUG_BETA=true
      shift
      ;;
    --legacy-free-tag)
      LEGACY_FREE_TAG=true
      shift
      ;;
    --track)
      if [[ $# -lt 2 ]]; then
        echo "ERROR: --track requires a value: pro | free" >&2
        exit 1
      fi
      OTA_TRACK="$2"
      shift 2
      ;;
    --track=*)
      OTA_TRACK="${1#--track=}"
      shift
      ;;
    --notes)
      if [[ $# -lt 2 ]]; then
        echo "ERROR: --notes requires a value" >&2
        exit 1
      fi
      NOTES="$2"
      shift 2
      ;;
    --notes=*)
      NOTES="${1#--notes=}"
      shift
      ;;
    -h|--help)
      sed -n '4,28p' "$0"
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

if [[ "$OTA_TRACK" != "pro" && "$OTA_TRACK" != "free" ]]; then
  echo "ERROR: Invalid --track '$OTA_TRACK' (expected 'pro')" >&2
  exit 1
fi
if [[ "$ALLOW_DEBUG_BETA" != "true" && "$OTA_TRACK" == "free" ]]; then
  echo "ERROR: --track free was permanently retired after v2.9.51 (b94). Use --track pro." >&2
  exit 1
fi

NOTES="${NOTES:-Ag47 Android 常规优化与修复}"
REPO="foxmuldery/plata"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ANDROID_DIR="$ROOT_DIR/android"
DELTA_TOOL="$ROOT_DIR/scripts/apk_delta.py"
MAX_DELTA_BASES=10

export JAVA_HOME="/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
export ANDROID_HOME="$HOME/Library/Android/sdk"
export PATH="$JAVA_HOME/bin:$HOME/.local/bin:/opt/homebrew/bin:$PATH"

AG47_TOS_BUCKET="${AG47_TOS_BUCKET:-foxlaoy-public-ota}"
AG47_TOS_PREFIX="${AG47_TOS_PREFIX:-ag47/ota}"
AG47_TOS_ENDPOINT="${AG47_TOS_ENDPOINT:-tos-cn-beijing.volces.com}"
AG47_TOS_CONFIG="${AG47_TOS_CONFIG:-$HOME/.ag47-release-keys/tosutil.config}"
AG47_TOS_SKIP="${AG47_TOS_SKIP:-0}"
AG47_TOS_BASE_URL="https://${AG47_TOS_BUCKET}.${AG47_TOS_ENDPOINT}/${AG47_TOS_PREFIX}"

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

TEMP_WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ag47_ota_work.XXXXXX")"
trap 'rm -rf "$TEMP_WORK_DIR"' EXIT

if [[ "$ALLOW_DEBUG_BETA" == "true" ]]; then
  IS_PRODUCTION=false
  MANIFEST_CHANNEL="beta-debug"
  TAG="android-beta-v${VER_NAME}-b${VER_CODE}"
  APK_NAME="Ag47-Android-beta-v${VER_NAME}-Build${VER_CODE}.apk"
  MANIFEST_NAME="plata-android-beta-latest.json"
  TOS_MUTABLE_REL="beta/latest.json"
  BUILD_TASK="assembleDirectDebug"
  BUILT_APK="$ANDROID_DIR/app/build/outputs/apk/direct/debug/app-direct-debug.apk"
  GH_PROMOTE_LATEST_FLAG="--latest=false"
  echo "==> Mode: ISOLATED DEBUG BETA (tag=${TAG}, prerelease, NEVER touches production latest)"
else
  IS_PRODUCTION=true
  if [[ -n "$(git status --porcelain -- android/ scripts/publish_android_ota.sh scripts/apk_delta.py)" ]]; then
    echo "ERROR: Production release requires a 100% clean Android/OTA git working tree! Commit or stash changes first." >&2
    exit 1
  fi
  for req_var in AG47_KEYSTORE_PATH AG47_KEYSTORE_PASSWORD AG47_KEY_ALIAS AG47_KEY_PASSWORD AG47_EXPECTED_CERT_SHA256 AG47_MANIFEST_SIGNING_KEY_PEM AG47_OTA_PUBKEY_B64; do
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
  if [[ "$AG47_TOS_SKIP" != "1" ]]; then
    if [[ ! -f "$AG47_TOS_CONFIG" ]]; then
      echo "ERROR: Production release requires Volcengine TOS config at $AG47_TOS_CONFIG (or set AG47_TOS_SKIP=1 to explicitly skip TOS)." >&2
      exit 1
    fi
    if ! command -v ve >/dev/null 2>&1; then
      echo "ERROR: Volcengine CLI 've' not found in PATH ($PATH). Install ve or set AG47_TOS_SKIP=1." >&2
      exit 1
    fi
  fi

  # Verify signing key is strictly NIST P-256 (prime256v1) and derived public key == AG47_OTA_PUBKEY_B64
  DERIVED_PUB_PEM="$TEMP_WORK_DIR/derived_pub.pem"
  openssl pkey -in "$AG47_MANIFEST_SIGNING_KEY_PEM" -pubout -out "$DERIVED_PUB_PEM"
  CURVE_INFO="$(openssl ec -pubin -in "$DERIVED_PUB_PEM" -text -noout 2>/dev/null || true)"
  if ! echo "$CURVE_INFO" | grep -qE "ASN1 OID: prime256v1|NIST CURVE: P-256"; then
    echo "ERROR: AG47_MANIFEST_SIGNING_KEY_PEM MUST be a NIST P-256 (prime256v1) ECDSA key!" >&2
    exit 1
  fi
  DERIVED_PUB_B64="$(openssl pkey -pubin -in "$DERIVED_PUB_PEM" -outform DER | openssl base64 -A)"
  EXPECTED_PUB_B64="$(printf '%s' "$AG47_OTA_PUBKEY_B64" | tr -d '[:space:]')"
  if [[ "$DERIVED_PUB_B64" != "$EXPECTED_PUB_B64" ]]; then
    echo "ERROR: Derived public key from AG47_MANIFEST_SIGNING_KEY_PEM does NOT match AG47_OTA_PUBKEY_B64!" >&2
    exit 1
  fi
  echo "==> Verified NIST P-256 signing keypair matches AG47_OTA_PUBKEY_B64."

  if [[ "$OTA_TRACK" == "pro" ]]; then
    MANIFEST_CHANNEL="production-pro"
    TAG="android-v${VER_NAME}-b${VER_CODE}"
    APK_NAME="Ag47-Android-v${VER_NAME}-Build${VER_CODE}.apk"
    MANIFEST_NAME="plata-android-pro-latest.json"
    TOS_MUTABLE_REL="pro/latest.json"
    BUILD_TASK="assembleDirectRelease"
    BUILT_APK="$ANDROID_DIR/app/build/outputs/apk/direct/release/app-direct-release.apk"
    GH_PROMOTE_LATEST_FLAG="--latest"
    echo "==> Mode: PRODUCTION SIGNED PAID RELEASE (directRelease, track=pro, commit=${GIT_COMMIT}, tag=${TAG})"
  else
    MANIFEST_CHANNEL="production"
    if [[ "$LEGACY_FREE_TAG" == "true" ]]; then
      TAG="android-v${VER_NAME}-b${VER_CODE}"
    else
      TAG="android-free-v${VER_NAME}-b${VER_CODE}"
    fi
    APK_NAME="Ag47-Android-free-v${VER_NAME}-Build${VER_CODE}.apk"
    MANIFEST_NAME="plata-android-latest.json"
    TOS_MUTABLE_REL="latest.json"
    BUILD_TASK="assembleDirectFreeRelease"
    BUILT_APK="$ANDROID_DIR/app/build/outputs/apk/directFree/release/app-directFree-release.apk"
    GH_PROMOTE_LATEST_FLAG="--latest=false"
    echo "==> Mode: PRODUCTION SIGNED FREE-TRACK RELEASE (directFreeRelease, track=free, legacyTag=${LEGACY_FREE_TAG}, commit=${GIT_COMMIT}, tag=${TAG})"
  fi
fi

APK_OUT="$ANDROID_DIR/$APK_NAME"
MANIFEST_OUT="$ANDROID_DIR/$MANIFEST_NAME"
MANIFEST_SIG_OUT="${MANIFEST_OUT}.sig"
DELTA_DIR="$ANDROID_DIR/.deltas_b${VER_CODE}"

# Only a fully staged draft for this exact commit can be resumed. Never replace remote files.
RESUME_DRAFT=0
if EXISTING="$(gh release view "$TAG" --repo "$REPO" --json isDraft,targetCommitish 2>/dev/null)"; then
  if [[ "${AG47_RESUME_DRAFT:-0}" != "1" ]]; then
    echo "Existing release. Only a matching draft can resume with AG47_RESUME_DRAFT=1." >&2
    exit 1
  fi
  python3 - "$EXISTING" "$GIT_COMMIT" <<'PY'
import json, sys
r = json.loads(sys.argv[1])
if r.get("isDraft") is not True or r.get("targetCommitish") != sys.argv[2]:
    raise SystemExit("Refusing published release or commit mismatch")
PY
  RESUME_DRAFT=1
elif [[ "${AG47_RESUME_DRAFT:-0}" == "1" ]]; then
  echo "No accessible draft to resume" >&2
  exit 1
fi
LOCAL_TAG_COMMIT="$(git rev-list -n 1 "$TAG" 2>/dev/null || true)"
if [[ -n "$LOCAL_TAG_COMMIT" && "$LOCAL_TAG_COMMIT" != "$GIT_COMMIT" ]]; then
  echo "ERROR: Local git tag ${TAG} already points to ${LOCAL_TAG_COMMIT} != HEAD (${GIT_COMMIT})!" >&2
  exit 1
fi
REMOTE_TAG_COMMIT="$(git ls-remote --tags origin "refs/tags/${TAG}^{}" "refs/tags/${TAG}" 2>/dev/null | tail -n 1 | awk '{print $1}' || true)"
if [[ -n "$REMOTE_TAG_COMMIT" && "$REMOTE_TAG_COMMIT" != "$GIT_COMMIT" ]]; then
  echo "ERROR: Remote git tag ${TAG} already points to ${REMOTE_TAG_COMMIT} != HEAD (${GIT_COMMIT})!" >&2
  exit 1
fi

echo "==> Running unit tests (direct + directFree + play) and building Ag47 Android v${VER_NAME} (Build ${VER_CODE})..."
cd "$ANDROID_DIR"
GRADLE_BASE_ARGS=(--no-daemon --max-workers=2 -Dkotlin.daemon.jvmargs=-Xmx3g)
if [[ "${AG47_GRADLE_OFFLINE:-0}" == "1" ]]; then
  GRADLE_BASE_ARGS+=(--offline)
fi
for gtask in testDirectDebugUnitTest testDirectFreeDebugUnitTest testPlayDebugUnitTest "$BUILD_TASK"; do
  "$HOME/.gradle/tools/gradle-8.7/bin/gradle" "$gtask" "${GRADLE_BASE_ARGS[@]}"
done

if [[ ! -f "$BUILT_APK" ]]; then
  echo "ERROR: Built APK not found at $BUILT_APK" >&2
  exit 1
fi
NOTES_I18N_TOOL="${FOXLAOY_I18N_NOTES_TOOL:-$HOME/.local/bin/foxlaoy-release-notes-i18n}"
if [[ "$RESUME_DRAFT" == 1 ]]; then
  [[ "$IS_PRODUCTION" == "true" ]] || { echo "Only signed drafts can resume" >&2; exit 1; }
  # Do not regenerate the timestamp, delta set, or nondeterministic ECDSA signature.
  DELTA_DIR="$TEMP_WORK_DIR/prior_draft"
  mkdir -p "$DELTA_DIR"
  gh release download "$TAG" --repo "$REPO" --dir "$DELTA_DIR"
  MANIFEST_OUT="$DELTA_DIR/$MANIFEST_NAME"
  MANIFEST_SIG_OUT="$MANIFEST_OUT.sig"
  APK_OUT="$DELTA_DIR/$APK_NAME"
else
  cp "$BUILT_APK" "$APK_OUT"
fi

echo "==> Running hard APK signing, manifest, and embedded P-256 public key assertions..."
SIGN_OUT="$("$APKSIGNER" verify --verbose --print-certs "$APK_OUT")"
echo "$SIGN_OUT"
CERT_SHA256="$(echo "$SIGN_OUT" | grep -m1 'Signer #1 certificate SHA-256 digest:' | awk '{print $NF}')"
SIGNER_DN="$(echo "$SIGN_OUT" | grep -m1 'Signer #1 certificate DN:' || true)"

BADGING="$("$AAPT2" dump badging "$APK_OUT")"
PKG_NAME="$(echo "$BADGING" | grep -m1 "^package:" | sed -E "s/^package:[[:space:]]+name='([^']+)'.*/\1/")"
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
  # Assert exact AG47_OTA_PUBKEY_B64 is embedded inside compiled APK DEX bytecode (zero-SIGPIPE zipfile check)
  python3 - "$APK_OUT" "$EXPECTED_PUB_B64" <<'PY'
import sys, zipfile
apk_path, needle = sys.argv[1], sys.argv[2].encode("utf-8")
found = False
with zipfile.ZipFile(apk_path, "r") as zf:
    for name in zf.namelist():
        if name.startswith("classes") and name.endswith(".dex"):
            if needle in zf.read(name):
                found = True
                break
if not found:
    sys.stderr.write("ERROR: Built APK does NOT contain AG47_OTA_PUBKEY_B64 in classes*.dex!\n")
    sys.exit(1)
PY
  echo "==> Confirmed AG47_OTA_PUBKEY_B64 is embedded inside built APK DEX."
fi
echo "==> Assertions PASSED: pkg=$PKG_NAME versionCode=$APK_VER_CODE certSha256=$CERT_SHA256"

SHA256="$(shasum -a 256 "$APK_OUT" | awk '{print $1}')"
SIZE_BYTES="$(stat -f%z "$APK_OUT")"
RELEASED_AT="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
APK_URL="https://github.com/${REPO}/releases/download/${TAG}/${APK_NAME}"

# Refuse to advertise a different APK from the one already verified in Hong Kong.
if [[ "$IS_PRODUCTION" == "true" && "${ORG_GRADLE_PROJECT_hisscraftHk:-false}" == "true" ]]; then
  HK_URL="https://download.hisscraft.com/ag47/ota/$TAG/$APK_NAME"
  curl -q -fsS --proto '=https' --retry 2 --max-time 120 "$HK_URL" -o "$TEMP_WORK_DIR/hk.apk"
  cmp "$APK_OUT" "$TEMP_WORK_DIR/hk.apk" || { echo "Hong Kong APK mismatch. Release stopped." >&2; exit 1; }
fi

NOTES_I18N_TOOL="${FOXLAOY_I18N_NOTES_TOOL:-$HOME/.local/bin/foxlaoy-release-notes-i18n}"
if [[ "$RESUME_DRAFT" == 1 ]]; then
  python3 - "$MANIFEST_OUT" "$SHA256" "$CERT_SHA256" "$GIT_COMMIT" "$APK_URL" "$VER_CODE" "$VER_NAME" "$SIZE_BYTES" "$MANIFEST_CHANNEL" <<'PY'
from pathlib import Path
import hashlib, json, sys
path, digest, cert, commit, url, code, name, size = sys.argv[1:9]
channel = sys.argv[9] if len(sys.argv) > 9 else "production"
m = json.loads(Path(path).read_text())
expected = dict(sha256=digest, signerCertSha256=cert.lower(), gitCommit=commit, apkUrl=url,
                versionCode=int(code), versionName=name, sizeBytes=int(size), channel=channel)
if any(m.get(key) != val for key, val in expected.items()):
    raise SystemExit("Draft APK, commit, channel, or certificate does not match the signed manifest")
patches = {p.name: p for p in Path(path).parent.glob("*.agdelta")}
expected_patches = {d["patchUrl"].split("/")[-1]: d for d in m["deltas"]}
if len(expected_patches) != len(m["deltas"]) or set(patches) != set(expected_patches):
    raise SystemExit("Invalid draft patch set")
for file, p in patches.items():
    d = expected_patches[file]
    if (d["patchUrl"] != url.rsplit("/", 1)[0] + "/" + file or p.stat().st_size != d["patchSizeBytes"]
            or hashlib.sha256(p.read_bytes()).hexdigest() != d["patchSha256"]):
        raise SystemExit("Invalid draft patch")
PY
  NOTES="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["notes"])' "$MANIFEST_OUT")"
else
rm -rf "$DELTA_DIR"
mkdir -p "$DELTA_DIR"

if [[ ! -x "$NOTES_I18N_TOOL" ]]; then
  echo "ERROR: Missing global release-notes translator at $NOTES_I18N_TOOL" >&2
  exit 1
fi
NOTES_I18N_TMP="$TEMP_WORK_DIR/notes_i18n.json"
echo "==> Auto-translating release notes into ALL supported Ag47 locales..."
NOTES_I18N_ARGS=(translate --repo "$ROOT_DIR" --notes "$NOTES" --output "$NOTES_I18N_TMP")
if [[ -n "${AG47_NOTES_I18N_FILE:-}" ]]; then
  NOTES_I18N_ARGS+=(--notes-i18n-file "$AG47_NOTES_I18N_FILE")
fi
"$NOTES_I18N_TOOL" "${NOTES_I18N_ARGS[@]}"

echo "==> Generating byte-exact incremental delta patches (up to last ${MAX_DELTA_BASES} builds, track=${OTA_TRACK})..."
python3 - "$ANDROID_DIR" "$DELTA_TOOL" "$APK_OUT" "$VER_CODE" "$VER_NAME" "$RELEASED_AT" "$APK_URL" "$SHA256" "$SIZE_BYTES" "$NOTES" "$REPO" "$TAG" "$DELTA_DIR" "$MANIFEST_OUT" "$MAX_DELTA_BASES" "$CERT_SHA256" "$GIT_COMMIT" "$IS_PRODUCTION" "$OTA_TRACK" "$MANIFEST_CHANNEL" "$NOTES_I18N_TMP" <<'PY'
import glob, json, os, re, subprocess, sys

(
    android_dir, delta_tool, new_apk, ver_code_s, ver_name, released_at,
    apk_url, target_sha, target_size_s, notes, repo, tag, delta_dir, manifest_out, max_bases_s, cert_sha, git_commit, is_prod_s, ota_track, manifest_channel, notes_i18n_path
) = sys.argv[1:]
with open(notes_i18n_path, "r", encoding="utf-8") as nf:
    notes_i18n = json.load(nf)

ver_code = int(ver_code_s)
target_size = int(target_size_s)
max_bases = int(max_bases_s)
is_prod = (is_prod_s == "true")

if not is_prod:
    patterns = ("Ag47-Android-beta-v*-Build*.apk", "PLATA-Android-v*-Build*.apk")
elif ota_track == "pro":
    # Paid track begins at Build 65; include both canonical BuildNN and legacy bNN-pro-release archives (e.g. b75/b77).
    patterns = ("Ag47-Android-v*-Build*.apk", "Ag47-v*-b*-pro-release.apk")
else:
    patterns = ("Ag47-Android-free-v*-Build*.apk", "Ag47-v*-b*-free-release.apk", "Ag47-Android-v*-Build*.apk")

prev_candidates = []
for pattern in patterns:
    for path in glob.glob(os.path.join(android_dir, pattern)):
        base_name = os.path.basename(path)
        m = re.search(r"Build(\d+)\.apk$", base_name) or re.search(r"-b(\d+)-(?:pro|free)-release\.apk$", base_name)
        if not m:
            continue
        code = int(m.group(1))
        if code >= ver_code:
            continue
        if is_prod and ota_track == "pro" and code < 65:
            continue
        if is_prod and ota_track == "free" and "-free-" not in base_name and code >= 65:
            continue
        prev_candidates.append((code, path))

by_code = {}
for code, path in prev_candidates:
    if code not in by_code or os.path.basename(path).startswith("Ag47-Android-"):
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
    "channel": manifest_channel,
    "apkUrl": apk_url,
    "sha256": target_sha,
    "signerCertSha256": cert_sha.lower(),
    "sizeBytes": target_size,
    "notes": notes,
    "notesI18n": notes_i18n,
    "deltas": deltas,
}
with open(manifest_out, "w", encoding="utf-8") as f:
    json.dump(payload, f, ensure_ascii=False, indent=2, sort_keys=True)
print(json.dumps(payload, ensure_ascii=False, indent=2, sort_keys=True))
PY

rm -f "$MANIFEST_SIG_OUT"
fi

echo "==> Verifying release notes i18n coverage (fail-closed gate across all supported Ag47 locales)..."
if [[ ! -x "$NOTES_I18N_TOOL" ]]; then
  echo "ERROR: Missing global release-notes translator at $NOTES_I18N_TOOL" >&2
  exit 1
fi
"$NOTES_I18N_TOOL" verify --manifest "$MANIFEST_OUT" --repo "$ROOT_DIR"
if [[ "$IS_PRODUCTION" == "true" ]]; then
  if [[ "$RESUME_DRAFT" == 0 ]]; then
  echo "==> Signing ${MANIFEST_NAME} with NIST P-256 ECDSA and self-verifying with APK public key..."
  RAW_SIG_BIN="$TEMP_WORK_DIR/manifest.sig.bin"
  openssl dgst -sha256 -sign "$AG47_MANIFEST_SIGNING_KEY_PEM" -out "$RAW_SIG_BIN" "$MANIFEST_OUT"
  openssl base64 -A -in "$RAW_SIG_BIN" -out "$MANIFEST_SIG_OUT"
  fi
  if [[ ! -s "$MANIFEST_SIG_OUT" ]]; then
    echo "ERROR: Manifest ECDSA signature file is empty!" >&2
    exit 1
  fi
  openssl base64 -d -A -in "$MANIFEST_SIG_OUT" -out "$TEMP_WORK_DIR/manifest.sig.roundtrip.bin"
  openssl dgst -sha256 -verify "$DERIVED_PUB_PEM" -signature "$TEMP_WORK_DIR/manifest.sig.roundtrip.bin" "$MANIFEST_OUT"
  echo "==> ECDSA P-256 manifest signature self-verification PASSED."
fi

if [[ "$RESUME_DRAFT" == "0" ]]; then
  echo "==> Staging immutable release assets in DRAFT release ${TAG} (target=${GIT_COMMIT})..."
  gh release create "$TAG" \
    --repo "$REPO" \
    --target "$GIT_COMMIT" \
    --draft \
    --title "Ag47 Android v${VER_NAME} (Build ${VER_CODE})" \
    --notes "$NOTES"
fi

STAGED_FILES=("$APK_OUT")
for p in "$DELTA_DIR"/*.agdelta; do
  if [[ -f "$p" ]]; then
    STAGED_FILES+=("$p")
  fi
done
STAGED_FILES+=("$MANIFEST_OUT")
if [[ "$IS_PRODUCTION" == "true" ]]; then
  STAGED_FILES+=("$MANIFEST_SIG_OUT")
fi

if [[ "$RESUME_DRAFT" == "0" ]]; then
  for f in "${STAGED_FILES[@]}"; do
    uploaded=0
    for attempt in 1 2 3 4 5; do
      if gh release upload "$TAG" "$f" --repo "$REPO" --clobber; then
        uploaded=1
        break
      fi
      echo "    [retry $attempt/5] gh release upload $(basename "$f") failed; retrying in 3s..." >&2
      sleep 3
    done
    if [[ "$uploaded" != "1" ]]; then
      echo "ERROR: Failed to upload draft asset $(basename "$f") after 5 attempts." >&2
      exit 1
    fi
  done
fi

echo "==> Hard-verifying draft commit binding + exact asset set, sizes, and mandatory SHA-256 BEFORE promotion..."
gh release view "$TAG" --repo "$REPO" --json assets,targetCommitish,isDraft > "$TEMP_WORK_DIR/staged_release.json"
VERIFY_DL_DIR="$TEMP_WORK_DIR/draft_verify_dl"
mkdir -p "$VERIFY_DL_DIR"
python3 - "$TEMP_WORK_DIR/staged_release.json" "$GIT_COMMIT" "$TAG" "$REPO" "$VERIFY_DL_DIR" "${STAGED_FILES[@]}" <<'PY'
import hashlib, json, os, subprocess, sys

meta_path, expected_commit, tag, repo, dl_dir = sys.argv[1:6]
local_files = sys.argv[6:]
meta = json.load(open(meta_path, "r", encoding="utf-8"))

if meta.get("isDraft") is not True:
    raise SystemExit("Expected an unpublished draft")
actual_commit = (meta.get("targetCommitish") or "").strip()
if actual_commit != expected_commit:
    raise SystemExit(f"ERROR: Draft targetCommitish ({actual_commit}) != HEAD ({expected_commit})")

expected_names = {os.path.basename(p) for p in local_files}
remote_by_name = {a["name"]: a for a in meta.get("assets", [])}
if set(remote_by_name.keys()) != expected_names:
    raise SystemExit(f"ERROR: Staged asset set mismatch! expected={sorted(expected_names)}, remote={sorted(remote_by_name.keys())}")

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

for path in local_files:
    name = os.path.basename(path)
    r = remote_by_name[name]
    local_size = os.path.getsize(path)
    if int(r.get("size", -1)) != local_size:
        raise SystemExit(f"ERROR: Asset size mismatch for {name}: local={local_size}, remote={r.get('size')}")
    local_sha = sha256_file(path)
    digest = (r.get("digest") or "").strip()
    if digest.startswith("sha256:"):
        remote_sha = digest.split(":", 1)[1].lower()
    else:
        # NEVER skip SHA-256 check when API omits digest: download draft asset and hash bytes directly!
        subprocess.run(
            ["gh", "release", "download", tag, "--repo", repo, "--pattern", name, "--dir", dl_dir, "--clobber"],
            check=True,
        )
        dl_path = os.path.join(dl_dir, name)
        if not os.path.isfile(dl_path):
            raise SystemExit(f"ERROR: Failed to download staged draft asset for SHA-256 verification: {name}")
        remote_sha = sha256_file(dl_path)
        os.remove(dl_path)
    if remote_sha != local_sha.lower():
        raise SystemExit(f"ERROR: Asset SHA-256 mismatch for {name}: local={local_sha}, remote={remote_sha}")

print(f"==> Hard-verified targetCommitish={actual_commit} and all {len(local_files)} staged draft assets (exact set, size & SHA-256).")
PY

tos_cp_with_retry() {
  local src="$1"
  local dst="$2"
  local ctype="$3"
  local cache_ctrl="$4"
  local base
  base="$(basename "$src")"
  local tos_cmd=()
  if command -v tosutil >/dev/null 2>&1; then
    tos_cmd=(tosutil cp "$src" "$dst" -acl=public-read -contentType="$ctype" -cacheControl="$cache_ctrl" -conf="$AG47_TOS_CONFIG")
  else
    tos_cmd=(ve tosutil cp "$src" "$dst" -acl=public-read -contentType="$ctype" -cacheControl="$cache_ctrl" -conf="$AG47_TOS_CONFIG")
  fi
  local attempt
  for attempt in 1 2 3 4 5; do
    if "${TOS_VE_ENV[@]}" python3 - "${tos_cmd[@]}" <<'PY'
import subprocess, sys
try:
    p = subprocess.run(sys.argv[1:], stdout=subprocess.DEVNULL, timeout=75)
    sys.exit(p.returncode)
except subprocess.TimeoutExpired:
    sys.stderr.write("ERROR: tosutil cp timed out after 75s\n")
    sys.exit(124)
PY
    then
      return 0
    fi
    echo "    [retry ${attempt}/5] TOS upload ${base} failed/stalled; retrying in 3s..." >&2
    sleep 3
  done
  echo "ERROR: TOS upload failed after 5 attempts for ${base}" >&2
  return 1
}

if [[ "$IS_PRODUCTION" == "true" ]]; then
  if [[ "$AG47_TOS_SKIP" != "1" ]]; then
    echo "==> [TOS Phase 1] Uploading immutable versioned non-APK assets (.agdelta, manifest, .sig) to tos://${AG47_TOS_BUCKET}/${AG47_TOS_PREFIX}/${TAG}/ ..."
    TOS_VE_ENV=(env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY -u all_proxy -u ALL_PROXY VE_CALLER_TYPE=ai_agent VE_CALLER_NAME=antigravity VE_SKILL_NAME=volcengine-cli)
    TOS_STAGED_FILES=()
    for f in "${STAGED_FILES[@]}"; do
      base="$(basename "$f")"
      # Volcengine TOS default endpoint blocks public .apk/.ipa (HTTP 400 ApkDownloadForbidden) unless CNAME with ICP is bound.
      if [[ "$base" == *.apk && -z "${AG47_TOS_CUSTOM_DOMAIN:-}" ]]; then
        echo "    [TOS skip] $base (default TOS endpoint disallows .apk; served via Cloudflare + GitHub single-stream)"
        continue
      fi
      TOS_STAGED_FILES+=("$f")
      ctype="application/octet-stream"
      case "$base" in
        *.apk) ctype="application/vnd.android.package-archive" ;;
        *.json) ctype="application/json; charset=utf-8" ;;
        *.sig) ctype="text/plain; charset=utf-8" ;;
      esac
      tos_cp_with_retry "$f" \
        "tos://${AG47_TOS_BUCKET}/${AG47_TOS_PREFIX}/${TAG}/${base}" \
        "$ctype" \
        "public, max-age=31536000, immutable"
    done

    echo "==> [TOS Phase 1] Hard-verifying immutable TOS HTTPS assets (HTTP 200/206, exact size & SHA-256 of each asset) BEFORE promoting..."
    python3 - "$AG47_TOS_BASE_URL" "$TAG" "$TEMP_WORK_DIR" "${TOS_STAGED_FILES[@]}" <<'PY'
import hashlib, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

base_url, tag, tmp_dir = sys.argv[1:4]
local_files = sys.argv[4:]

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

curl = [
    "curl", "-fsSL", "--http1.1", "--connect-timeout", "12", "--max-time", "600",
    "--speed-limit", "1024", "--speed-time", "30",
    "--retry", "5", "--retry-delay", "2", "--retry-all-errors",
]

def verify_asset(path):
    name = os.path.basename(path)
    url = f"{base_url}/{tag}/{name}"
    local_size = os.path.getsize(path)
    dl_path = os.path.join(tmp_dir, f"tos_verify_{name}")
    subprocess.run([*curl, "-o", dl_path, url], check=True)
    if os.path.getsize(dl_path) != local_size or sha256_file(dl_path) != sha256_file(path):
        raise SystemExit(f"ERROR: TOS content mismatch for {url}")
    if name.endswith((".agdelta", ".apk")):
        r_code = subprocess.run(
            [*curl, "-r", "0-1023", "-o", "/dev/null", "-w", "%{http_code}", url],
            check=True, capture_output=True, text=True
        ).stdout.strip()
        if r_code != "206":
            raise SystemExit(f"ERROR: TOS Range check failed for {url}: expected 206, got {r_code}")

    print(f"    Verified {name} ({local_size} bytes)", flush=True)

# Give each object its own file and propagate any failure before promoting the draft.
with ThreadPoolExecutor(max_workers=8) as pool:
    list(pool.map(verify_asset, local_files))

print(f"==> Hard-verified all {len(local_files)} immutable TOS assets at {base_url}/{tag}/")
PY
  fi

  echo "==> Promoting verified production release ${TAG} (${GH_PROMOTE_LATEST_FLAG})..."
  [[ "$(gh release view "$TAG" --repo "$REPO" --json isDraft --jq '.isDraft')" == "true" ]] || exit 1
  gh release edit "$TAG" --repo "$REPO" --draft=false "$GH_PROMOTE_LATEST_FLAG" --title "Ag47 Android v${VER_NAME} (Build ${VER_CODE})" --notes "$NOTES"

  if [[ "$AG47_TOS_SKIP" != "1" ]]; then
    echo "==> [TOS Phase 2] Publishing mutable ${TOS_MUTABLE_REL}.sig & ${TOS_MUTABLE_REL} to tos://${AG47_TOS_BUCKET}/${AG47_TOS_PREFIX}/ ..."
    TOS_VE_ENV=(env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY -u all_proxy -u ALL_PROXY VE_CALLER_TYPE=ai_agent VE_CALLER_NAME=antigravity VE_SKILL_NAME=volcengine-cli)
    tos_cp_with_retry "$MANIFEST_SIG_OUT" \
      "tos://${AG47_TOS_BUCKET}/${AG47_TOS_PREFIX}/${TOS_MUTABLE_REL}.sig" \
      "text/plain; charset=utf-8" \
      "no-cache, max-age=30"
    tos_cp_with_retry "$MANIFEST_OUT" \
      "tos://${AG47_TOS_BUCKET}/${AG47_TOS_PREFIX}/${TOS_MUTABLE_REL}" \
      "application/json; charset=utf-8" \
      "no-cache, max-age=30"

    echo "==> Verifying live TOS ${TOS_MUTABLE_REL} & .sig byte-exact SHA-256..."
    python3 - "$AG47_TOS_BASE_URL" "$TOS_MUTABLE_REL" "$MANIFEST_OUT" "$MANIFEST_SIG_OUT" "$TEMP_WORK_DIR" <<'PY'
import hashlib, os, subprocess, sys

base_url, rel_path, local_manifest, local_sig, tmp_dir = sys.argv[1:6]
def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

for remote_rel, local_path in ((rel_path, local_manifest), (f"{rel_path}.sig", local_sig)):
    url = f"{base_url}/{remote_rel}"
    dl = os.path.join(tmp_dir, f"live_tos_{os.path.basename(remote_rel)}")
    subprocess.run(["curl", "-fsSL", "-o", dl, url], check=True)
    if sha256_file(dl) != sha256_file(local_path):
        raise SystemExit(f"ERROR: Live TOS {url} SHA-256 mismatch!")
print(f"==> Verified live TOS manifest & sig at {base_url}/{rel_path}(.sig)")
PY
  fi

  if [[ "$OTA_TRACK" == "pro" ]]; then
    echo "==> Verifying live GitHub production pro OTA manifest & signature URLs..."
    curl --http1.1 -fsSL "https://github.com/${REPO}/releases/latest/download/${MANIFEST_NAME}"
    echo ""
    curl --http1.1 -fsSL "https://github.com/${REPO}/releases/latest/download/${MANIFEST_NAME}.sig" >/dev/null
  else
    echo "==> Verifying live GitHub tag-pinned free OTA manifest & signature URLs (${TAG})..."
    curl --http1.1 -fsSL "https://github.com/${REPO}/releases/download/${TAG}/${MANIFEST_NAME}"
    echo ""
    curl --http1.1 -fsSL "https://github.com/${REPO}/releases/download/${TAG}/${MANIFEST_NAME}.sig" >/dev/null
  fi
else
  echo "==> Publishing isolated prerelease ${TAG} (--prerelease --latest=false; production latest untouched)..."
  [[ "$(gh release view "$TAG" --repo "$REPO" --json isDraft --jq '.isDraft')" == "true" ]] || exit 1
  gh release edit "$TAG" --repo "$REPO" --draft=false --prerelease --latest=false --title "Ag47 Android Beta v${VER_NAME} (Build ${VER_CODE})" --notes "$NOTES"
fi

rm -rf "$DELTA_DIR"
echo "==> Android OTA Publish Complete: ${TAG}"
