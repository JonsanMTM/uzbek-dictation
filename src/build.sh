#!/bin/bash
# RubaiSTT Dictation — native macOS ilovasini build qiladi.
# TinyASR statik kutubxonasi tayyor holda: vendor/tinyasr/libtinyasr.a
set -e
SRC="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SRC/.." && pwd)"
LIB="$ROOT/vendor/tinyasr"
APP="${1:-$HOME/Applications/RubaiSTT Dictation.app}"   # ixtiyoriy: boshqa joyga yig'ish

echo "[1/3] Swift kompilyatsiya + linking..."
swiftc -O -target arm64-apple-macosx13.0 -parse-as-library "$SRC/engine.swift" "$SRC/dictate.swift" \
    -import-objc-header "$SRC/Bridging.h" -I"$LIB" -Xcc -I"$LIB" \
    "$LIB/libtinyasr.a" \
    -framework Foundation -framework AVFoundation -framework AppKit \
    -framework CoreGraphics -framework Carbon -framework ApplicationServices \
    -o "$SRC/RubaiSTTDictation"

echo "[2/3] .app bundle..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$SRC/RubaiSTTDictation" "$APP/Contents/MacOS/RubaiSTTDictation"
cp "$LIB/LICENSE" "$APP/Contents/Resources/TinyASR-LICENSE"
cp "$ROOT/vendor/silero-vad-LICENSE" "$APP/Contents/Resources/"
cp "$ROOT/assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>RubaiSTT Dictation</string>
    <key>CFBundleDisplayName</key><string>RubaiSTT Dictation</string>
    <key>CFBundleIdentifier</key><string>com.rubaistt.dictation</string>
    <key>CFBundleVersion</key><string>2.0</string>
    <key>CFBundleShortVersionString</key><string>2.0</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleExecutable</key><string>RubaiSTTDictation</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSMicrophoneUsageDescription</key><string>Ovozingizni matnga o'girish uchun mikrofon kerak.</string>
</dict>
</plist>
PLIST

echo "[3/3] Ad-hoc imzolash..."
xattr -cr "$APP" 2>/dev/null || true
codesign --force --deep --sign - --entitlements "$SRC/entitlements.plist" "$APP" 2>/dev/null \
    || codesign --force --deep --sign - "$APP"

echo "Tayyor: $APP"
