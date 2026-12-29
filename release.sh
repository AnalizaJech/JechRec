#!/bin/bash
# Genera dist/JechRec.dmg para publicarlo en GitHub Releases
set -euo pipefail
cd "$(dirname "$0")"

xcodebuild -project JechRec.xcodeproj -target JechRec -configuration Release \
  SYMROOT="$PWD/build" OBJROOT="$PWD/build/obj" ONLY_ACTIVE_ARCH=NO -quiet build

STAGE="$(mktemp -d)"
ditto build/Release/JechRec.app "$STAGE/JechRec.app"
# Firma local: no incluye tu correo ni tu certificado personal
codesign --force --sign - "$STAGE/JechRec.app"
ln -s /Applications "$STAGE/Applications"

mkdir -p dist
hdiutil create -volname "JechRec" -srcfolder "$STAGE" -ov -format UDZO dist/JechRec.dmg
rm -rf "$STAGE"
echo "Listo: dist/JechRec.dmg"
