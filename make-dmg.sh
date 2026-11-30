#!/bin/zsh
# Builds the app and packages it as build/HealthyPops-<version>.dmg
# with an /Applications shortcut for drag-to-install, plus build/HealthyPops.zip
# (+ .sha256) for install.sh.
#   ./make-dmg.sh 1.2.0
set -euo pipefail
cd "$(dirname "$0")"

export VERSION="${1:-${VERSION:-dev}}"
./build.sh

STAGE="build/dmg"
DMG="build/HealthyPops-${VERSION}.dmg"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "build/Healthy Pops.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

hdiutil create -volname "Healthy Pops" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"
echo "Created $DMG"

# Zip for the curl installer (install.sh) and in-app updates.
ZIP="build/HealthyPops.zip"
rm -f "$ZIP" "$ZIP.sha256"
ditto -c -k --keepParent "build/Healthy Pops.app" "$ZIP"
(cd build && shasum -a 256 HealthyPops.zip > HealthyPops.zip.sha256)
echo "Created $ZIP"
