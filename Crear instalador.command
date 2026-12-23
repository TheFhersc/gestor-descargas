#!/bin/bash
# Doble clic una sola vez: crea «Gestor de Descargas - Instalar.app» en esta
# carpeta. Repítelo si mueves la carpeta o cambia la mini app.
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")" && pwd)"
APP="$RAIZ/Gestor de Descargas - Instalar.app"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Falta Xcode. Instálalo desde la App Store, ábrelo una vez y repite."
  exit 1
fi

echo "==> Compilando la mini app…"
xcrun swiftc -O -parse-as-library -target "$(uname -m)-apple-macos14.0" \
  -o "$TMP/Instalador" "$RAIZ/herramientas/Instalador.swift"

echo "==> Armando la app…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$TMP/icono.iconset"
cp "$TMP/Instalador" "$APP/Contents/MacOS/Instalador"

ICONO="$RAIZ/app-movil/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png"
for t in 16 32 128 256 512; do
  sips -z $t $t "$ICONO" --out "$TMP/icono.iconset/icon_${t}x${t}.png" >/dev/null
  sips -z $((t * 2)) $((t * 2)) "$ICONO" --out "$TMP/icono.iconset/icon_${t}x${t}@2x.png" >/dev/null
done
iconutil -c icns "$TMP/icono.iconset" -o "$APP/Contents/Resources/icono.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Instalador</string>
  <key>CFBundleIdentifier</key><string>local.gestor-descargas.instalar</string>
  <key>CFBundleName</key><string>Instalar Gestor de Descargas</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>icono</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
# La ruta va aparte para que un «&» en el nombre de la carpeta no rompa el plist.
/usr/libexec/PlistBuddy -c "Add :Raiz string $RAIZ" "$APP/Contents/Info.plist"

codesign --force --sign - "$APP" >/dev/null 2>&1

echo "Lista: $APP"
open -R "$APP"
