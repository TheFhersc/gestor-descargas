#!/bin/bash
# Piezas comunes del instalador: ventanas del Mac y progreso en la Terminal.
# Se carga con:  source "…/scripts/ui.sh"

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPTS="$RAIZ/instalador/scripts"
REGISTROS="$RAIZ/instalador/registros"
PROYECTO="$RAIZ/app-movil"
TITULO="Gestor de Descargas"
mkdir -p "$REGISTROS"

VERDE=$'\033[38;5;42m'; ROJO=$'\033[38;5;203m'; CIAN=$'\033[38;5;87m'
GRIS=$'\033[38;5;245m'; NEGRITA=$'\033[1m'; FIN=$'\033[0m'

linea() { echo "  ${GRIS}$*${FIN}"; }
bien()  { echo "  ${VERDE}✔${FIN}  $*"; }
mal()   { echo "  ${ROJO}✘${FIN}  $*"; }

# paso "Texto" registro.log comando args…  (indicador mientras trabaja)
paso() {
  local texto="$1" registro="$2"; shift 2
  "$@" > "$registro" 2>&1 &
  local pid=$! inicio=$SECONDS i=0 t
  local marcos=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
  while kill -0 "$pid" 2>/dev/null; do
    t=$((SECONDS - inicio))
    printf "\r  ${CIAN}%s${FIN}  %s  ${GRIS}%d:%02d${FIN}   " "${marcos[i % 10]}" "$texto" $((t / 60)) $((t % 60))
    i=$((i + 1)); sleep 0.1
  done
  wait "$pid"; local estado=$?
  t=$((SECONDS - inicio))
  local marca="${VERDE}✔${FIN}"
  [ $estado -eq 0 ] || marca="${ROJO}✘${FIN}"
  printf "\r  %s  %s  ${GRIS}%d:%02d${FIN}          \n" "$marca" "$texto" $((t / 60)) $((t % 60))
  return $estado
}

# elegir "Pregunta" múltiple(0|1) opción1 opción2…
# Escribe lo elegido, una línea por opción. Vacío si se cancela.
elegir() {
  osascript - "$TITULO" "$@" <<'AS'
on run argv
  set titulo to item 1 of argv
  set pregunta to item 2 of argv
  set multiple to (item 3 of argv) is "1"
  set opciones to items 4 thru -1 of argv
  activate
  set r to choose from list opciones with title titulo with prompt pregunta default items {item 1 of opciones} OK button name "Continuar" cancel button name "Cancelar" multiple selections allowed multiple
  if r is false then return ""
  set AppleScript's text item delimiters to linefeed
  return r as text
end run
AS
}

# avisar "Texto" "Botón 1" ["Botón 2" ["Botón 3"]]  → el botón pulsado.
# El último botón es el de por defecto.
avisar() {
  osascript - "$TITULO" "$@" <<'AS'
on run argv
  set botones to items 3 thru -1 of argv
  activate
  set r to display dialog (item 2 of argv) with title (item 1 of argv) buttons botones default button (item -1 of botones) with icon note
  return button returned of r
end run
AS
}

# elegir_carpeta "Pregunta" → ruta elegida (vacío si se cancela)
elegir_carpeta() {
  osascript - "$1" <<'AS' 2>/dev/null
on run argv
  activate
  return POSIX path of (choose folder with prompt (item 1 of argv))
end run
AS
}
