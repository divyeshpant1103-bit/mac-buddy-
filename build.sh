#!/bin/sh
# Builds "Desktop Buddy.app", installs it in ~/Applications and opens it
cd "$(dirname "$0")" || exit 1

APP="build/Desktop Buddy.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.iconset

swiftc -target $(uname -m)-apple-macos$(sw_vers -productVersion) Sources/*.swift -o "$APP/Contents/MacOS/mascot" || exit 1
cp Info.plist "$APP/Contents/Info.plist"

# Draw the icon from the mascot itself
"$APP/Contents/MacOS/mascot" --icon build/AppIcon.iconset &&
    iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP"

pkill -x mascot
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Desktop Buddy.app"
cp -R "$APP" "$HOME/Applications/" || exit 1
sleep 1
open "$HOME/Applications/Desktop Buddy.app"
echo "Installed in ~/Applications"
