#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Actualizador de yt-dlp en caliente.

EL PORQUE DE ESTE ARCHIVO
-------------------------
yt-dlp se rompe cuando los sitios cambian su codigo, y el arreglo siempre es
una version nueva. En una app movil normal eso obligaria a recompilar y
reinstalar en todos los dispositivos cada vez. Aqui no: yt-dlp es Python PURO
(su rueda es "py3-none-any", sin binarios compilados), asi que la app puede
bajar la version nueva a su propia carpeta de datos y cargarla por delante de
la que trae incorporada.

COMO FUNCIONA
-------------
  app/
   ├── motor_incluido/yt_dlp/   <- version que viaja dentro del .ipa/.apk
   └── Documents/motor/yt_dlp/  <- version descargada (gana si existe)

`preparar_ruta()` antepone la carpeta descargada a sys.path. Si la descarga
esta corrupta o falla al importar, se descarta y se sigue con la incluida: la
app nunca queda inservible por una actualizacion mala.

NOTA SOBRE LAS TIENDAS
----------------------
Descargar codigo ejecutable en caliente infringe la regla 2.5.2 de Apple, asi
que una app con este archivo NO es publicable en el App Store. Para una app
instalada por sideload (uso personal) no hay tal restriccion: iOS no firma ni
verifica los .py que viven en Documents, y CPython los interpreta sin JIT, que
es lo que iOS si prohibe.
"""

from __future__ import annotations

import hashlib
import io
import json
import os
import re
import shutil
import sys
import zipfile
from pathlib import Path
from urllib.request import Request, urlopen

PAQUETE = "yt-dlp"
MODULO = "yt_dlp"
# Solucionador de los retos de YouTube: cada yt-dlp exige una version exacta.
PAQUETE_EJS = "yt-dlp-ejs"
MODULOS_RECARGABLES = (MODULO, "yt_dlp_ejs")
TIEMPO_ESPERA = 30
AGENTE = "GestorDescargasMovil/1.0"


# =============================================================================
#  RUTAS
# =============================================================================

def carpeta_motor(dir_datos):
    """Carpeta escribible donde vive la version descargada de yt-dlp."""
    return Path(dir_datos) / "motor"


def _olvidar_modulos():
    for nombre in [n for n in sys.modules
                   if n.split(".")[0] in MODULOS_RECARGABLES]:
        del sys.modules[nombre]


def preparar_ruta(dir_datos):
    """
    Antepone la version descargada a sys.path, si existe y es importable.
    Devuelve (origen, version) donde origen es "descargado" o "incluido".

    Se llama ANTES de cualquier `import yt_dlp`.
    """
    destino = carpeta_motor(dir_datos)
    marcador = destino / MODULO / "version.py"

    if marcador.is_file():
        ruta = str(destino)
        if ruta in sys.path:
            sys.path.remove(ruta)
        sys.path.insert(0, ruta)
        try:
            # Si ya se importo antes, hay que olvidarlo para releer el nuevo.
            _olvidar_modulos()
            import yt_dlp  # noqa: F401
            return "descargado", version_importada()
        except Exception:
            # Descarga corrupta: se descarta y se cae a la version incluida.
            sys.path.remove(ruta)
            try:
                shutil.rmtree(destino)
            except Exception:
                pass

    try:
        import yt_dlp  # noqa: F401
        return "incluido", version_importada()
    except Exception:
        return "ausente", None


def version_importada():
    try:
        import yt_dlp

        return getattr(yt_dlp.version, "__version__", None)
    except Exception:
        return None


# =============================================================================
#  CONSULTA A PYPI
# =============================================================================

def ultima_version(timeout=TIEMPO_ESPERA, paquete=PAQUETE, exacta=None):
    """
    Consulta PyPI. Devuelve (version, url_rueda, sha256) o (None, None, None).
    Con `exacta` pide esa version en lugar de la ultima.

    Se queda con la rueda py3-none-any, que es Python puro y por tanto sirve
    igual en iOS y en Android sin compilar nada.
    """
    ruta = f"{paquete}/{exacta}" if exacta else paquete
    try:
        pet = Request(f"https://pypi.org/pypi/{ruta}/json",
                      headers={"User-Agent": AGENTE})
        with urlopen(pet, timeout=timeout) as r:
            datos = json.loads(r.read().decode("utf-8"))
    except Exception:
        return None, None, None

    version = datos["info"]["version"]
    for archivo in datos["urls"]:
        nombre = archivo.get("filename", "")
        if nombre.endswith("py3-none-any.whl"):
            return (version, archivo["url"],
                    (archivo.get("digests") or {}).get("sha256"))
    return version, None, None


def version_ejs_requerida(carpeta):
    """Version de yt-dlp-ejs que exige el yt-dlp extraido en `carpeta`, o None."""
    for meta in Path(carpeta).glob("yt_dlp-*.dist-info/METADATA"):
        for linea in meta.read_text(encoding="utf-8").splitlines():
            m = re.match(r"Requires-Dist:\s*yt-dlp-ejs\s*==\s*([0-9][\w.]*)", linea)
            if m:
                return m.group(1)
    return None


def _bajar_rueda(url, sha, timeout, al_avanzar=None):
    """Descarga una rueda y comprueba su SHA-256. Lanza si algo no cuadra."""
    pet = Request(url, headers={"User-Agent": AGENTE})
    with urlopen(pet, timeout=timeout) as r:
        total = int(r.headers.get("Content-Length") or 0)
        trozos = io.BytesIO()
        leidos = 0
        while True:
            trozo = r.read(65536)
            if not trozo:
                break
            trozos.write(trozo)
            leidos += len(trozo)
            if total and al_avanzar:
                al_avanzar(leidos / total)
    crudo = trozos.getvalue()
    if not sha or hashlib.sha256(crudo).hexdigest() != sha:
        raise ValueError("El archivo descargado no coincide con su firma.")
    return crudo


def _extraer(crudo, carpeta):
    with zipfile.ZipFile(io.BytesIO(crudo)) as z:
        for miembro in z.namelist():
            # Defensa contra zip-slip: nada fuera de la carpeta destino.
            ruta = (carpeta / miembro).resolve()
            if not ruta.is_relative_to(carpeta.resolve()):
                raise ValueError(f"Ruta sospechosa en la rueda: {miembro}")
        z.extractall(carpeta)


def hay_actualizacion(dir_datos):
    """Devuelve (hay_nueva, version_actual, version_nueva)."""
    _, actual = preparar_ruta(dir_datos)
    nueva, _, _ = ultima_version()
    if not nueva:
        return False, actual, None
    if not actual:
        return True, None, nueva
    return comparar(actual, nueva) < 0, actual, nueva


def comparar(v_a, v_b):
    """-1 si v_a < v_b, 0 si iguales, 1 si v_a > v_b."""
    def normalizar(v):
        salida = []
        for parte in str(v).replace("-", ".").split("."):
            digitos = ""
            for c in parte:
                if c.isdigit():
                    digitos += c
                else:
                    break
            salida.append(int(digitos) if digitos else 0)
        return salida

    a, b = normalizar(v_a), normalizar(v_b)
    largo = max(len(a), len(b))
    a += [0] * (largo - len(a))
    b += [0] * (largo - len(b))
    return (a > b) - (a < b)


# =============================================================================
#  DESCARGA E INSTALACION
# =============================================================================

def actualizar(dir_datos, progreso=None, timeout=TIEMPO_ESPERA):
    """
    Descarga la ultima yt-dlp y la instala en la carpeta de datos.

    `progreso` es un callable opcional que recibe (etapa, porcentaje).
    Devuelve un dict con el resultado; nunca lanza excepcion.

    La instalacion es atomica: se extrae a una carpeta temporal y solo se
    reemplaza la buena si todo salio bien. Asi una descarga interrumpida (que
    en movil pasa seguido) no deja el motor a medias.
    """
    def avisar(etapa, pct=None):
        if progreso:
            try:
                progreso(etapa, pct)
            except Exception:
                pass

    avisar("consultando", 0)
    version, url, sha = ultima_version(timeout)
    if not url:
        return {"ok": False, "error": "No pude consultar PyPI. Revisa tu conexion."}

    avisar("descargando", 5)
    try:
        crudo = _bajar_rueda(
            url, sha, timeout,
            lambda f: avisar("descargando", 5 + int(f * 70)))
    except Exception as e:
        return {"ok": False, "error": f"Fallo la descarga: {e}"}

    avisar("instalando", 82)
    destino = carpeta_motor(dir_datos)
    temporal = Path(str(destino) + ".nuevo")
    try:
        if temporal.exists():
            shutil.rmtree(temporal)
        temporal.mkdir(parents=True, exist_ok=True)

        _extraer(crudo, temporal)
        if not (temporal / MODULO / "version.py").is_file():
            raise ValueError("La rueda no contiene el modulo esperado.")

        # Sin el solucionador que le toca, YouTube deja de funcionar: o se
        # instalan los dos o ninguno.
        ejs = version_ejs_requerida(temporal)
        if ejs:
            _, url_ejs, sha_ejs = ultima_version(timeout, PAQUETE_EJS, ejs)
            if not url_ejs:
                raise ValueError(f"No pude consultar {PAQUETE_EJS} {ejs}.")
            _extraer(_bajar_rueda(url_ejs, sha_ejs, timeout), temporal)

        avisar("activando", 92)
        if destino.exists():
            respaldo = Path(str(destino) + ".viejo")
            if respaldo.exists():
                shutil.rmtree(respaldo)
            destino.rename(respaldo)
            temporal.rename(destino)
            shutil.rmtree(respaldo, ignore_errors=True)
        else:
            temporal.rename(destino)
    except Exception as e:
        shutil.rmtree(temporal, ignore_errors=True)
        return {"ok": False, "error": f"Fallo la instalacion: {e}"}

    avisar("comprobando", 96)
    origen, instalada = preparar_ruta(dir_datos)
    if origen != "descargado":
        return {"ok": False,
                "error": "Se instalo pero no se pudo cargar; sigo con la version incluida."}

    avisar("listo", 100)
    return {"ok": True, "version": instalada or version, "origen": origen}


def revertir(dir_datos):
    """
    Borra la version descargada y vuelve a la incluida en la app.
    Util cuando una actualizacion resulta peor que la anterior.
    """
    destino = carpeta_motor(dir_datos)
    if not destino.exists():
        return {"ok": True, "nota": "No habia version descargada."}
    try:
        shutil.rmtree(destino)
    except Exception as e:
        return {"ok": False, "error": str(e)}
    _olvidar_modulos()
    ruta = str(destino)
    if ruta in sys.path:
        sys.path.remove(ruta)
    return {"ok": True}


def espacio_usado(dir_datos):
    """Bytes que ocupa la version descargada."""
    destino = carpeta_motor(dir_datos)
    if not destino.exists():
        return 0
    total = 0
    for raiz, _, archivos in os.walk(destino):
        for a in archivos:
            try:
                total += (Path(raiz) / a).stat().st_size
            except Exception:
                pass
    return total
