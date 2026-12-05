#!/bin/bash
set -e
cd "$(dirname "$0")"
APP="$HOME/psvr-kino/PSVR Welt.app"
mkdir -p "$APP/Contents/MacOS"
# Alle Swift-Dateien direkt in welt/ (neue Bereichsdateien wie Objekte_Bildschirm.swift kommen automatisch mit)
swiftc -O *.swift -o "$APP/Contents/MacOS/PSVRWelt" -framework SceneKit -framework SpriteKit -framework Speech -framework AVFoundation -framework Carbon -framework CoreAudio -framework AudioToolbox -framework Metal -framework MetalKit -framework ScreenCaptureKit -framework CoreMedia -framework CoreVideo
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.psvr.welt</string>
<key>CFBundleName</key><string>PSVR Welt</string>
<key>CFBundleExecutable</key><string>PSVRWelt</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSMicrophoneUsageDescription</key><string>Damit du der Welt per Sprache sagen kannst, was gebaut werden soll.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Wandelt deine Sprache in Text um.</string>
<key>NSScreenCaptureUsageDescription</key><string>Zeigt deinen Mac-Bildschirm auf dem Fernseher in der Welt.</string>
</dict></plist>
PL
# Feste Signatur (Apple-Development-Zertifikat), damit macOS Mikrofon-/Spracherlaubnis über Neubauten hinweg behält.
# Ad-hoc-Signatur (-) ändert sich bei jedem Bau und löst die Abfragen jedes Mal neu aus.
ID=$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${ID:--}" "$APP"
echo "Fertig: $APP"
