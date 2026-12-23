#!/bin/bash
# Instala en este Mac la app que viene dentro del DMG.
#   instalar-mac.sh <carpeta de destino>
# Salida: 0 instalada · 2 la app está abierta · 3 sin permiso · 1 otro error.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/ui.sh"

DESTINO="${1:?Falta la carpeta de destino}"
DESTINO="${DESTINO%/}"
APP="gestor_descargas.app"

if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ]; then ARQ=AppleSilicon; else ARQ=Intel; fi
DMG="$(ls "$PROYECTO"/dist/GestorDescargas-*-"$ARQ".dmg 2>/dev/null | sort -V | tail -1)"
if [ -z "$DMG" ]; then
  echo "No hay DMG para $ARQ en app-movil/dist."
  echo "Créalo desde app-movil con: bash scripts/probar.sh && bash scripts/crear_dmg.sh"
  exit 1
fi

mkdir -p "$DESTINO" 2>/dev/null
[ -d "$DESTINO" ] && [ -w "$DESTINO" ] || { echo "Sin permiso para escribir en $DESTINO"; exit 3; }
if pgrep -f "$DESTINO/$APP/Contents/MacOS/" >/dev/null; then
  echo "La app está abierta desde $DESTINO."; exit 2
fi

MONTAJE="$(mktemp -d)"
NUEVA="$DESTINO/.$APP.nueva.$$"
limpiar() { hdiutil detach -quiet "$MONTAJE" 2>/dev/null; rm -rf "$NUEVA"; rmdir "$MONTAJE" 2>/dev/null; }
trap limpiar EXIT

echo "DMG: $DMG"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$MONTAJE" "$DMG" || exit 1
[ -d "$MONTAJE/$APP" ] || { echo "El DMG no contiene $APP"; exit 1; }
ditto "$MONTAJE/$APP" "$NUEVA" || exit 1
codesign --verify --deep --strict "$NUEVA" || { echo "La firma de la copia no es válida"; exit 1; }

# La versión anterior se aparta, y solo va a la Papelera cuando la nueva ya está.
VIEJA="$DESTINO/.$APP.anterior.$$"
if [ -e "$DESTINO/$APP" ]; then
  mv "$DESTINO/$APP" "$VIEJA" || exit 1
fi
if ! mv "$NUEVA" "$DESTINO/$APP"; then
  [ -e "$VIEJA" ] && mv "$VIEJA" "$DESTINO/$APP"
  echo "No se pudo colocar la versión nueva; se deja la anterior."
  exit 1
fi
if [ -e "$VIEJA" ]; then
  if mv "$VIEJA" "$HOME/.Trash/gestor_descargas $(date '+%Y-%m-%d %H.%M.%S').app" 2>/dev/null; then
    echo "La versión anterior está en la Papelera."
  else
    echo "La versión anterior quedó oculta en $VIEJA"
  fi
fi
echo "Instalada en $DESTINO/$APP"
