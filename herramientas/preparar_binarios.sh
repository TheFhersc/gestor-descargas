#!/usr/bin/env bash
# Descarga ffmpeg, ffprobe y deno (arm64 + x86_64), comprueba su SHA-256 y deja
# binarios universales en macos/bin/. No se versionan.
#   ffmpeg/ffprobe: https://ffmpeg.martin-riedl.de  (GPL v3; al distribuir la app
#                   hay que incluir el aviso y ofrecer el codigo fuente)
#   deno:           https://github.com/denoland/deno (MIT)
set -euo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/../app-movil" && pwd)"
DESTINO="$RAIZ/macos/bin"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

FF=https://ffmpeg.martin-riedl.de/download/macos
FF_ARM="$FF/arm64/1795207104_9.1"
FF_X86="$FF/amd64/1795212433_9.1"
DENO=https://github.com/denoland/deno/releases/download/v2.9.10

# nombre arquitectura url url_de_su_suma
bajar() {
  local carpeta="$TMP/$2"
  mkdir -p "$carpeta"
  curl -fsSL -o "$carpeta/$1.zip" "$3"
  local esperada real
  esperada="$(curl -fsSL "$4" | grep -oE '[0-9a-fA-F]{64}' | head -1 | tr 'A-F' 'a-f')"
  real="$(shasum -a 256 "$carpeta/$1.zip" | cut -d' ' -f1)"
  [ -n "$esperada" ] && [ "$esperada" = "$real" ] || { echo "SHA-256 NO coincide: $1 $2"; exit 1; }
  echo "OK $1 $2 $real"
  unzip -oq "$carpeta/$1.zip" "$1" -d "$carpeta"
}

for n in ffmpeg ffprobe; do
  bajar "$n" arm64 "$FF_ARM/$n.zip" "$FF_ARM/$n.zip.sha256"
  bajar "$n" x86_64 "$FF_X86/$n.zip" "$FF_X86/$n.zip.sha256"
done
for par in arm64:aarch64 x86_64:x86_64; do
  z="$DENO/deno-${par#*:}-apple-darwin.zip"
  bajar deno "${par%:*}" "$z" "$z.sha256sum"
done

mkdir -p "$DESTINO"
for n in ffmpeg ffprobe deno; do
  lipo -create "$TMP/arm64/$n" "$TMP/x86_64/$n" -output "$DESTINO/$n"
  chmod +x "$DESTINO/$n"
done
ls -lh "$DESTINO"
