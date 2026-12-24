#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Motor de descargas para la app movil.

Es un proceso sin interfaz que habla con Flutter por stdin/stdout usando
JSON-lines: una orden por linea entra, uno o varios eventos por linea salen.
Ese formato se eligio porque sobrevive a que el proceso se reinicie y no
necesita puertos, sockets ni permisos de red local, que en iOS dan problemas.

ORDENES (stdin, una por linea)
------------------------------
  {"cmd":"estado"}
  {"cmd":"sondear","url":"..."}
  {"cmd":"descargar","urls":"a;b","altura":720,"solo_audio":false,
   "destino":"/ruta","formato_audio":"m4a"}
  {"cmd":"actualizar"}
  {"cmd":"revertir"}
  {"cmd":"cancelar"}

EVENTOS (stdout, uno por linea)
-------------------------------
  {"evt":"estado","version_motor":"...","origen":"descargado|incluido",
   "ffmpeg":true}
  {"evt":"calidades","titulo":"...","opciones":[...]}
  {"evt":"inicio_lote","total":3}
  {"evt":"inicio_video","indice":1,"total":3,"url":"..."}
  {"evt":"progreso","indice":1,"pct":42,"bytes":123,"total_bytes":456,
   "velocidad":1048576,"eta":37}
  {"evt":"video_listo","indice":1,"archivo":"...","peso":123,"resolucion":"..."}
  {"evt":"video_error","indice":1,"causa":"...","accion":"...","codigo":"..."}
  {"evt":"fin_lote","exitosos":2,"fallidos":1,"omitidos":0,"bytes":123}
  {"evt":"actualizacion","etapa":"descargando","pct":40}
  {"evt":"fatal","mensaje":"..."}

Toda cadena que salga de aqui ya viene lista para mostrarse al usuario: el
motor traduce los errores, Flutter solo los pinta.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path

# Dentro de la app (serious_python) el script se ejecuta sin __file__; ahi su
# carpeta ya viene en PYTHONPATH y no hace falta añadirla.
if "__file__" in globals():
    sys.path.insert(0, str(Path(__file__).resolve().parent))

import actualizador  # noqa: E402
import fusion
import jsc_ios
import nucleo  # noqa: E402

VERSION_MOTOR = "1.0.0"

# Carpeta escribible de la app. Flutter la pasa por variable de entorno porque
# su ubicacion la decide el sistema y cambia en cada instalacion.
DIR_DATOS = os.environ.get("GD_DIR_DATOS") or str(Path.home() / ".gestor_descargas")
DIR_DESTINO_POR_DEFECTO = os.environ.get("GD_DIR_DESTINO") or str(Path(DIR_DATOS) / "Descargas")

_cancelar = threading.Event()
_candado_salida = threading.Lock()

# Hilo que ejecuta la orden larga en curso (descarga, sondeo, actualizacion).
# Mientras corre, el hilo lector sigue atendiendo ordenes como "cancelar".
_trabajo = None

# Canal por archivos, usado solo en iOS.
#
# En escritorio y Android el motor es un proceso hijo y se habla por tuberias.
# iOS prohibe los procesos hijos, asi que alli Python corre incrustado en la
# propia app y el intercambio pasa por dos archivos. El protocolo es identico:
# cambia el transporte, no los mensajes.
DIR_CANAL = os.environ.get("GD_CANAL")
ARCHIVO_SALIDA = os.path.join(DIR_CANAL, "salida.jsonl") if DIR_CANAL else None
ARCHIVO_ENTRADA = os.path.join(DIR_CANAL, "entrada.jsonl") if DIR_CANAL else None


# =============================================================================
#  CANAL DE SALIDA
# =============================================================================

def emitir(**campos):
    """Escribe un evento JSON por el canal que corresponda.

    El vaciado explicito es imprescindible: sin el, Flutter no ve el progreso
    hasta que el buffer se llena y la barra parece congelada.
    """
    linea = json.dumps(campos, ensure_ascii=False) + "\n"
    with _candado_salida:
        try:
            if ARCHIVO_SALIDA:
                with open(ARCHIVO_SALIDA, "a", encoding="utf-8") as f:
                    f.write(linea)
                    f.flush()
                    os.fsync(f.fileno())
            else:
                sys.stdout.write(linea)
                sys.stdout.flush()
        except Exception:
            pass


