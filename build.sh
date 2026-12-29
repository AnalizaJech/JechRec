#!/bin/bash
# Compila JechRec, lo firma, lo instala en Aplicaciones y lo abre
set -euo pipefail
cd "$(dirname "$0")"

xcodebuild -project JechRec.xcodeproj -target JechRec -configuration Release \
  SYMROOT="$PWD/build" OBJROOT="$PWD/build/obj" -quiet build

APP="build/Release/JechRec.app"
ID="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep -o '"Apple Development[^"]*"' | head -1 | tr -d '"' || true)}"
if [ -n "$ID" ]; then
  codesign --force --sign "$ID" "$APP"
  echo "Firmado con: $ID"
else
  echo "Sin certificado Apple Development: macOS puede pedir los permisos otra vez al recompilar."
fi

pkill -x JechRec || true
sleep 1
rm -rf /Applications/JechRec.app
ditto "$APP" /Applications/JechRec.app
open /Applications/JechRec.app
echo "Listo: JechRec 4.1 instalado en Aplicaciones"
