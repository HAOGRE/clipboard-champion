#!/bin/zsh
set -euo pipefail
ROOT="${0:A:h}"
cd "$ROOT"
swift build -c release
APP="$ROOT/dist/Clipboard Champion.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
BIN="$(swift build --show-bin-path -c release)"
cp "$BIN/ClipboardChampion" "$APP/Contents/MacOS/ClipboardChampion"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleName</key><string>Clipboard Champion</string>
    <key>CFBundleDisplayName</key><string>Clipboard Champion</string>
    <key>CFBundleIdentifier</key><string>com.acpp.clipboardchampion</string>
    <key>CFBundleExecutable</key><string>ClipboardChampion</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP" >/dev/null
echo "Built $APP"