# =============================================================================
#  ENTORNO
# =============================================================================

_FFMPEG_PROBADOS = {}


def _ejecuta(programa):
    """True si el programa arranca de verdad (no basta con que exista)."""
    if programa not in _FFMPEG_PROBADOS:
        try:
            r = subprocess.run([programa, "-version"], capture_output=True, timeout=15)
            _FFMPEG_PROBADOS[programa] = r.returncode == 0
        except Exception:
            _FFMPEG_PROBADOS[programa] = False
    return _FFMPEG_PROBADOS[programa]


def ruta_ffmpeg():
    """
    Ubicacion de ffmpeg. La app pasa su ruta en GD_FFMPEG; si no, se busca en
    el PATH.
    """
    desde_entorno = os.environ.get("GD_FFMPEG")
    if desde_entorno and _ejecuta(desde_entorno):
        return str(Path(desde_entorno).parent)
    en_path = shutil.which("ffmpeg")
    if en_path and _ejecuta(en_path):
        return None  # yt-dlp lo encuentra solo
    return False  # no hay ffmpeg


def hay_ffmpeg():
    return ruta_ffmpeg() is not False


def ruta_deno():
    """deno (lo necesita YouTube): el que viaja junto a ffmpeg o el del PATH."""
    desde_entorno = os.environ.get("GD_FFMPEG")
    if desde_entorno:
        incluido = Path(desde_entorno).parent / "deno"
        if incluido.is_file() and _ejecuta_deno(str(incluido)):
            return str(incluido)
    return None  # yt-dlp busca en el PATH


def _ejecuta_deno(programa):
    try:
        return subprocess.run([programa, "--version"], capture_output=True,
                              timeout=30).returncode == 0
    except Exception:
        return False


def cmd_estado():
    origen, version = actualizador.preparar_ruta(DIR_DATOS)
    emitir(evt="estado",
           version_app=VERSION_MOTOR,
           version_motor=version,
           origen=origen,
           ffmpeg=hay_ffmpeg(),
           destino_por_defecto=DIR_DESTINO_POR_DEFECTO,
           espacio_motor=actualizador.espacio_usado(DIR_DATOS))


# =============================================================================
#  OPCIONES DE YT-DLP
# =============================================================================

def opciones_base(destino, solo_audio, formato_audio, altura, hooks):
    ffmpeg = ruta_ffmpeg()
    sin_ffmpeg = ffmpeg is False

    opts = {
        "paths": {"home": str(destino), "temp": str(Path(destino) / ".temp")},
        "outtmpl": {"default": "%(title).80B [%(extractor_key)s %(id).40B].%(ext)s"},
        "progress_hooks": hooks,
        "quiet": True,
        "no_warnings": True,
        "noprogress": True,
        "continuedl": True,
        "retries": 3,
        "fragment_retries": 10,
        "extractor_retries": 3,
        "socket_timeout": 30,
        "concurrent_fragment_downloads": 4,
        # YouTube frena las peticiones grandes: se pide en trozos.
        "http_chunk_size": 10 * 1024 * 1024,
        "noplaylist": True,
        "geo_bypass": True,
        "trim_file_name": 180,
        "overwrites": False,
        # En movil los nombres viajan a Fotos y a apps de archivos que se
        # atragantan con caracteres raros, asi que se restringen siempre.
        "restrictfilenames": True,
    }

    if ffmpeg:
        opts["ffmpeg_location"] = ffmpeg

    deno = ruta_deno()
    if deno:
        opts["js_runtimes"] = {"deno": {"path": deno}}

    if solo_audio:
        # Sin ffmpeg no se convierte: se pide M4A, que iOS reproduce.
        opts["format"] = ("ba[ext=m4a]/bestaudio/best" if sin_ffmpeg
                          else "bestaudio/best")
        if not sin_ffmpeg:
            opts["postprocessors"] = [{
                "key": "FFmpegExtractAudio",
                "preferredcodec": formato_audio or "m4a",
                "preferredquality": "0",
            }]
    elif sin_ffmpeg and fusion.ACTIVA:
        opts["format"] = nucleo.selector_fusion_nativa(altura, fusion.AV1)
    elif sin_ffmpeg:
        # Sin ffmpeg no se pueden unir pistas: solo formatos progresivos.
        opts["format"] = nucleo.selector_sin_fusion(altura)
    else:
        opts["format"] = nucleo.selector_formato(altura, False)
        opts["merge_output_format"] = "mp4"

    return opts


