#!/bin/sh
# Compila el panel + voz como app bundle: Nebu.app
set -e
cd "$(dirname "$0")/.."
APP="Nebu.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 panel/*.swift -o "$APP/Contents/MacOS/nebu-panel" \
  -framework AVFoundation -framework Carbon -framework Network -framework AppKit
cp panel/Info.plist "$APP/Contents/Info.plist"
if [ ! -f assets/AppIcon.icns ] && [ -f scripts/build-nebu-icon.py ]; then
  python3 scripts/build-nebu-icon.py >/dev/null 2>&1 || true
fi
if [ -f assets/AppIcon.icns ]; then
  cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
rm -rf "$APP/Contents/Resources/nebu"
cp -R nebu "$APP/Contents/Resources/nebu"
printf 'APPL????' > "$APP/Contents/PkgInfo"
# Firma estable con certificado local propio (si existe) para que macOS no vuelva a pedir permisos en cada compilación.
SIGN_ID="Dive Local Signing"
SIGN_KC="$PWD/.signing/dive.keychain-db"
if [ -f "$SIGN_KC" ] && security unlock-keychain -p dive "$SIGN_KC" >/dev/null 2>&1 \
   && codesign --force --sign "$SIGN_ID" --keychain "$SIGN_KC" "$APP" >/dev/null 2>&1; then
  :
else
  codesign --force --sign - "$APP" >/dev/null 2>&1 || true
fi
rm -rf Skydive.app Dive.app bin/skydive-panel bin/dive-panel
echo "OK: $APP"
