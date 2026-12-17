#!/bin/zsh
set -euo pipefail

TAG=${1:-}
BUILD_NUMBER=${2:-}
if [[ ! $TAG =~ '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' ||
      ! $BUILD_NUMBER =~ '^[1-9][0-9]*$' || -z ${3:-} ]]; then
  echo '用法：zsh Source/package-release.sh vX.Y.Z 构建号 输出目录' >&2
  exit 1
fi
if [[ $(uname -m) != arm64 ]]; then
  echo '请在 Apple Silicon Mac 上构建发布包。' >&2
  exit 1
fi

SOURCE_DIR=${0:A:h}
VERSION=${TAG#v}
OUTPUT_DIR=${3:A}
ARCHIVE="Jots-$VERSION-macos-arm64.zip"
STAGING=$(mktemp -d)
trap 'rm -r -- "$STAGING"' EXIT

cd "$SOURCE_DIR"
npm --prefix Markdown ci
npm --prefix Markdown run build
node Tests/editor-regression.cjs
node Tests/ime-regression.cjs
python3 Tests/window-regression.py
xcrun swiftc -swift-version 5 -framework Cocoa -framework WebKit -module-cache-path "$STAGING/module-cache" Tests/webkit-editor-regression.swift -o "$STAGING/webkit-editor-regression"
"$STAGING/webkit-editor-regression" Resources/editor.html

JOTS_VERSION=$VERSION JOTS_BUILD_NUMBER=$BUILD_NUMBER JOTS_APP_DIR=$STAGING zsh build.sh
ditto -c -k --keepParent "$STAGING/随手记.app" "$STAGING/$ARCHIVE"
ditto -x -k "$STAGING/$ARCHIVE" "$STAGING/check"

APP="$STAGING/check/随手记.app"
PLIST="$APP/Contents/Info.plist"
[[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST") == "$VERSION" ]]
[[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST") == "$BUILD_NUMBER" ]]
[[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST") == com.anriy.suishouji ]]
[[ $(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PLIST") == 13.0 ]]
[[ $(lipo -archs "$APP/Contents/MacOS/Suishouji") == arm64 ]]
codesign --verify --deep --strict --verbose=2 "$APP"
for RESOURCE in AppIcon.icns AppIcon.png editor.html gfm.js GFM-LICENSES.txt; do
  [[ -s "$APP/Contents/Resources/$RESOURCE" ]]
done

mkdir -p "$OUTPUT_DIR"
cd "$STAGING"
shasum -a 256 "$ARCHIVE" > SHA256SUMS.txt
mv -f -- "$ARCHIVE" SHA256SUMS.txt "$OUTPUT_DIR/"
