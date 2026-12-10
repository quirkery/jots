#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
VERSION=${JOTS_VERSION:-0.0.1}
BUILD_NUMBER=${JOTS_BUILD_NUMBER:-1}
if [[ ! $VERSION =~ '^[0-9]+\.[0-9]+\.[0-9]+$' || ! $BUILD_NUMBER =~ '^[1-9][0-9]*$' ]]; then
  echo 'JOTS_VERSION 须为 X.Y.Z，JOTS_BUILD_NUMBER 须为正整数。' >&2
  exit 1
fi
APP="${JOTS_APP_DIR:-$PWD/dist}/随手记.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" .build/module-cache
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos13.0" -O -module-cache-path "$PWD/.build/module-cache" -framework Cocoa -framework WebKit -framework SwiftUI -framework Carbon Sources/main.swift -o "$APP/Contents/MacOS/Suishouji"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/AppIcon.png "$APP/Contents/Resources/AppIcon.png"
cp Resources/editor.html Resources/gfm.js Resources/GFM-LICENSES.txt "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>随手记</string>
<key>CFBundleDisplayName</key><string>随手记</string>
<key>CFBundleIdentifier</key><string>com.anriy.suishouji</string>
<key>CFBundleExecutable</key><string>Suishouji</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP"
echo "构建完成：$APP"