# =============================================================================
#  SONDEO DE CALIDADES
# =============================================================================

def preparar_js():
    """Sin deno (iOS) se usa el JavaScript del sistema. Tras importar yt_dlp."""
    if not ruta_deno():
        jsc_ios.registrar()


def cmd_sondear(orden):
    actualizador.preparar_ruta(DIR_DATOS)
    try:
        import yt_dlp
        preparar_js()
    except ImportError:
        emitir(evt="fatal", mensaje="El motor de descargas no esta disponible.")
        return

    urls, _, _ = nucleo.AnalizadorURLs.analizar(orden.get("url", ""))
    if not urls:
        emitir(evt="video_error", indice=0,
               causa="No reconoci ninguna direccion de video.",
               accion="verificar_url", codigo="sin_url")
        return

    opts = {"quiet": True, "no_warnings": True, "skip_download": True,
            "noplaylist": True, "socket_timeout": 25}
    try:
        with yt_dlp.YoutubeDL(opts) as ydl:
            info = ydl.extract_info(urls[0], download=False)
    except Exception as e:
        d = nucleo.diagnosticar(e)
        emitir(evt="video_error", indice=0, **d)
        return

    opciones = nucleo.calidades_disponibles(info)
    # Sin ffmpeg solo son realmente descargables las progresivas.
    if not hay_ffmpeg() and not fusion.ACTIVA:
        opciones = [o for o in opciones if o.get("progresivo")]

    emitir(evt="calidades",
           titulo=info.get("title") or "Sin titulo",
           duracion=info.get("duration"),
           miniatura=info.get("thumbnail"),
           plataforma=info.get("extractor_key"),
           opciones=opciones,
           hay_audio=True)


# =============================================================================
#  LISTAS DE REPRODUCCION
# =============================================================================

TOPE_LISTA = 200  # los "Mix" de YouTube no tienen fin


def videos_de(info):
    """Los videos descargables de una lista ya leida: [{url, titulo}]."""
    videos, vistos = [], set()
    for e in info.get("entries") or []:
        if not e:
            continue
        url = e.get("webpage_url") or e.get("url") or ""
        titulo = e.get("title") or ""
        # Fuera los privados o borrados y las entradas que son otra lista.
        if (not url.startswith("http") or url in vistos
                or titulo in ("[Private video]", "[Deleted video]")
                or e.get("ie_key") == "YoutubeTab"):
            continue
        vistos.add(url)
        videos.append({"url": url, "titulo": titulo or url})
    return videos


def cmd_listar(orden):
    """Solo lee titulos y enlaces. Los eventos son propios: un "fatal" aqui se
    lo llevaria el video que este bajando."""
    ident = orden.get("id")
    try:
        # Sin preparar_ruta: la hizo "estado" al arrancar, y repetirla recarga
        # los modulos en mitad de una descarga.
        import yt_dlp
        opts = {"quiet": True, "no_warnings": True, "skip_download": True,
                "extract_flat": "in_playlist", "noplaylist": False,
                "playlistend": TOPE_LISTA, "socket_timeout": 25}
        with yt_dlp.YoutubeDL(opts) as ydl:
            info = ydl.extract_info(orden.get("url", ""), download=False)
        videos = videos_de(info or {})
        if not videos:
            raise ValueError("La lista no tiene videos disponibles.")
        emitir(evt="lista", id=ident, titulo=info.get("title") or "Lista",
               videos=videos,
               recortada=len(info.get("entries") or []) >= TOPE_LISTA)
    except Exception as e:
        texto = str(e)
        if "does not exist" in texto or "private" in texto.lower():
            causa = "La lista no existe o es privada."
        else:
            causa = nucleo.diagnosticar(e).get("causa") or texto
        emitir(evt="lista_error", id=ident, causa=causa)


