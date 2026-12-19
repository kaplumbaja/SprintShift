#!/bin/bash
# Builds "SprintShift Overlay.app" into overlay/helper/build/ and signs it.
# Signs with the "SprintShift Overlay Dev" certificate when it exists (macOS then keeps the
# permission to control Chrome across rebuilds), otherwise ad hoc. SIGN_IDENTITY overrides.
set -euo pipefail
cd "$(dirname "$0")/.."

IDENTITY="${SIGN_IDENTITY:-SprintShift Overlay Dev}"
APP="build/SprintShift Overlay.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/SprintShiftOverlay"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SprintShiftOverlay"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"
# VERSION=1.2.3 (from a release tag) goes into the app's version
if [ -n "${VERSION:-}" ]; then
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "$VERSION" "$APP/Contents/Info.plist"
fi

if [ "$IDENTITY" != "-" ] && security find-identity -p codesigning | grep -q "\"$IDENTITY\""; then
  codesign --force --options runtime --entitlements Resources/Overlay.entitlements --sign "$IDENTITY" "$APP"
  echo "Signed with \"$IDENTITY\"."
else
  codesign --force --options runtime --entitlements Resources/Overlay.entitlements --sign - "$APP"
  if [ "$IDENTITY" = "-" ]; then echo "Signed ad hoc."
  else echo "Signed ad hoc: no \"$IDENTITY\" certificate found. macOS will ask again for Chrome after each rebuild."; fi
fi
codesign --verify --strict "$APP"
echo "Built $APP"
