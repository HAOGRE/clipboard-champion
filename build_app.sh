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

# Copy any SwiftPM resource bundles defensively into Contents/Resources/
setopt nullglob
for bundle in "$BIN"/*.bundle; do
    cp -R "$bundle" "$APP/Contents/Resources/"
done
unsetopt nullglob
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleName</key><string>Clipboard Champion</string>
    <key>CFBundleDisplayName</key><string>Clipboard Champion</string>
    <key>CFBundleIdentifier</key><string>com.acpp.clipboardchampion</string>
    <key>CFBundleExecutable</key><string>ClipboardChampion</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.4.0</string>
    <key>CFBundleVersion</key><string>6</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application:/{print $2; exit}')"
if [[ -z "$SIGN_IDENTITY" ]]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development:/{print $2; exit}')"
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
echo "Signing with: $SIGN_IDENTITY"
# Notarization needs the hardened runtime and a secure timestamp: RELEASE=1 ./build_app.sh
SIGN_OPTIONS=(--options runtime)
[[ -n "${RELEASE:-}" ]] && SIGN_OPTIONS+=(--timestamp)
codesign --force --deep $SIGN_OPTIONS --sign "$SIGN_IDENTITY" "$APP" >/dev/null
codesign --verify --deep --strict "$APP"
echo "Built and verified $APP"
