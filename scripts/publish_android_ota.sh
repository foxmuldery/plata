#!/usr/bin/env bash
set -euo pipefail

# One-command Ag47 Android OTA build & GitHub Releases publisher (Full APK + Byte-Exact Incremental Delta Patches).
# Usage: bash scripts/publish_android_ota.sh "<release_notes>"
# Automatically builds `.agdelta` patches against up to the 3 most recent previous builds found in `android/`
# so existing Android installs download only ~1-2 MB instead of 19+ MB, with 100% SHA-256 verification and
# automatic full-APK fallback.

NOTES="${1:-Ag47 Android 常规优化与修复}"
REPO="foxmuldery/plata"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ANDROID_DIR="$ROOT_DIR/android"
DELTA_TOOL="$ROOT_DIR/scripts/apk_delta.py"
MAX_DELTA_BASES=3

export JAVA_HOME="/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
export ANDROID_HOME="$HOME/Library/Android/sdk"
export PATH="$JAVA_HOME/bin:/opt/homebrew/bin:$PATH"

VER_NAME="$(grep 'versionName = ' "$ANDROID_DIR/app/build.gradle.kts" | sed -E 's/.*"([^"]+)".*/\1/')"
VER_CODE="$(grep 'versionCode = ' "$ANDROID_DIR/app/build.gradle.kts" | sed -E 's/[^0-9]*([0-9]+).*/\1/')"
TAG="android-v${VER_NAME}-b${VER_CODE}"
APK_NAME="PLATA-Android-v${VER_NAME}-Build${VER_CODE}.apk"
APK_OUT="$ANDROID_DIR/$APK_NAME"
MANIFEST_OUT="$ANDROID_DIR/plata-android-latest.json"
DELTA_DIR="$ANDROID_DIR/.deltas_b${VER_CODE}"

echo "==> Building & testing Ag47 Android v${VER_NAME} (Build ${VER_CODE})..."
cd "$ANDROID_DIR"
"$HOME/.gradle/tools/gradle-8.7/bin/gradle" testDebugUnitTest assembleDebug --no-daemon --offline

cp "$ANDROID_DIR/app/build/outputs/apk/debug/app-debug.apk" "$APK_OUT"

SHA256="$(shasum -a 256 "$APK_OUT" | awk '{print $1}')"
SIZE_BYTES="$(stat -f%z "$APK_OUT")"
RELEASED_AT="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
APK_URL="https://github.com/${REPO}/releases/download/${TAG}/${APK_NAME}"

rm -rf "$DELTA_DIR"
mkdir -p "$DELTA_DIR"

echo "==> Generating byte-exact incremental delta patches (up to last ${MAX_DELTA_BASES} builds)..."
python3 - "$ANDROID_DIR" "$DELTA_TOOL" "$APK_OUT" "$VER_CODE" "$VER_NAME" "$RELEASED_AT" "$APK_URL" "$SHA256" "$SIZE_BYTES" "$NOTES" "$REPO" "$TAG" "$DELTA_DIR" "$MANIFEST_OUT" "$MAX_DELTA_BASES" <<'PY'
import glob, json, os, re, subprocess, sys

(
    android_dir, delta_tool, new_apk, ver_code_s, ver_name, released_at,
    apk_url, target_sha, target_size_s, notes, repo, tag, delta_dir, manifest_out, max_bases_s
) = sys.argv[1:]

ver_code = int(ver_code_s)
target_size = int(target_size_s)
max_bases = int(max_bases_s)

# Discover previous local release APKs strictly older than current build
prev_candidates = []
for path in glob.glob(os.path.join(android_dir, "PLATA-Android-v*-Build*.apk")):
    m = re.search(r"Build(\d+)\.apk$", os.path.basename(path))
    if not m:
        continue
    code = int(m.group(1))
    if code < ver_code:
        prev_candidates.append((code, path))

prev_candidates.sort(key=lambda x: x[0], reverse=True)
selected_bases = prev_candidates[:max_bases]

deltas = []
for base_code, base_path in selected_bases:
    patch_name = f"PLATA-Android-delta-b{base_code}-to-b{ver_code}.agdelta"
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
    "sizeBytes": target_size,
    "notes": notes,
    "deltas": deltas,
}
with open(manifest_out, "w", encoding="utf-8") as f:
    json.dump(payload, f, ensure_ascii=False, indent=2)
print(json.dumps(payload, ensure_ascii=False, indent=2))
PY

echo "==> Publishing GitHub Release ${TAG} on ${REPO}..."
if ! gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release create "$TAG" \
    --repo "$REPO" \
    --latest \
    --title "Ag47 Android v${VER_NAME} (Build ${VER_CODE})" \
    --notes "$NOTES"
fi
gh release upload "$TAG" "$APK_OUT" --repo "$REPO" --clobber
for p in "$DELTA_DIR"/*.agdelta; do
  if [ -f "$p" ]; then
    gh release upload "$TAG" "$p" --repo "$REPO" --clobber
  fi
done
gh release upload "$TAG" "$MANIFEST_OUT" --repo "$REPO" --clobber
gh release edit "$TAG" --repo "$REPO" --latest --title "Ag47 Android v${VER_NAME} (Build ${VER_CODE})" --notes "$NOTES"

rm -rf "$DELTA_DIR"

echo "==> Verifying live OTA manifest URL..."
curl --http1.1 -fsSL "https://github.com/${REPO}/releases/latest/download/plata-android-latest.json"
echo ""
echo "==> Android OTA Publish Complete: ${TAG}"
