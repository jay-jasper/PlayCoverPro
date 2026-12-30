#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
PLAYTOOLS_BUILD="$BUILD_DIR/PlayTools"
PLAYCOVER_BUILD="$BUILD_DIR/PlayCover"
STAGE_DIR="$ROOT_DIR/PlayCover/Carthage/Build/PlayTools.xcframework/ios-arm64"

echo "==> [1/3] Building PlayTools (iOS arm64 + macOS AKInterface)..."
FASTLANE=1 xcodebuild \
  -project "$ROOT_DIR/PlayTools/PlayTools.xcodeproj" \
  -scheme PlayTools \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  BUILD_DIR="$PLAYTOOLS_BUILD" \
  build

echo "==> [2/3] Staging PlayTools.framework + AKInterface.bundle..."
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR"
cp -R "$PLAYTOOLS_BUILD/Release-iphoneos/PlayTools.framework" "$STAGE_DIR/PlayTools.framework"
mkdir -p "$STAGE_DIR/PlayTools.framework/PlugIns"
rm -rf "$STAGE_DIR/PlayTools.framework/PlugIns/AKInterface.bundle"
cp -R "$PLAYTOOLS_BUILD/Release/AKInterface.bundle" "$STAGE_DIR/PlayTools.framework/PlugIns/AKInterface.bundle"

echo "==> [3/3] Building PlayCover.app (macOS arm64)..."
FASTLANE=1 xcodebuild \
  -project "$ROOT_DIR/PlayCover/PlayCover.xcodeproj" \
  -scheme PlayCover \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  ENABLE_HARDENED_RUNTIME=NO \
  CODE_SIGNING_ALLOWED=YES \
  CODE_SIGN_IDENTITY="-" \
  DEVELOPMENT_TEAM="" \
  BUILD_DIR="$PLAYCOVER_BUILD" \
  build

APP_PATH="$PLAYCOVER_BUILD/Release/PlayCover.app"
echo "==> [4/4] Re-signing embedded frameworks & PlayCover.app for local launch..."
codesign --force --deep --sign - "$APP_PATH/Contents/Frameworks/Sparkle.framework"
codesign --force --deep --sign - "$APP_PATH/Contents/Frameworks/PlayTools.framework/PlugIns/AKInterface.bundle"
codesign --force --deep --sign - "$APP_PATH/Contents/Frameworks/PlayTools.framework"
codesign --force --deep --sign - "$APP_PATH"

echo "==> Build succeeded!"
echo "    PlayCover.app: $APP_PATH"
