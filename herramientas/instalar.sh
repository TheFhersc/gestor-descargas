#!/bin/bash
# Compila e instala Descarga+. Lo usa la mini app, pero también vale
# desde la Terminal:
#   instalar.sh aparatos          lista los iPhone y iPad disponibles
#   instalar.sh mac               crea los .dmg e instala la app en este Mac
#   instalar.sh ios <udid>…       compila, firma e instala en esos aparatos
#   instalar.sh ipa               crea el .ipa sin firmar, para compartir
#   instalar.sh todo [<udid>…]    las tres cosas
# Salida: 0 bien · 3 falta configurar la firma de Apple · otro, error.
set -euo pipefail

HERRAMIENTAS="$(cd "$(dirname "$0")" && pwd)"
RAIZ="$(cd "$HERRAMIENTAS/.." && pwd)"
PROYECTO="$RAIZ/app-movil"
SALIDA="$RAIZ/Instaladores"
DEPENDENCIAS=(-r yt-dlp==2026.12.12 -r pycryptodomex -r certifi -r yt-dlp-ejs==0.9.0)
APP_MAC="Descarga+.app"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Abierto desde una app, el PATH es mínimo.
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/flutter/bin:$HOME/development/flutter/bin"
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8

paso() { echo "PASO: $*"; }
fallar() { echo "ERROR: $*"; exit 1; }

necesita_flutter() {
  command -v flutter >/dev/null && return
  local ruta
  ruta="$(/bin/zsh -ilc 'command -v flutter' 2>/dev/null | tail -1)"
  [ -x "$ruta" ] || fallar "No se encontró Flutter. Instálalo y vuelve a intentarlo."
  export PATH="$PATH:$(dirname "$ruta")"
}

version() { sed -nE 's/^version: *([^+ ]*).*/\1/p' "$PROYECTO/pubspec.yaml"; }

aparatos() {
  xcrun devicectl list devices --json-output "$TMP/aparatos.json" >/dev/null 2>&1 || return 1
  /usr/bin/python3 -I - "$TMP/aparatos.json" <<'PY'
import json, re, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    h = d.get("hardwareProperties", {})
    c = d.get("connectionProperties", {})
    via = {"wired": "cable", "localNetwork": "Wi-Fi"}.get(c.get("transportType"))
    if (h.get("reality") != "physical" or h.get("deviceType") not in ("iPhone", "iPad")
            or c.get("pairingState") != "paired" or c.get("tunnelState") == "unavailable"
            or not via):
        continue
    nombre = d.get("deviceProperties", {}).get("name", "Sin nombre").replace("|", " ")
    nombre = re.sub(r"^\W+", "", nombre).strip()
    print("|".join([h["udid"], nombre, h["deviceType"], via]))
PY
}

# Empaqueta el motor Python y lo deja donde lo busca el paquete de Swift.
# Mac e iOS usan la misma carpeta, así que se repite antes de cada compilación.
empaquetar() {
  local plataforma="$1" destino="$2"
  cd "$PROYECTO"
  rm -rf build/serious_python build/site-packages
  SERIOUS_PYTHON_APP="$PROYECTO/build/serious_python/$destino" \
    dart run serious_python:main package python -p "$plataforma" "${DEPENDENCIAS[@]}"
}