# =============================================================================
#  DESCARGA
# =============================================================================

class Lote:
    """Estado de una tanda de descargas, con su propio hook de progreso."""

    def __init__(self, total):
        self.total = total
        self.indice = 0
        self.bytes_video = 0
        self.ultimo_aviso = 0.0
        # Para que el porcentaje no vuelva a cero entre video y audio.
        self.total_conjunto = 0
        self.bytes_previos = 0

    def hook(self, d):
        if _cancelar.is_set():
            # yt-dlp no tiene API de cancelacion: la excepcion es la via.
            raise KeyboardInterrupt("cancelado por el usuario")

        estado = d.get("status")
        if estado == "downloading":
            ahora = time.time()
            # Limitar a ~5 eventos/s: mas satura el puente con Flutter y no
            # aporta nada visible en pantalla.
            if ahora - self.ultimo_aviso < 0.2:
                return
            self.ultimo_aviso = ahora

            descargado = d.get("downloaded_bytes") or 0
            total = d.get("total_bytes") or d.get("total_bytes_estimate") or 0
            if self.total_conjunto:
                descargado += self.bytes_previos
                total = self.total_conjunto
            fragmentos = d.get("fragment_count") or 0
            if fragmentos > 1 and not self.total_conjunto:
                avance = (d.get("fragment_index") or 0) / fragmentos
            else:
                avance = descargado / total if total else None
            pct = None if avance is None else int(max(0.0, min(1.0, avance)) * 100)
            emitir(evt="progreso", indice=self.indice, pct=pct,
                   bytes=descargado, total_bytes=total or None,
                   velocidad=d.get("speed"), eta=d.get("eta"))

        elif estado == "finished":
            self.bytes_video += (d.get("total_bytes")
                                 or d.get("downloaded_bytes") or 0)


def ruta_final(info):
    """Ruta del archivo ya fusionado y postprocesado."""
    for d in info.get("requested_downloads") or []:
        ruta = d.get("filepath") or d.get("_filename")
        if ruta:
            return str(ruta)
    return str(info.get("filepath") or info.get("_filename") or "")


def resolucion_final(info):
    for d in info.get("requested_downloads") or []:
        if d.get("height"):
            return f"{d.get('width', '?')}x{d['height']}"
    if info.get("height"):
        return f"{info.get('width', '?')}x{info['height']}"
    return ""


