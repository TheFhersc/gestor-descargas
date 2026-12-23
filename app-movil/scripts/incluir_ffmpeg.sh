#!/bin/sh
# Fase de Xcode: copia ffmpeg, ffprobe y deno de macos/bin/ dentro de la app y los firma.
# Si faltan, en Debug avisa y en Release falla: esa app no funcionaria en
# equipos sin ffmpeg.
set -eu

ORIGEN="$PROJECT_DIR/bin"
DESTINO="$TARGET_BUILD_DIR/$EXECUTABLE_FOLDER_PATH"

for nombre in ffmpeg ffprobe deno; do
  if [ ! -f "$ORIGEN/$nombre" ]; then
    if [ "$CONFIGURATION" = "Release" ]; then
      echo "error: falta $ORIGEN/$nombre"
      exit 1
    fi
    echo "warning: falta $ORIGEN/$nombre; la app usara el del sistema"
    rm -f "$DESTINO/$nombre"
    continue
  fi
  cp -f "$ORIGEN/$nombre" "$DESTINO/$nombre"
  chmod +x "$DESTINO/$nombre"
  # deno genera codigo en memoria (JIT): sin estos permisos no arranca firmado.
  if [ "$nombre" = "deno" ]; then
    codesign --force --options runtime --entitlements "$PROJECT_DIR/Runner/deno.entitlements" \
      --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$DESTINO/$nombre"
  else
    codesign --force --options runtime --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$DESTINO/$nombre"
  fi
done

# La GPL de ffmpeg exige entregar la licencia junto con la app.
mkdir -p "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/licencias"
cp "$PROJECT_DIR/../licencias/"* "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/licencias/"
