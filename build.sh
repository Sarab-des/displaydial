#!/bin/bash
# Builds DisplayDial.app (Apple Silicon, macOS 13+) into ./build
set -euo pipefail
cd "$(dirname "$0")"
APP="build/DisplayDial.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS"
swiftc -O -parse-as-library -target arm64-apple-macos13.0 DisplayDial.swift -o "$APP/Contents/MacOS/DisplayDial"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>DisplayDial</string>
<key>CFBundleIdentifier</key><string>io.github.sarab-des.displaydial</string>
<key>CFBundleName</key><string>DisplayDial</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign -s - --force "$APP"
echo "Built $APP"
