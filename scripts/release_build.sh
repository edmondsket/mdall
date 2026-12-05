#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FLUTTER="${FLUTTER_BIN:-flutter}"
ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
DELIVER="${1:-$ROOT/build/delivery}"
ANALYZE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/mdall_app_analyze.XXXXXX")"
trap 'rm -rf -- "$ANALYZE_DIR"' EXIT

cd "$ROOT"

echo "==> Flutter tests"
"$FLUTTER" test

echo "==> Flutter analyzer"
"$FLUTTER" analyze --fatal-infos lib test

echo "==> macOS release build"
"$FLUTTER" build macos --release

echo "==> macOS release entitlement check"
MAC_APP="$ROOT/build/macos/Build/Products/Release/mdAll.app"
codesign -d --entitlements :- "$MAC_APP" 2>/dev/null > "$ANALYZE_DIR/mdall-release-entitlements.plist"
if grep -q "get-task-allow" "$ANALYZE_DIR/mdall-release-entitlements.plist"; then
  echo "Release app must not include get-task-allow entitlement" >&2
  exit 1
fi

echo "==> Android release APK build"
export ANDROID_HOME
export PATH="$ANDROID_HOME/platform-tools:$PATH"
"$FLUTTER" build apk --release

echo "==> Android APK badging check"
APK="$ROOT/build/app/outputs/flutter-apk/app-release.apk"
AAPT="$ANDROID_HOME/build-tools/$(ls "$ANDROID_HOME/build-tools" | sort -V | tail -1)/aapt"
"$AAPT" dump badging "$APK" > "$ANALYZE_DIR/mdall-apk-badging.txt"
grep -q "package: name='com.mdall.app'" "$ANALYZE_DIR/mdall-apk-badging.txt"
grep -q "application-label:'mdAll'" "$ANALYZE_DIR/mdall-apk-badging.txt"
grep -q "uses-feature-not-required: name='android.hardware.microphone'" "$ANALYZE_DIR/mdall-apk-badging.txt"
if grep -q "uses-implied-feature: name='android.hardware.microphone'" "$ANALYZE_DIR/mdall-apk-badging.txt"; then
  echo "Release APK must not require microphone hardware" >&2
  exit 1
fi

echo "==> Refresh external delivery folder"
"$ROOT/scripts/refresh_deliverables.sh" "$DELIVER"