compilar_mac() {
  necesita_flutter
  if [ ! -x "$PROYECTO/macos/bin/ffmpeg" ]; then
    paso "Descargando ffmpeg y Deno (solo la primera vez)"
    bash "$HERRAMIENTAS/preparar_binarios.sh"
  fi

  paso "Mac: preparando el motor de descargas"
  empaquetar Darwin darwin
  local paquete
  paquete="$(find "$HOME/.pub-cache/hosted/pub.dev/serious_python_darwin"*/darwin -type d \
    -path "*Sources/serious_python_darwin/Resources/site-packages" | sort -V | tail -1)"
  [ -d build/site-packages/yt_dlp ] && [ -n "$paquete" ] || fallar "No se pudo preparar yt-dlp."
  rm -rf "${paquete:?}"/*
  cp -R build/site-packages/. "$paquete"/

  paso "Mac: compilando la app"
  flutter build macos --release
  local universal="build/macos/Build/Products/Release/$APP_MAC"
  [ -n "$(find "$universal" -type d -path "*site-packages/yt_dlp" -print)" ] \
    || fallar "La app quedó sin yt-dlp."

  mkdir -p "$SALIDA"
  local par arq nombre montaje app f d dmg
  for par in arm64:AppleSilicon x86_64:Intel; do
    arq="${par%:*}"; nombre="${par#*:}"
    paso "Mac: creando el .dmg para $nombre"
    montaje="$TMP/$nombre"; app="$montaje/$APP_MAC"
    mkdir -p "$montaje"
    ditto "$universal" "$app"
    # Primero cada binario suelto, luego los paquetes y por último la app.
    while IFS= read -r -d '' f; do
      case "$(lipo -archs "$f" 2>/dev/null || true)" in
        "") continue ;;
        *" "*) lipo -thin "$arq" "$f" -output "$f.thin"
               cat "$f.thin" > "$f"; rm "$f.thin" ;;
      esac
      firmar "$f"
    done < <(find "$app" -type f -print0)
    while IFS= read -r -d '' d; do firmar "$d"; done \
      < <(find "$app/Contents" -depth -type d \( -name '*.framework' -o -name '*.bundle' \) -print0)
    firmar "$app"
    codesign --verify --deep --strict "$app"
    cp -R licencias "$montaje/Licencias"
    ln -s /Applications "$montaje/Applications"
    dmg="$SALIDA/Descarga+-$(version)-$nombre.dmg"
    rm -f "$dmg"
    hdiutil create -quiet -volname "Descarga+" -srcfolder "$montaje" -format ULFO "$dmg"
  done
  instalar_mac
}

# Conserva los permisos y opciones que ya tenía cada firma.
firmar() { codesign --force --sign - --preserve-metadata=entitlements,flags "$1"; }

instalar_mac() {
  local arq=Intel destino=/Applications
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ] && arq=AppleSilicon
  [ -w "$destino" ] || destino="$HOME/Applications"
  mkdir -p "$destino"
  # pgrep lee una expresión regular: el «+» va entre corchetes.
  if pgrep -f "$destino/${APP_MAC//+/[+]}/Contents/MacOS/" >/dev/null; then
    fallar "La app está abierta. Ciérrala y vuelve a intentarlo."
  fi
  paso "Mac: instalando en $destino"
  local nueva="$destino/.$APP_MAC.nueva.$$"
  ditto "$TMP/$arq/$APP_MAC" "$nueva"
  # La anterior va a la Papelera, no se borra.
  if [ -e "$destino/$APP_MAC" ]; then
    mv "$destino/$APP_MAC" "$HOME/.Trash/Descarga+ $(date '+%Y-%m-%d %H.%M.%S').app"
  fi
  mv "$nueva" "$destino/$APP_MAC"
  # Nombres anteriores: se apartan para no dejar dos copias.
  local antes
  for antes in gestor_descargas "Gestor de Descargas"; do
    if [ -e "$destino/$antes.app" ]; then
      mv "$destino/$antes.app" "$HOME/.Trash/$antes $(date '+%Y-%m-%d %H.%M.%S').app"
    fi
  done
}

revisar_firma() {
  local proyecto="$PROYECTO/ios/Runner.xcodeproj/project.pbxproj"
  # La app y la extensión de "Compartir" necesitan equipo, en sus 3 variantes.
  if [ "$(grep -c 'DEVELOPMENT_TEAM = [A-Z0-9]' "$proyecto")" -lt 6 ] \
      || grep -q 'com\.ejemplo\.' "$proyecto"; then
    echo "ERROR: Falta elegir tu equipo y tu identificador en Xcode."
    exit 3
  fi
}

compilar_ios_base() {
  necesita_flutter
  paso "iPhone y iPad: preparando el motor de descargas"
  empaquetar iOS ios
  # El paso anterior no pasa las dependencias al paquete Swift: se repite la
  # preparación indicando dónde están.
  local darwin
  darwin="$(ls -d "$HOME"/.pub-cache/hosted/pub.dev/serious_python_darwin-*/darwin | sort -V | tail -1)"
  export SERIOUS_PYTHON_APP="$PROYECTO/build/serious_python/ios"
  export SERIOUS_PYTHON_SITE_PACKAGES="$PROYECTO/build/site-packages"
  SP_NATIVE_SET="$(/bin/sh "$darwin/prepare_spm.sh" ios | tail -1)"
  export SP_NATIVE_SET
  [ -d "$darwin/serious_python_darwin/Sources/serious_python_darwin/Resources/site-packages/yt_dlp" ] \
    || fallar "yt-dlp no entró en el paquete."
}

instalar_ios() {
  [ $# -gt 0 ] || fallar "No hay ningún iPhone ni iPad elegido."
  revisar_firma
  compilar_ios_base
  paso "Firmando para tus aparatos"
  flutter build ios --release --config-only
  local udid
  # Registra cada aparato en tu cuenta y renueva la firma.
  for udid in "$@"; do
    xcodebuild -quiet -workspace ios/Runner.xcworkspace -scheme Runner \
      -configuration Release -destination "id=$udid" \
      -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
  done
  paso "Compilando la app"
  flutter build ios --release
  local fallos=0
  for udid in "$@"; do
    paso "Instalando en …${udid: -4}"
    xcrun devicectl device install app --device "$udid" build/ios/iphoneos/Runner.app \
      || { echo "ERROR: No se pudo instalar en …${udid: -4}. Desbloquéalo e inténtalo otra vez."; fallos=1; }
  done
  return $fallos
}

crear_ipa() {
  compilar_ios_base
  paso "Creando el .ipa para compartir"
  flutter build ios --release --no-codesign
  mkdir -p "$SALIDA" "$TMP/ipa/Payload"
  ditto build/ios/iphoneos/Runner.app "$TMP/ipa/Payload/Runner.app"
  local ipa="$SALIDA/Descarga+-$(version)-sin-firmar.ipa"
  rm -f "$ipa"
  (cd "$TMP/ipa" && zip -qry "$ipa" Payload)
}

accion="${1:-}"
shift || true
case "$accion" in
  aparatos) aparatos; exit ;;
  mac) compilar_mac ;;
  ios) instalar_ios "$@" ;;
  ipa) crear_ipa ;;
  todo)
    [ $# -eq 0 ] || revisar_firma
    compilar_mac
    [ $# -eq 0 ] || instalar_ios "$@"
    crear_ipa ;;
  *) sed -n '2,10p' "$0"; exit 1 ;;
esac
paso "Listo"
