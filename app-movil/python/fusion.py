"""
Descarga con union nativa, para iPhone y iPad (sin ffmpeg).

yt-dlp baja el video y el audio por separado y la app los une con las
herramientas de Apple. El motor pide la union con el evento 'fusionar' y la
app responde con la orden 'fusionado'.
"""

import os
import threading
from pathlib import Path

ACTIVA = os.environ.get("GD_FUSION") == "1"
AV1 = os.environ.get("GD_AV1") == "1"

_respuesta = threading.Event()
_resultado = {}


def responder(orden):
    """Recibe la orden 'fusionado' de la app."""
    _resultado.clear()
    _resultado.update(orden)
    _respuesta.set()


def _unir(emitir, indice, video, audio, salida):
    _respuesta.clear()
    emitir(evt="fusionar", indice=indice, video=video, audio=audio,
           salida=salida)
    if not _respuesta.wait(timeout=900):
        raise RuntimeError("La app no respondio al unir video y audio.")
    if not _resultado.get("ok"):
        raise RuntimeError(
            f"No pude unir video y audio: {_resultado.get('error')}")


def descargar(ydl, url, destino, lote, emitir):
    """Equivale a extract_info(download=True), uniendo las pistas si hay dos."""
    info = ydl.extract_info(url, download=False)
    if not info:
        return None
    pistas = info.get("requested_formats") or []
    if len(pistas) != 2:
        return ydl.process_ie_result(info, download=True)

    final = str(Path(ydl.prepare_filename(info)).with_suffix(".mp4"))
    if os.path.exists(final):
        return {**info, "filepath": final, "requested_downloads": []}

    temporal = Path(destino) / ".temp"
    temporal.mkdir(parents=True, exist_ok=True)
    tamanos = [p.get("filesize") or p.get("filesize_approx") or 0
               for p in pistas]
    lote.total_conjunto = sum(tamanos) if all(tamanos) else 0
    lote.bytes_previos = 0

    partes = []
    try:
        for pista in pistas:
            datos = dict(info)
            del datos["requested_formats"]
            datos.update(pista)
            ruta = str(temporal / f"{info['id']}.f{pista['format_id']}"
                                  f".{pista['ext']}")
            correcto, _ = ydl.dl(ruta, datos)
            if not correcto:
                raise RuntimeError("La descarga de una pista fallo.")
            partes.append(ruta)
            lote.bytes_previos += os.path.getsize(ruta)

        _unir(emitir, lote.indice, partes[0], partes[1], final)
    finally:
        lote.total_conjunto = lote.bytes_previos = 0

    lote.bytes_video = os.path.getsize(final)
    for ruta in partes:
        os.remove(ruta)

    video = pistas[0]
    return {**info, "filepath": final,
            "requested_downloads": [{"filepath": final,
                                     "width": video.get("width"),
                                     "height": video.get("height")}]}
