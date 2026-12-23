#!/bin/bash
# Doble clic desde el Finder: instala Gestor de Descargas en este Mac
# o en un iPhone / iPad (por cable o Wi-Fi).

source "$(dirname "$0")/scripts/ui.sh"
# Desde el Finder el PATH es mínimo; aquí suele estar Flutter.
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/flutter/bin:$HOME/development/flutter/bin"

fin() { echo ""; linea "Puedes cerrar esta ventana."; echo ""; exit "${1:-0}"; }
cancelar() { linea "Cancelado."; fin 0; }

clear
echo ""
echo "  ${NEGRITA}GESTOR DE DESCARGAS · Instalador${FIN}"
echo ""

en_mac() {
  local o1="Aplicaciones (todos los usuarios)" o2="Aplicaciones (solo mi usuario)" o3="Otra carpeta…"
  local donde destino registro="$REGISTROS/mac.log" estado
  donde="$(elegir "¿Dónde la instalo?" 0 "$o1" "$o2" "$o3")"
  case "$donde" in
    "$o1") destino="/Applications" ;;
    "$o2") destino="$HOME/Applications" ;;
    "$o3") destino="$(elegir_carpeta "Elige la carpeta donde instalar la app")" ;;
    *) cancelar ;;
  esac
  [ -n "$destino" ] || cancelar

  while true; do
    paso "Instalando en ${destino%/}" "$registro" bash "$SCRIPTS/instalar-mac.sh" "$destino"
    estado=$?
    case $estado in
      0) break ;;
      2) avisar "La app está abierta. Ciérrala y pulsa Reintentar." "Cancelar" "Reintentar" 2>/dev/null \
           | grep -q Reintentar || cancelar ;;
      3) avisar "No tienes permiso para escribir en esa carpeta. ¿La instalo en las Aplicaciones de tu usuario?" \
           "Cancelar" "Instalar ahí" 2>/dev/null | grep -q "Instalar ahí" || cancelar
         destino="$HOME/Applications" ;;
      *) sed 's/^/  /' "$registro"
         avisar "No se pudo instalar.

$(tail -3 "$registro")" "Cerrar" >/dev/null
         fin 1 ;;
    esac
  done

  bien "Instalada en ${destino%/}"
  local boton
  boton="$(avisar "Instalada en ${destino%/}

La primera vez macOS puede pedir que la permitas en Ajustes del Sistema › Privacidad y seguridad." "Cerrar" "Abrir la app")"
  [ "$boton" = "Abrir la app" ] && open "${destino%/}/gestor_descargas.app"
}

en_aparatos() {
  local buscar="🔄  Buscar de nuevo" otro="➕  Otro iPhone o iPad…"
  local lista udid nombre modelo via elegidos opcion
  local ids etiquetas

  while true; do
    linea "Buscando iPhone y iPad…"
    lista="$(bash "$SCRIPTS/instalar-aparatos.sh" listar)"
    ids=(); etiquetas=()
    while IFS='|' read -r udid nombre modelo via; do
      [ -n "$udid" ] || continue
      ids+=("$udid")
      etiquetas+=("$nombre · $modelo ($via) · …${udid: -4}")
    done <<< "$lista"

    if [ ${#ids[@]} -gt 0 ]; then
      elegidos="$(elegir "¿En cuáles la instalo? (⌘ para marcar varios)" 1 "${etiquetas[@]}" "$buscar" "$otro")"
    else
      elegidos="$(elegir "No encuentro ningún iPhone ni iPad disponible." 0 "$buscar" "$otro")"
    fi
    [ -n "$elegidos" ] || cancelar

    if grep -qxF "$otro" <<< "$elegidos"; then
      avisar "Para añadir un iPhone o iPad:

1. Conéctalo a este Mac por cable y desbloquéalo.
2. Toca «Confiar» y escribe el código.
3. Activa Ajustes › Privacidad y seguridad › Modo de desarrollador (se reinicia).
4. Después de instalar, si dice que no confía en el desarrollador: Ajustes › General › VPN y gestión de dispositivos.

Con el cable puesto la primera vez, después también aparece por Wi-Fi." "Buscar de nuevo" >/dev/null
      continue
    fi
    grep -qxF "$buscar" <<< "$elegidos" && continue
    break
  done

  local destinos=() nombres="" i
  while IFS= read -r opcion; do
    for i in "${!ids[@]}"; do
      if [ "${etiquetas[i]}" = "$opcion" ]; then
        destinos+=("${ids[i]}"); nombres+="• ${opcion% · …*}"$'\n'
      fi
    done
  done <<< "$elegidos"
  [ ${#destinos[@]} -gt 0 ] || cancelar

  if ! bash "$SCRIPTS/instalar-aparatos.sh" sirve "${destinos[@]}" >/dev/null 2>&1; then
    avisar "Hay que volver a compilar y firmar la app (varios minutos).

Si algún aparato es nuevo, quedará registrado en tu cuenta de Apple. Déjalos desbloqueados." "Cancelar" "Compilar e instalar" 2>/dev/null \
      | grep -q "Compilar" || cancelar
  fi

  local registro="$REGISTROS/aparatos.log" estado
  paso "Instalando en iPhone / iPad" "$registro" bash "$SCRIPTS/instalar-aparatos.sh" instalar "${destinos[@]}"
  estado=$?

  local resumen=""
  for i in "${!ids[@]}"; do
    udid="${ids[i]}"; nombre="${etiquetas[i]% · …*}"
    if grep -q "^INSTALADA $udid" "$registro"; then
      resumen+="✅ $nombre"
      grep -q "^SIN_ABRIR $udid" "$registro" && resumen+=" (ábrela tú: desbloquéalo y, si no confía en el desarrollador, Ajustes › General › VPN y gestión de dispositivos)"
      resumen+=$'\n'
    elif grep -q "^FALLO $udid" "$registro"; then
      resumen+="❌ $nombre"$'\n'
    fi
  done
  [ -n "$resumen" ] || resumen="No se pudo preparar la app:
$nombres"
  echo ""
  printf '%s' "$resumen" | sed 's/^/  /'

  if [ $estado -eq 0 ]; then
    avisar "Listo

$resumen
Con un Apple ID gratuito la app caduca a los 7 días: vuelve a ejecutar este instalador." "Cerrar" >/dev/null
  else
    local boton
    boton="$(avisar "Algo falló

$resumen" "Cerrar" "Ver el registro")"
    [ "$boton" = "Ver el registro" ] && open -e "$registro"
    fin 1
  fi
}

M="💻  En este Mac"
A="📱  En un iPhone o iPad"
case "$(elegir "¿Dónde quieres instalar Gestor de Descargas?" 0 "$M" "$A")" in
  "$M") en_mac ;;
  "$A") en_aparatos ;;
  *) cancelar ;;
esac
fin 0
