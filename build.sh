#!/bin/bash
# Compila l'app e crea il bundle Drivy.app (con icone)
set -euo pipefail
cd "$(dirname "$0")"

APP="Drivy.app"
EXE="Drivy"

echo "==> Pulizia build precedente"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> Info.plist"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Drivy</string>
    <key>CFBundleDisplayName</key><string>Drivy</string>
    <key>CFBundleIdentifier</key><string>com.jckft.drivy</string>
    <key>CFBundleExecutable</key><string>Drivy</string>
    <key>CFBundleIconFile</key><string>Drivy</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

echo "==> Copia icone e suono nelle Resources"
cp Drivy.icns "$APP/Contents/Resources/Drivy.icns"
cp menubar.png "$APP/Contents/Resources/menubar.png"
# Suoni: "Funk" = smontaggio riuscito, "Basso" = fallimento (dalla libreria di sistema)
cp /System/Library/Sounds/Funk.aiff "$APP/Contents/Resources/Funk.aiff"
cp /System/Library/Sounds/Basso.aiff "$APP/Contents/Resources/Basso.aiff"

echo "==> Compilazione Swift"
swiftc -O main.swift \
    -o "$APP/Contents/MacOS/$EXE" \
    -framework Cocoa -framework SwiftUI -framework DiskArbitration -framework ServiceManagement \
    -framework IOKit -framework UserNotifications -framework CoreAudio -framework AudioToolbox

echo "==> Firma ad-hoc (per login item e Gatekeeper locale)"
codesign --force --sign - "$APP"

echo "==> Fatto: $(pwd)/$APP"
echo "    Avvia con:  open \"$APP\""
