#!/bin/zsh
# Build "AIPlate.app".
#
#   ./build.sh               build into build/
#   ./build.sh --install     …and copy to ~/Applications
#   ./build.sh --zip         …and write dist/AIPlate-macOS.zip + .sha256 (updater asset)
#   ./build.sh --dmg         …and write dist/AIPlate-macOS.dmg + .sha256 (download for humans)
#
# Environment:
#   VERSION=1.2.3            app version (default: contents of VERSION)
#   UNIVERSAL=1              build arm64 + x86_64
#   UPDATE_REPO=owner/repo   GitHub repo the in-app updater checks (default below)
#   SIGN_IDENTITY="Developer ID Application: …"   real signing (default: ad-hoc)
#   NOTARIZE=1 + APPLE_ID, APPLE_TEAM_ID, APPLE_APP_PASSWORD   notarize + staple (needs SIGN_IDENTITY)
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${VERSION:-$(cat VERSION)}"
UPDATE_REPO="${UPDATE_REPO:-JIRAYUTRPY/AIPlate}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
APP_NAME="AIPlate"
APP="build/$APP_NAME.app"
ZIP_NAME="AIPlate-macOS.zip"

INSTALL=0; ZIP=0; DMG=0
for a in "$@"; do
  case "$a" in
    --install) INSTALL=1 ;;
    --zip) ZIP=1 ;;
    --dmg) DMG=1 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
else
  ARCH_FLAGS=()
fi
swift build -c release "${ARCH_FLAGS[@]}"
BIN="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)/AIPlate"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AIPlate"
[[ -f AppIcon.icns ]] && cp AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>local.aiplate</string>
  <key>CFBundleExecutable</key><string>AIPlate</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Opens Terminal or iTerm to resume AI coding sessions.</string>
  <key>UpdateRepository</key><string>$UPDATE_REPO</string>
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
else
  codesign --force --sign - "$APP"
fi
codesign --verify --deep "$APP"
echo "Built $APP ($VERSION, build $BUILD_NUMBER)"

if [[ "$ZIP" == "1" ]]; then
  mkdir -p dist
  rm -f "dist/$ZIP_NAME" "dist/$ZIP_NAME.sha256"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "dist/$ZIP_NAME"
  if [[ "${NOTARIZE:-0}" == "1" ]]; then
    xcrun notarytool submit "dist/$ZIP_NAME" --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" \
      --password "$APPLE_APP_PASSWORD" --wait
    xcrun stapler staple "$APP"
    rm -f "dist/$ZIP_NAME"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "dist/$ZIP_NAME"
  fi
  (cd dist && shasum -a 256 "$ZIP_NAME" > "$ZIP_NAME.sha256")
  echo "Packaged dist/$ZIP_NAME ($(cut -c1-16 "dist/$ZIP_NAME.sha256")…)"
fi

if [[ "$DMG" == "1" ]]; then
  DMG_NAME="AIPlate-macOS.dmg"
  mkdir -p dist
  STAGE="$(mktemp -d)"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  rm -f "dist/$DMG_NAME" "dist/$DMG_NAME.sha256"
  hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "dist/$DMG_NAME" >/dev/null
  rm -rf "$STAGE"
  if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "dist/$DMG_NAME"
    if [[ "${NOTARIZE:-0}" == "1" ]]; then
      xcrun notarytool submit "dist/$DMG_NAME" --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" \
        --password "$APPLE_APP_PASSWORD" --wait
      xcrun stapler staple "dist/$DMG_NAME"
    fi
  fi
  (cd dist && shasum -a 256 "$DMG_NAME" > "$DMG_NAME.sha256")
  echo "Packaged dist/$DMG_NAME"
fi

if [[ "$INSTALL" == "1" ]]; then
  mkdir -p ~/Applications
  rm -rf ~/Applications/"$APP_NAME.app"
  cp -R "$APP" ~/Applications/
  echo "Installed to ~/Applications/$APP_NAME.app"
fi
