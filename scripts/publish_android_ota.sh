#!/usr/bin/env bash
set -euo pipefail

# One-command PLATA Android OTA build & GitHub Releases publisher.
# Usage: bash scripts/publish_android_ota.sh "<release_notes>"
# Publishes both the signed APK and plata-android-latest.json to foxmuldery/plata latest Release
# so installed Android clients automatically detect and install the update over HTTPS.

NOTES="${1:-PLATA Android 常规优化与修复}"
REPO="foxmuldery/plata"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ANDROID_DIR="$ROOT_DIR/android"

export JAVA_HOME="/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
export ANDROID_HOME="$HOME/Library/Android/sdk"
export PATH="$JAVA_HOME/bin:/opt/homebrew/bin:$PATH"

VER_NAME="$(grep 'versionName = ' "$ANDROID_DIR/app/build.gradle.kts" | sed -E 's/.*"([^"]+)".*/\1/')"
VER_CODE="$(grep 'versionCode = ' "$ANDROID_DIR/app/build.gradle.kts" | sed -E 's/[^0-9]*([0-9]+).*/\1/')"
TAG="android-v${VER_NAME}-b${VER_CODE}"
APK_NAME="PLATA-Android-v${VER_NAME}-Build${VER_CODE}.apk"
APK_OUT="$ANDROID_DIR/$APK_NAME"
MANIFEST_OUT="$ANDROID_DIR/plata-android-latest.json"

echo "==> Building & testing PLATA Android v${VER_NAME} (Build ${VER_CODE})..."
cd "$ANDROID_DIR"
"$HOME/.gradle/tools/gradle-8.7/bin/gradle" testDebugUnitTest assembleDebug --no-daemon --offline

cp "$ANDROID_DIR/app/build/outputs/apk/debug/app-debug.apk" "$APK_OUT"

SHA256="$(shasum -a 256 "$APK_OUT" | awk '{print $1}')"
SIZE_BYTES="$(stat -f%z "$APK_OUT")"
RELEASED_AT="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
APK_URL="https://github.com/${REPO}/releases/download/${TAG}/${APK_NAME}"

python3 - "$MANIFEST_OUT" "$VER_CODE" "$VER_NAME" "$RELEASED_AT" "$APK_URL" "$SHA256" "$SIZE_BYTES" "$NOTES" <<'PY'
import json, sys
out, code, name, rel, url, sha, size, notes = sys.argv[1:]
payload = {
    "versionCode": int(code),
    "versionName": name,
    "releasedAt": rel,
    "apkUrl": url,
    "sha256": sha,
    "sizeBytes": int(size),
    "notes": notes,
}
with open(out, "w", encoding="utf-8") as f:
    json.dump(payload, f, ensure_ascii=False, indent=2)
print(json.dumps(payload, ensure_ascii=False, indent=2))
PY

echo "==> Publishing GitHub Release ${TAG} on ${REPO}..."
if ! gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release create "$TAG" \
    --repo "$REPO" \
    --latest \
    --title "PLATA Android v${VER_NAME} (Build ${VER_CODE})" \
    --notes "$NOTES"
fi
gh release upload "$TAG" "$APK_OUT" --repo "$REPO" --clobber
gh release upload "$TAG" "$MANIFEST_OUT" --repo "$REPO" --clobber
gh release edit "$TAG" --repo "$REPO" --latest --title "PLATA Android v${VER_NAME} (Build ${VER_CODE})" --notes "$NOTES"

echo "==> Verifying live OTA manifest URL..."
curl --http1.1 -fsSL "https://github.com/${REPO}/releases/latest/download/plata-android-latest.json"
echo ""
echo "==> Android OTA Publish Complete: ${TAG}"
