#!/bin/zsh
# Builds a release StorageSurf.app into ./build (and optionally copies it to /Applications with --install).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
APP="$ROOT/build/StorageSurf.app"
WORK="$ROOT/build/.work"

swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/StorageSurf"

rm -rf "$APP" "$WORK"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$WORK/AppIcon.iconset"
cp "$BIN" "$APP/Contents/MacOS/StorageSurf"

# Icon
swift scripts/make-icon.swift "$WORK/icon_1024.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$WORK/icon_1024.png" --out "$WORK/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$WORK/icon_1024.png" --out "$WORK/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>StorageSurf</string>
  <key>CFBundleDisplayName</key><string>StorageSurf</string>
  <key>CFBundleIdentifier</key><string>com.amurot.storagesurf</string>
  <key>CFBundleExecutable</key><string>StorageSurf</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null
rm -rf "$WORK"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/StorageSurf.app
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/StorageSurf.app"
fi
