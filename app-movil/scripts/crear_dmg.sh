#!/usr/bin/env bash
# Crea un DMG por arquitectura en dist/ a partir de la compilacion Release
# universal (antes: bash scripts/probar.sh, que empaqueta el motor Python).
set -euo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ"
flutter build macos --release > /dev/null
UNIVERSAL="build/macos/Build/Products/Release/gestor_descargas.app"
VERSION="$(grep '^version:' pubspec.yaml | sed -E 's/version: *([^+]*).*/\1/')"
mkdir -p dist

# Conserva los permisos (entitlements) y opciones que ya tenia cada firma.
firmar() { codesign --force --sign - --preserve-metadata=entitlements,flags "$1"; }

for par in arm64:AppleSilicon x86_64:Intel; do
  arq="${par%:*}"; nombre="${par#*:}"
  montaje="$(mktemp -d)"
  app="$montaje/gestor_descargas.app"
  ditto "$UNIVERSAL" "$app"

  # Primero cada binario suelto...
  while IFS= read -r -d '' f; do
    arqs="$(lipo -archs "$f" 2>/dev/null)" || continue
    case "$arqs" in
      *" "*) lipo -thin "$arq" "$f" -output "$f.thin"
             cat "$f.thin" > "$f"; rm "$f.thin" ;;
    esac
    firmar "$f"
  done < <(find "$app" -type f -print0)
  # ...luego los paquetes, de dentro hacia fuera, y por ultimo la app.
  while IFS= read -r -d '' d; do firmar "$d"; done \
    < <(find "$app/Contents" -depth -type d \( -name '*.framework' -o -name '*.bundle' \) -print0)
  firmar "$app"
  codesign --verify --deep --strict "$app"

  cp -R licencias "$montaje/Licencias"
  ln -s /Applications "$montaje/Applications"
  dmg="dist/GestorDescargas-$VERSION-$nombre.dmg"
  rm -f "$dmg"
  hdiutil create -quiet -volname "Gestor de Descargas" -srcfolder "$montaje" -format ULFO "$dmg"
  echo "$dmg  app: $(du -sh "$app" | cut -f1)  dmg: $(du -h "$dmg" | cut -f1)"
  rm -rf "$montaje"
done
