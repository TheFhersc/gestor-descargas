#!/bin/bash
# Aparatos iPhone/iPad e instalación.
#   instalar-aparatos.sh listar              → udid|nombre|modelo|vía
#   instalar-aparatos.sh sirve <udid>…       → 0 si el IPA actual vale para todos
#   instalar-aparatos.sh instalar <udid>…    → compila si hace falta e instala
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/ui.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

ipa_actual() { ls "$PROYECTO"/dist/GestorDescargas-*.ipa 2>/dev/null | sort -V | tail -1; }

listar() {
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
    print("|".join([h["udid"], nombre, h.get("marketingName", h["deviceType"]), via]))
PY
}

# ¿El perfil de firma del IPA incluye todos los UDID y sigue vigente?
sirve() {
  local ipa; ipa="$(ipa_actual)"
  [ -n "$ipa" ] || { echo "No hay IPA todavía."; return 1; }
  unzip -p "$ipa" 'Payload/Runner.app/embedded.mobileprovision' 2>/dev/null \
    | security cms -D > "$TMP/perfil.plist" 2>/dev/null || { echo "IPA sin perfil de firma."; return 1; }
  /usr/bin/python3 -I - "$TMP/perfil.plist" "$@" <<'PY'
import datetime, plistlib, sys
p = plistlib.load(open(sys.argv[1], "rb"))
ahora = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
if p["ExpirationDate"] < ahora + datetime.timedelta(hours=1):
    sys.exit(f"La firma caducó o está por caducar ({p['ExpirationDate']:%d/%m/%Y}).")
faltan = [u for u in sys.argv[2:] if u not in p.get("ProvisionedDevices", [])]
if faltan:
    sys.exit(f"La firma no incluye {len(faltan)} de los aparatos elegidos.")
print(f"Firma válida hasta el {p['ExpirationDate']:%d/%m/%Y}.")
PY
}

instalar() {
  if ! sirve "$@"; then
    command -v flutter >/dev/null || { echo "ERROR: no se encontró Flutter para volver a compilar."; return 1; }
    echo "==> Compilando y firmando de nuevo"
    GD_DISPOSITIVOS="$*" bash "$PROYECTO/scripts/compilar_ios.sh" || return 1
    sirve "$@" || { echo "ERROR: la firma nueva sigue sin valer."; return 1; }
  fi

  unzip -q "$(ipa_actual)" -d "$TMP/ipa" || return 1
  local udid fallos=0 id_app
  id_app="$(plutil -extract CFBundleIdentifier raw "$TMP/ipa/Payload/Runner.app/Info.plist")"
  for udid in "$@"; do
    echo "==> Instalando en $udid"
    if xcrun devicectl device install app --device "$udid" "$TMP/ipa/Payload/Runner.app"; then
      echo "INSTALADA $udid"
      xcrun devicectl device process launch --device "$udid" "$id_app" >/dev/null 2>&1 \
        || echo "SIN_ABRIR $udid"
    else
      echo "FALLO $udid"; fallos=1
    fi
  done
  return $fallos
}

accion="${1:-}"; shift 2>/dev/null
case "$accion" in
  listar) listar ;;
  sirve) [ $# -gt 0 ] && sirve "$@" ;;
  instalar) [ $# -gt 0 ] && instalar "$@" ;;
  *) echo "Uso: $0 listar | sirve <udid>… | instalar <udid>…"; exit 1 ;;
esac