def cmd_descargar(orden):
    actualizador.preparar_ruta(DIR_DATOS)
    try:
        import yt_dlp
    except ImportError:
        emitir(evt="fatal", mensaje="El motor de descargas no esta disponible.")
        return

    preparar_js()
    urls, crudas, duplicados = nucleo.AnalizadorURLs.analizar(orden.get("urls", ""))
    if not urls:
        emitir(evt="fatal", mensaje="No reconoci ninguna direccion de video.")
        return

    destino = Path(orden.get("destino") or DIR_DESTINO_POR_DEFECTO).expanduser()
    try:
        destino.mkdir(parents=True, exist_ok=True)
        if not os.access(destino, os.W_OK | os.X_OK):
            raise PermissionError("sin permiso de escritura")
    except Exception as e:
        emitir(evt="fatal",
               mensaje=f"No puedo escribir en la carpeta elegida: {e}")
        return

    altura = orden.get("altura")
    solo_audio = bool(orden.get("solo_audio"))
    formato_audio = orden.get("formato_audio") or "m4a"

    emitir(evt="inicio_lote", total=len(urls), urls=urls, crudas=crudas,
           duplicados=duplicados, destino=str(destino),
           ffmpeg=hay_ffmpeg())

    lote = Lote(len(urls))
    exitosos = fallidos = omitidos = 0
    bytes_totales = 0

    for idx, url in enumerate(urls, 1):
        if _cancelar.is_set():
            break
        lote.indice = idx
        lote.bytes_video = 0
        emitir(evt="inicio_video", indice=idx, total=len(urls), url=url)

        opts = opciones_base(destino, solo_audio, formato_audio, altura,
                             [lote.hook])
        t0 = time.time()
        try:
            with yt_dlp.YoutubeDL(opts) as ydl:
                if fusion.ACTIVA and not solo_audio and not hay_ffmpeg():
                    info = fusion.descargar(ydl, url, destino, lote, emitir)
                else:
                    info = ydl.extract_info(url, download=True)
            if not info:
                omitidos += 1
                emitir(evt="video_omitido", indice=idx)
                continue

            peso = lote.bytes_video
            bytes_totales += peso
            exitosos += 1
            emitir(evt="video_listo", indice=idx,
                   archivo=ruta_final(info),
                   titulo=info.get("title") or "",
                   plataforma=info.get("extractor_key") or "",
                   peso=peso,
                   peso_legible=nucleo.formatear_peso(peso),
                   resolucion=resolucion_final(info),
                   segundos=round(time.time() - t0, 1))

        except KeyboardInterrupt:
            emitir(evt="cancelado", indice=idx)
            break
        except Exception as e:
            fallidos += 1
            emitir(evt="video_error", indice=idx, url=url,
                   **nucleo.diagnosticar(e))

    limpiar_temporales(destino)
    emitir(evt="fin_lote", exitosos=exitosos, fallidos=fallidos,
           omitidos=omitidos, bytes=bytes_totales,
           bytes_legible=nucleo.formatear_peso(bytes_totales),
           destino=str(destino),
           cancelado=_cancelar.is_set())


def limpiar_temporales(destino):
    temp = Path(destino) / ".temp"
    if not temp.exists():
        return
    for raiz, _, archivos in os.walk(temp):
        for a in archivos:
            if a.endswith((".part", ".ytdl")):
                continue
            try:
                (Path(raiz) / a).unlink()
            except Exception:
                pass


# =============================================================================
#  ACTUALIZACION
# =============================================================================

def cmd_actualizar():
    def progreso(etapa, pct):
        emitir(evt="actualizacion", etapa=etapa, pct=pct)

    resultado = actualizador.actualizar(DIR_DATOS, progreso=progreso)
    if resultado.get("ok"):
        emitir(evt="actualizacion", etapa="listo", pct=100,
               version=resultado.get("version"))
    else:
        emitir(evt="actualizacion", etapa="error", pct=None,
               mensaje=resultado.get("error"))
    cmd_estado()


def cmd_revertir():
    resultado = actualizador.revertir(DIR_DATOS)
    emitir(evt="revertido", ok=resultado.get("ok"),
           mensaje=resultado.get("error") or resultado.get("nota"))
    cmd_estado()


# =============================================================================
#  BUCLE PRINCIPAL
# =============================================================================

def atender(orden):
    cmd = orden.get("cmd")
    if cmd == "estado":
        cmd_estado()
    elif cmd == "cancelar":
        # Se atiende SIEMPRE en el hilo lector, nunca en el de trabajo: si se
        # encolara como las demas, no se leeria hasta que la descarga que se
        # quiere cancelar hubiera terminado, y el boton no serviria de nada.
        _cancelar.set()
        emitir(evt="cancelando")
    elif cmd == "fusionado":
        # Tambien en el hilo lector: el de trabajo esta esperando esto.
        fusion.responder(orden)
    elif cmd == "salir":
        return False
    elif cmd == "listar":
        # En su propio hilo: se usa tambien mientras otra cosa esta bajando.
        threading.Thread(target=cmd_listar, args=(orden,), daemon=True).start()
    elif cmd in ("sondear", "descargar", "actualizar", "revertir"):
        encolar(orden)
    else:
        emitir(evt="fatal", mensaje=f"Orden desconocida: {cmd}")
    return True


