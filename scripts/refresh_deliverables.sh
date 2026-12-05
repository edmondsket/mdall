#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DELIVER="${1:-$ROOT/build/delivery}"
MAC_APP="$ROOT/build/macos/Build/Products/Release/mdAll.app"
APK="$ROOT/build/app/outputs/flutter-apk/app-release.apk"
VERSION="$(awk '/^version:/{print $2; exit}' "$ROOT/pubspec.yaml")"
BUILD_NAME="${VERSION%%+*}"
BUILD_NUMBER="${VERSION#*+}"
if [[ "$BUILD_NUMBER" == "$VERSION" ]]; then
  BUILD_NUMBER="0"
fi
ARTIFACT_VERSION="v${BUILD_NAME}-build.${BUILD_NUMBER}"
ANDROID_APK="$DELIVER/android/mdAll-Android-${ARTIFACT_VERSION}.apk"

if [[ ! -d "$MAC_APP" ]]; then
  echo "Missing macOS release app: $MAC_APP" >&2
  exit 1
fi

if [[ ! -f "$APK" ]]; then
  echo "Missing Android release APK: $APK" >&2
  exit 1
fi

# Never delete or overwrite an existing delivery folder or old artifacts.
if [[ -e "$DELIVER" || -L "$DELIVER" ]]; then
  echo "Output already exists; choose a new directory: $DELIVER" >&2
  exit 1
fi
mkdir -p "$(dirname "$DELIVER")"
mkdir "$DELIVER"
mkdir "$DELIVER/macOS" "$DELIVER/android"

ditto "$MAC_APP" "$DELIVER/macOS/mdAll.app"
cp "$APK" "$ANDROID_APK"
cp "$ROOT/README.md" "$DELIVER/PROJECT_README.md"

shasum -a 256 "$ANDROID_APK" > "$ANDROID_APK.sha256"

cat > "$DELIVER/RELEASE_MANIFEST.txt" <<EOF
app_name=mdAll
version=$BUILD_NAME
build_number=$BUILD_NUMBER
macos_bundle_id=com.mdall.app
android_application_id=com.mdall.app
macos_install_name=mdAll.app
macos_artifact=macOS/mdAll.app
android_artifact=android/$(basename "$ANDROID_APK")
generated_at=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
EOF
