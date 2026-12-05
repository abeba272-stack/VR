#!/bin/bash
# Baut "PSVR Fixbild.app" in ~/psvr-kino
set -e
cd "$(dirname "$0")"
APP="$HOME/psvr-kino/PSVR Fixbild.app"
mkdir -p "$APP/Contents/MacOS"
swiftc -O main.swift -o "$APP/Contents/MacOS/PSVRFixbild" -framework ScreenCaptureKit -framework Carbon
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.psvr.fixbild</string>
<key>CFBundleName</key><string>PSVR Fixbild</string>
<key>CFBundleExecutable</key><string>PSVRFixbild</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PL
codesign --force --sign - "$APP"
echo "Fertig: $APP"
