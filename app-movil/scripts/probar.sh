#!/usr/bin/env bash
# =============================================================================
#  Prueba completa - Gestor de Descargas (macOS)
# =============================================================================
#      bash scripts/probar.sh
#
#  EL ARREGLO DE ESTA VERSION
#  --------------------------
#  prepare_spm.sh (del plugin serious_python_darwin) copia los .py de la app
#  al paquete de Swift, pero NO copia las dependencias de Python. La carpeta
#  Resources/site-packages del paquete queda vacia y la app se compila sin
#  yt-dlp, por lo que se cuelga al descargar.
#
#  Aqui se hace esa copia a mano, despues de empaquetar y antes de compilar.
# =============================================================================

set -uo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ" || exit 1

mkdir -p logs
LOG="$RAIZ/logs/ultima_prueba.log"
: > "$LOG"

URL_PRUEBA="${1:-https://www.youtube.com/watch?v=MzLA5SFRj0w}"
APP="build/macos/Build/Products/Debug/gestor_descargas.app"
BUNDLE_RES="$APP/Contents/Resources/serious_python_darwin_serious_python_darwin.bundle/Contents/Resources"

exec > >(tee -a "$LOG") 2>&1

titulo() { echo; echo "============================================================"; echo "  $1"; echo "============================================================"; }

titulo "0. CONTEXTO"
echo "Fecha      : $(date '+%Y-%m-%d %H:%M:%S %Z')"
echo "URL prueba : $URL_PRUEBA"

FFMPEG_SISTEMA=""
for f in /opt/homebrew/bin/ffmpeg /usr/local/bin/ffmpeg /opt/local/bin/ffmpeg; do
  [ -x "$f" ] && { FFMPEG_SISTEMA="$f"; break; }
done
[ -x "$RAIZ/macos/bin/ffmpeg" ] && FFMPEG_SISTEMA="$RAIZ/macos/bin/ffmpeg"
echo "ffmpeg     : ${FFMPEG_SISTEMA:-NO encontrado}"

titulo "1. EMPAQUETADO DEL MOTOR"
rm -rf build/serious_python build/site-packages
unset SERIOUS_PYTHON_SITE_PACKAGES
export SERIOUS_PYTHON_APP="$RAIZ/build/serious_python/darwin"
dart run serious_python:main package python -p Darwin -r yt-dlp==2026.12.12 -r pycryptodomex -r certifi -r yt-dlp-ejs==0.9.0 2>&1 | tail -8

titulo "2. COPIA DE DEPENDENCIAS AL PAQUETE SWIFT"
# Este es el paso que prepare_spm.sh no hace y que rompia todo.
ORIGEN="$RAIZ/build/site-packages"
SPM_RES="$(find "$HOME/.pub-cache/hosted/pub.dev/serious_python_darwin"*/darwin \
            -type d -path "*Sources/serious_python_darwin/Resources/site-packages" \
            2>/dev/null | head -1)"

echo "Origen  : $ORIGEN"
echo "Destino : ${SPM_RES:-NO ENCONTRADO}"
echo

if [ -d "$ORIGEN/yt_dlp" ] && [ -n "$SPM_RES" ]; then
  rm -rf "${SPM_RES:?}"/*
  cp -R "$ORIGEN"/. "$SPM_RES"/
  echo "Copiado. Contenido del destino:"
  ls "$SPM_RES" | head -10
  echo "..."
  echo "yt_dlp presente: $([ -d "$SPM_RES/yt_dlp" ] && echo SI || echo NO)"
else
  echo "NO se pudo copiar."
  [ ! -d "$ORIGEN/yt_dlp" ] && echo "  - no existe $ORIGEN/yt_dlp"
  [ -z "$SPM_RES" ] && echo "  - no se localizo la carpeta del paquete Swift"
fi

titulo "3. PRUEBA DEL MOTOR SIN FLUTTER"
# Sin -type f: el interprete es un enlace simbolico y antes no se encontraba.
PY="$(find build -path "*python/bin/python3" 2>/dev/null | head -1)"
echo "Interprete    : ${PY:-NO ENCONTRADO}"
echo "site-packages : $ORIGEN"

if [ -n "$PY" ] && [ -d "$ORIGEN/yt_dlp" ]; then
  echo
  echo "--- importa yt_dlp? ---"
  PYTHONPATH="$ORIGEN" "$PY" -c "import yt_dlp; print('yt-dlp', yt_dlp.version.__version__)" 2>&1 | head -5
  echo
  echo "--- descarga real en 360p ---"
  rm -rf build/prueba_descargas build/prueba_datos
  mkdir -p build/prueba_descargas build/prueba_datos
  # Las variables se exportan antes: una asignacion generada por expansion
  # ${VAR:+NOMBRE=valor} bash la trata como COMANDO, no como asignacion, y
  # fallaba con "No such file or directory".
  export PYTHONPATH="$ORIGEN"
  export GD_DIR_DATOS="$RAIZ/build/prueba_datos"
  export GD_DIR_DESTINO="$RAIZ/build/prueba_descargas"
  [ -n "$FFMPEG_SISTEMA" ] && export GD_FFMPEG="$FFMPEG_SISTEMA"
  "$PY" python/motor.py <<ORDENES 2>&1 | head -40
{"cmd":"estado"}
{"cmd":"descargar","urls":"$URL_PRUEBA","altura":360,"destino":"$RAIZ/build/prueba_descargas"}
{"cmd":"salir"}
ORDENES
  echo
  echo "--- archivo descargado ---"
  ls -lh build/prueba_descargas/ 2>&1
else
  echo "Se omite."
fi

titulo "4. COMPILACION"
flutter build macos --debug 2>&1 | tail -12

titulo "5. VERIFICACION FINAL"
echo "app/ del bundle:"
ls "$BUNDLE_RES/app" 2>&1 | head -5
echo
echo "site-packages del bundle:"
ls "$BUNDLE_RES/site-packages" 2>&1 | head -8
echo
if [ -d "$BUNDLE_RES/site-packages/yt_dlp" ]; then
  echo ">>> CORRECTO: yt-dlp esta dentro de la app."
  echo ">>> Abrela con:"
  echo "    open $RAIZ/$APP"
else
  echo ">>> PROBLEMA: yt-dlp sigue sin entrar en la app."
fi

titulo "FIN"
echo "Registro guardado en: $LOG"
