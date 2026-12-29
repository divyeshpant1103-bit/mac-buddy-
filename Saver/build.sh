#!/bin/sh
# Builds Music Sky.saver with a copy of your current sky, then opens it to install
set -e
cd "$(dirname "$0")"
OUT="build/Music Sky.saver"
RES="$OUT/Contents/Resources"
rm -rf build
mkdir -p "$OUT/Contents/MacOS" "$RES" build/src

# 1. Take a picture of your buddy, seated, in pyjamas
cp ../Sources/*.swift build/src/
sed -i '' 's/hour >= 21 || hour < 6/true/' build/src/MascotView.swift
awk '/MARK: - Start the app/ {
  print "if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == \"--buddy\" {"
  print "    let v = MascotView(frame: NSRect(x: 0, y: 0, width: 260, height: 300))"
  print "    v.sitting = true; v.pyjamas = true"
  print "    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!"
  print "    v.cacheDisplay(in: v.bounds, to: rep)"
  print "    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))"
  print "    exit(0)"
  print "}"
} {print}' ../Sources/main.swift > build/src/main.swift
swiftc build/src/*.swift -o build/snapshot
build/snapshot --buddy "$RES/buddy.png"

# 2. Copy your sky and download the covers
python3 - "$RES" <<'PY'
import json, os, shutil, subprocess, sys
res = sys.argv[1]
src = os.path.expanduser("~/Library/Application Support/DesktopBuddy/sky.json")
if not os.path.exists(src):
    sys.exit("No sky yet. Play some songs with Desktop Buddy running first.")
shutil.copy(src, res + "/sky.json")
for i, star in enumerate(json.load(open(src))["stars"]):
    link = (star.get("art") or "").replace("http://", "https://")
    if link.startswith("https://"):
        subprocess.run(["curl", "-sfL", "-m", "20", "-o", f"{res}/cover{i}.jpg", link])
PY

# Read the contribution graph from your public GitHub profile
python3 - "$RES" <<'PY'
import json, re, subprocess, sys
url = "https://github.com/users/divyeshpant1103-bit/contributions"
page = subprocess.run(["curl", "-sfL", "-m", "30", url], capture_output=True, text=True).stdout
dates = {}
for cell in re.findall(r"<td[^>]*data-date=[^>]*>", page):
    dates[re.search(r' id="([^"]+)"', cell).group(1)] = re.search(r'data-date="([^"]+)"', cell).group(1)
days = {}
for cell, count in re.findall(r'<tool-tip[^>]*for="([^"]+)"[^>]*>\s*([\d,]+) contribution', page):
    if cell in dates:
        days[dates[cell]] = int(count.replace(",", ""))
if not dates:
    sys.exit("Could not read GitHub, so the old screen saver is kept.")
json.dump(days, open(sys.argv[1] + "/heat.json", "w"))
print(sum(days.values()), "GitHub contributions found")
PY

# 3. Compile and sign the screen saver
swiftc -emit-library -module-name MusicSky -framework ScreenSaver MusicSkySaver.swift -o "$OUT/Contents/MacOS/MusicSky"
cat > "$OUT/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Music Sky</string>
  <key>CFBundleIdentifier</key><string>local.mascot.musicsky</string>
  <key>CFBundleExecutable</key><string>MusicSky</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>NSPrincipalClass</key><string>MusicSkyView</string>
</dict></plist>
PLIST
codesign --force --sign - "$OUT"
mkdir -p "$HOME/Library/Screen Savers"
rm -rf "$HOME/Library/Screen Savers/Music Sky.saver"
cp -R "$OUT" "$HOME/Library/Screen Savers/"
killall legacyScreenSaver 2>/dev/null || true
echo "Music Sky updated"
