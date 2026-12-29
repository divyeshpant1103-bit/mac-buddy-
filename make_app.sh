#!/bin/bash
# Builds Buddy.app from Mascot.swift and puts it in your Applications folder
set -e
cd "$(dirname "$0")"

APP="$HOME/Applications/Buddy.app"
mkdir -p "$APP/Contents/MacOS"
swiftc Mascot.swift -o "$APP/Contents/MacOS/Buddy"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Buddy</string>
    <key>CFBundleIdentifier</key><string>local.mascot.buddy</string>
    <key>CFBundleExecutable</key><string>Buddy</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSUIElement</key><true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>Buddy reads the current song and checks your study tab.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
pkill -x mascot 2>/dev/null || true
pkill -x Buddy 2>/dev/null || true
sleep 1
open "$APP"
echo "Done. Buddy is in $APP"
