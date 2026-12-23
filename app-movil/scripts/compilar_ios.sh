#!/usr/bin/env bash
# Empaqueta el motor Python para iOS y compila la app (Release, firmada).
# Antes de volver a compilar para Mac hay que ejecutar scripts/probar.sh.
set -euo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ"

rm -rf build/serious_python build/site-packages
export SERIOUS_PYTHON_APP="$RAIZ/build/serious_python/ios"
unset SERIOUS_PYTHON_SITE_PACKAGES
dart run serious_python:main package python -p iOS \
  -r yt-dlp==2026.12.12 -r pycryptodomex -r certifi -r yt-dlp-ejs==0.9.0

# El paso anterior no pasa las dependencias al paquete Swift del plugin, asi
# que se repite la preparacion indicando donde estan.
DARWIN="$(ls -d "$HOME"/.pub-cache/hosted/pub.dev/serious_python_darwin-*/darwin | sort -V | tail -1)"
export SERIOUS_PYTHON_SITE_PACKAGES="$RAIZ/build/site-packages"
export SP_NATIVE_SET="$(/bin/sh "$DARWIN/prepare_spm.sh" ios | tail -1)"

RECURSOS="$DARWIN/serious_python_darwin/Sources/serious_python_darwin/Resources"
[ -d "$RECURSOS/site-packages/yt_dlp" ] || { echo "ERROR: yt-dlp no entro en el paquete" >&2; exit 1; }

# GD_DISPOSITIVOS="udid udid": registra esos aparatos y renueva la firma
# (flutter compila para un destino generico y no lo hace).
if [ -n "${GD_DISPOSITIVOS:-}" ]; then
  flutter build ios --release --config-only
  for udid in $GD_DISPOSITIVOS; do
    xcodebuild -quiet -workspace ios/Runner.xcworkspace -scheme Runner \
      -configuration Release -destination "id=$udid" \
      -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
  done
fi

flutter build ios --release "$@"

# IPA firmado (solo instalable en los aparatos registrados en el equipo).
VERSION="$(grep '^version:' pubspec.yaml | sed -E 's/version: *([^+]*).*/\1/')"
TMP="$(mktemp -d)"
mkdir -p dist "$TMP/Payload"
ditto build/ios/iphoneos/Runner.app "$TMP/Payload/Runner.app"
[ -f "dist/GestorDescargas-$VERSION.ipa" ] && mv "dist/GestorDescargas-$VERSION.ipa" "$TMP/anterior.ipa"
(cd "$TMP" && zip -qry "$RAIZ/dist/GestorDescargas-$VERSION.ipa" Payload)
echo "dist/GestorDescargas-$VERSION.ipa"
