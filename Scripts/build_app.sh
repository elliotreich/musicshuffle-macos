#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(<"$ROOT/VERSION")"
BUILD_DIR="$(swift build -c release --package-path "$ROOT" --show-bin-path)"
SIGNING_IDENTITY="${MUSICSHUFFLE_SIGNING_IDENTITY:--}"
TEAM_ID="${MUSICSHUFFLE_TEAM_ID:-}"
if [[ "$SIGNING_IDENTITY" != "-" && -z "$TEAM_ID" ]]; then
  TEAM_ID="$(security find-certificate -c "$SIGNING_IDENTITY" -p \
    | openssl x509 -noout -subject -nameopt multiline \
    | sed -nE 's/^ *organizationalUnitName *= *([A-Z0-9]{10})$/\1/p' || true)"
fi
if [[ "$SIGNING_IDENTITY" != "-" && ! "$TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]; then
  echo 'Set MUSICSHUFFLE_TEAM_ID to the Apple Team ID for this signing identity.' >&2
  exit 1
fi
APP_DIR="$ROOT/outputs/MusicShuffle.app"
ICONSET_DIR="$ROOT/work/MusicShuffle.iconset"
WIDGET_DIR="$APP_DIR/Contents/PlugIns/MusicShuffleWidget.appex"

swift build -c release --package-path "$ROOT"
mkdir -p "$ROOT/work"
swift "$ROOT/Scripts/make_icon.swift" "$ROOT/work/musicshuffle-icon-master.png"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$ROOT/work/musicshuffle-icon-master.png" --out "$ICONSET_DIR/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$ROOT/work/musicshuffle-icon-master.png" --out "$ICONSET_DIR/icon_${size}x${size}@2x.png" >/dev/null
done
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BUILD_DIR/MusicShuffle" "$APP_DIR/Contents/MacOS/MusicShuffle"
chmod +x "$APP_DIR/Contents/MacOS/MusicShuffle"
cp "$ROOT/Preview/index.html" "$APP_DIR/Contents/Resources/Preview.html"
iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/AppIcon.icns"

cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>MusicShuffle</string>
  <key>CFBundleIdentifier</key><string>com.elliotreich.MusicShuffle</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundleName</key><string>MusicShuffle</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>com.elliotreich.MusicShuffle</string>
    <key>CFBundleURLSchemes</key><array><string>musicshuffle</string></array>
  </dict></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleMusicUsageDescription</key><string>MusicShuffle needs access to your Apple Music library to find and play your next song.</string>
</dict></plist>
PLIST

mkdir -p "$WIDGET_DIR/Contents/MacOS"
cat > "$WIDGET_DIR/Contents/Info.plist" <<'WIDGET_PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>MusicShuffleWidget</string>
  <key>CFBundleIdentifier</key><string>com.elliotreich.MusicShuffle.widget</string>
  <key>CFBundleName</key><string>MusicShuffleWidget</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>NSExtension</key><dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
    <key>NSExtensionPrincipalClass</key><string>MusicShuffleWidget.MusicShuffleWidgetBundle</string>
  </dict>
</dict></plist>
WIDGET_PLIST

SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.0" -sdk "$SDK_PATH" \
  -module-name MusicShuffleWidget -framework SwiftUI -framework WidgetKit \
  -o "$WIDGET_DIR/Contents/MacOS/MusicShuffleWidget" \
  "$ROOT/WidgetSources/MusicShuffleWidget.swift"
chmod +x "$WIDGET_DIR/Contents/MacOS/MusicShuffleWidget"

HOST_PLIST="$APP_DIR/Contents/Info.plist"
WIDGET_PLIST="$WIDGET_DIR/Contents/Info.plist"
for plist in "$HOST_PLIST" "$WIDGET_PLIST"; do
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$plist"
  plutil -replace CFBundleVersion -string "$VERSION" "$plist"
  plutil -lint "$plist"
done

SIGN_OPTIONS=()
WIDGET_ENTITLEMENTS="$ROOT/work/MusicShuffleWidget.entitlements"
rm -f "$WIDGET_ENTITLEMENTS"
plutil -create xml1 "$WIDGET_ENTITLEMENTS"
/usr/libexec/PlistBuddy -c 'Add :com.apple.security.app-sandbox bool true' "$WIDGET_ENTITLEMENTS"

if [[ "$SIGNING_IDENTITY" != "-" ]]; then
  APP_GROUP="$TEAM_ID.app.musicshuffle"
  HOST_ENTITLEMENTS="$ROOT/work/MusicShuffle.entitlements"
  rm -f "$HOST_ENTITLEMENTS"
  plutil -create xml1 "$HOST_ENTITLEMENTS"
  for entitlements in "$HOST_ENTITLEMENTS" "$WIDGET_ENTITLEMENTS"; do
    /usr/libexec/PlistBuddy -c 'Add :com.apple.security.application-groups array' "$entitlements"
    /usr/libexec/PlistBuddy -c "Add :com.apple.security.application-groups:0 string $APP_GROUP" "$entitlements"
  done
  for plist in "$HOST_PLIST" "$WIDGET_PLIST"; do
    plutil -insert MusicShuffleAppGroupIdentifier -string "$APP_GROUP" "$plist"
  done
  SIGN_OPTIONS=(--options runtime --timestamp)
  HOST_OPTIONS=(--entitlements "$HOST_ENTITLEMENTS")
else
  HOST_OPTIONS=()
fi

/usr/bin/xattr -cr "$APP_DIR"
codesign --force --sign "$SIGNING_IDENTITY" "${SIGN_OPTIONS[@]}" --entitlements "$WIDGET_ENTITLEMENTS" "$WIDGET_DIR"
codesign --force --sign "$SIGNING_IDENTITY" "${SIGN_OPTIONS[@]}" "${HOST_OPTIONS[@]}" "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
if [[ "$SIGNING_IDENTITY" != "-" ]]; then
  for bundle in "$APP_DIR" "$WIDGET_DIR"; do
    actual_team="$(codesign -dv --verbose=4 "$bundle" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
    if [[ "$actual_team" != "$TEAM_ID" ]]; then
      echo "Expected team $TEAM_ID for $bundle, found $actual_team." >&2
      exit 1
    fi
  done
fi
echo "Built $APP_DIR"