def encolar(orden):
    """
    Lanza una orden larga en un hilo aparte.

    El hilo lector queda libre para seguir recibiendo ordenes mientras la
    descarga avanza. Solo se permite un trabajo a la vez: dos descargas
    simultaneas competirian por el ancho de banda y por la misma carpeta
    temporal.
    """
    global _trabajo
    anterior = _trabajo
    es_descarga = orden.get("cmd") == "descargar"
    # La app manda la siguiente descarga al recibir "fin_lote", cuando el hilo
    # anterior aun puede estar cerrando: esa se espera, no se rechaza.
    if anterior is not None and anterior.is_alive() and not es_descarga:
        emitir(evt="ocupado",
               mensaje="Ya hay una tarea en curso. Cancelala primero.")
        return

    # Aqui, en el hilo lector: si lo borrara el de trabajo, podria llevarse un
    # "cancelar" recien llegado.
    if es_descarga:
        _cancelar.clear()

    def correr():
        try:
            if anterior is not None:
                anterior.join()
            cmd = orden.get("cmd")
            if cmd == "sondear":
                cmd_sondear(orden)
            elif cmd == "descargar":
                cmd_descargar(orden)
            elif cmd == "actualizar":
                cmd_actualizar()
            elif cmd == "revertir":
                cmd_revertir()
        except Exception as e:
            emitir(evt="fatal", mensaje=str(e))

    _trabajo = threading.Thread(target=correr, daemon=True)
    _trabajo.start()


def procesar(linea):
    """Interpreta una linea de orden. Devuelve False para terminar."""
    linea = linea.strip()
    if not linea:
        return True
    try:
        orden = json.loads(linea)
    except json.JSONDecodeError:
        emitir(evt="fatal", mensaje="Orden mal formada.")
        return True
    try:
        return atender(orden)
    except Exception as e:
        # Una orden que falla nunca debe tumbar el motor: la app quedaria sin
        # responder y el usuario tendria que reiniciarla.
        emitir(evt="fatal", mensaje=str(e))
        return True


def bucle_tuberia():
    """Escritorio y Android: las ordenes llegan por stdin."""
    for linea in sys.stdin:
        if not procesar(linea):
            break


def bucle_archivo():
    """
    iOS: las ordenes se leen de un archivo que la app va rellenando.

    Se lleva la cuenta de las lineas ya atendidas en vez de borrar el archivo,
    porque borrarlo mientras la app escribe produce ordenes perdidas.
    """
    Path(ARCHIVO_ENTRADA).touch(exist_ok=True)
    atendidas = 0
    while True:
        try:
            with open(ARCHIVO_ENTRADA, "r", encoding="utf-8") as f:
                # Una linea sin '\n' esta a medio escribir: se deja para luego.
                lineas = [l for l in f.readlines() if l.endswith("\n")]
        except Exception:
            lineas = []

        if len(lineas) > atendidas:
            pendientes = lineas[atendidas:]
            atendidas = len(lineas)
            for linea in pendientes:
                if not procesar(linea):
                    return
        else:
            time.sleep(0.15)


def main():
    Path(DIR_DATOS).mkdir(parents=True, exist_ok=True)
    if DIR_CANAL:
        Path(DIR_CANAL).mkdir(parents=True, exist_ok=True)

    emitir(evt="listo_para_ordenes", version_app=VERSION_MOTOR,
           canal="archivo" if DIR_CANAL else "tuberia")

    if DIR_CANAL:
        bucle_archivo()
    else:
        bucle_tuberia()

    # Al salir se espera a que la tarea en curso termine. Sin esto, pedir
    # "salir" justo despues de "descargar" matarIa la descarga a medias y
    # dejarIa archivos .part sueltos.
    if _trabajo is not None and _trabajo.is_alive():
        _trabajo.join(timeout=600)
    return 0


if __name__ == "__main__":
    sys.exit(main())
