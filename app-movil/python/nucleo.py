#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Nucleo compartido del Gestor de Descargas (version movil).

Logica pura, sin interfaz y sin estado global: parseo de URLs, seleccion de
formato, lectura de calidades y traduccion de errores. Todo lo que aqui vive
esta probado y no depende de la terminal, de Flutter ni del sistema operativo,
asi que se puede ejercitar con pruebas normales en cualquier maquina.
"""

from __future__ import annotations

import math
import re


# =============================================================================
#  FORMATEO
# =============================================================================

def formatear_peso(bytes_size):
    """Peso legible con un decimal (ej. 457.3MB)."""
    try:
        bytes_size = float(bytes_size or 0)
    except (TypeError, ValueError):
        return "0.0B"
    if bytes_size <= 0:
        return "0.0B"
    nombres = ("B", "KB", "MB", "GB", "TB", "PB")
    i = min(int(math.floor(math.log(bytes_size, 1024))), len(nombres) - 1)
    return f"{round(bytes_size / math.pow(1024, i), 1)}{nombres[i]}"


def formatear_tiempo(segundos):
    try:
        segundos = float(segundos or 0)
    except (TypeError, ValueError):
        return "0.0s"
    if segundos <= 0:
        return "0.0s"
    if segundos < 60:
        return f"{segundos:.1f}s"
    minutos, segs = divmod(int(segundos), 60)
    if minutos < 60:
        return f"{minutos}m {segs}s"
    horas, minutos = divmod(minutos, 60)
    return f"{horas}h {minutos}m {segs}s"


# =============================================================================
#  ANALIZADOR DE URLS
# =============================================================================

class AnalizadorURLs:
    """
    Convierte texto libre en una lista limpia de URLs.

    En movil el texto llega de pegar desde el portapapeles o del menu
    Compartir, asi que hay que tolerar basura: saltos de linea, texto alrededor
    del enlace, parametros de rastreo y el mismo enlace repetido.
    """

    PARAMS_BASURA = {
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content",
        "fbclid", "gclid", "igshid", "igsh", "si", "feature", "ref", "ref_src",
        "_nc_cat", "mibextid", "share_id", "is_from_webapp", "sender_device",
        "web_id", "_r", "_t",
    }

    NORMALIZAR = [
        (re.compile(r"^https?://m\.youtube\.com", re.I), "https://www.youtube.com"),
        (re.compile(r"^https?://m\.facebook\.com", re.I), "https://www.facebook.com"),
    ]

    RE_URL = re.compile(r"(https?://[^\s\"'<>;,\]\)]+)", re.I)

    @classmethod
    def _limpiar_parametros(cls, url):
        if "?" not in url:
            return url
        try:
            from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

            partes = urlsplit(url)
            query = [(k, v) for k, v in parse_qsl(partes.query, keep_blank_values=True)
                     if k.lower() not in cls.PARAMS_BASURA]
            return urlunsplit((partes.scheme, partes.netloc, partes.path,
                               urlencode(query), partes.fragment))
        except Exception:
            return url

    @classmethod
    def _normalizar(cls, url):
        url = url.strip().strip(".,;|)]\"'")
        for patron, reemplazo in cls.NORMALIZAR:
            url = patron.sub(reemplazo, url)
        return cls._limpiar_parametros(url)

    @classmethod
    def analizar(cls, texto):
        """Devuelve (urls_unicas, total_crudas, duplicados)."""
        if not texto:
            return [], 0, 0

        texto = texto.replace("undefined", " ")
        texto = re.sub(r"[\r\n\t]+", ";", texto)

        crudas = []
        for bloque in texto.split(";"):
            bloque = bloque.strip()
            if not bloque:
                continue
            crudas.extend(cls.RE_URL.findall(bloque))

        normalizadas = [cls._normalizar(u) for u in crudas]
        normalizadas = [u for u in normalizadas if u]
        unicas = list(dict.fromkeys(normalizadas))
        return unicas, len(crudas), len(crudas) - len(unicas)


# =============================================================================
#  SELECCION DE FORMATO
# =============================================================================

def selector_formato(altura=None, solo_audio=False):
    """
    Cadena de seleccion de formato de yt-dlp, con respaldos en cascada para
    que nunca falle por pedir una calidad que el video no tiene.
    """
    if solo_audio:
        return "bestaudio/best"
    if not altura:
        return "bv*+ba/b"
    return (f"bv*[height<={altura}]+ba/b[height<={altura}]"
            f"/bv*[height<={altura}]/b[height<={altura}]/bv*+ba/b")


def selector_sin_fusion(altura=None):
    """
    Variante para cuando ffmpeg NO esta disponible: solo formatos progresivos
    (una sola pista con video y audio juntos). Da menos calidad pero el archivo
    sale reproducible sin fusionar nada.

    Dentro de la altura pedida se prefiere MP4, que iPhone y iPad reproducen.
    Las variantes sin filtro de codec cubren sitios que no informan los codecs.
    """
    con_pistas = "[vcodec!=none][acodec!=none]"
    directo = "[protocol^=http]"
    mp4 = [f"b[ext=mp4]{directo}", f"b[ext=mp4]{con_pistas}", "b[ext=mp4]"]
    resto = [f"b{con_pistas}", "b"]
    if not altura:
        return "/".join(mp4 + resto)
    tope = f"[height<={altura}]"
    en_tope = [f"b{tope}[ext=mp4]{directo}",
               f"b{tope}[ext=mp4]{con_pistas}", f"b{tope}[ext=mp4]",
               f"b{tope}{con_pistas}"]
    return "/".join(en_tope + mp4 + resto)


def selector_fusion_nativa(altura=None, av1=False):
    """
    Variante para iPhone y iPad: video y audio por separado, que la app une.
    Solo codecs que Apple entiende: H.264, y AV1 si el aparato lo decodifica.
    Si el sitio no ofrece pistas separadas, se cae a selector_sin_fusion.
    """
    tope = f"[height<={altura}]" if altura else ""
    audio = "ba[ext=m4a][protocol^=http]"
    opciones = []
    if av1:
        opciones.append(
            f"bv[vcodec^=av01][height>1080]{tope}[protocol^=http]+{audio}")
    opciones.append(f"bv[vcodec^=avc1]{tope}[protocol^=http]+{audio}")
    return "/".join(opciones + [selector_sin_fusion(altura)])


def calidades_disponibles(info):
    """
    Resume los formatos de un video en una fila por altura, quedandose con la
    variante mas pesada de cada una (suele ser la de mejor codec).
    """
    if not info:
        return []
    if info.get("_type") == "playlist":
        entradas = [e for e in (info.get("entries") or []) if e]
        info = entradas[0] if entradas else {}

    por_altura = {}
    tiene_progresivo = {}
    for f in info.get("formats") or []:
        altura = f.get("height")
        if not altura or f.get("vcodec") == "none":
            continue
        tam = f.get("filesize") or f.get("filesize_approx") or 0
        progresivo = f.get("acodec") not in (None, "none")
        tiene_progresivo[altura] = tiene_progresivo.get(altura, False) or progresivo
        registro = por_altura.get(altura)
        if registro is None or tam > registro["tam"]:
            por_altura[altura] = {
                "altura": altura,
                "fps": f.get("fps"),
                "ext": f.get("ext") or "?",
                "tam": tam,
            }

    salida = []
    for altura, reg in por_altura.items():
        reg["progresivo"] = tiene_progresivo.get(altura, False)
        salida.append(reg)
    return sorted(salida, key=lambda x: x["altura"], reverse=True)


# =============================================================================
#  DIAGNOSTICO DE ERRORES
# =============================================================================

def diagnosticar(error):
    """
    Traduce el error tecnico de yt-dlp a una causa accionable en espanol.

    El orden importa: primero lo especifico, luego lo generico. "ffmpeg not
    found" contiene "not found" y se confundiria con un 404.
    """
    m = str(error).lower()

    if "ffmpeg" in m or "ffprobe" in m or "postprocessing" in m:
        return {"causa": "Falta ffmpeg para unir video y audio.",
                "accion": "reinstalar", "codigo": "ffmpeg"}
    if "no space" in m or "disk full" in m:
        return {"causa": "No queda espacio en el dispositivo.",
                "accion": "liberar_espacio", "codigo": "espacio"}
    if "certificate_verify_failed" in m or "certificate verify failed" in m:
        return {"causa": "No se pudo verificar la conexion segura (certificados).",
                "accion": "reinstalar", "codigo": "certificado"}
    if "410" in m:
        return {"causa": "El enlace caduco.",
                "accion": "recopiar_url", "codigo": "410"}
    if "403" in m or "forbidden" in m:
        return {"causa": "El sitio denego el acceso.",
                "accion": "actualizar_motor", "codigo": "403"}
    # Palabra completa: "page" o "message" no deben contar como "age".
    if re.search(r"\bage\b", m) and ("confirm" in m or "verif" in m or "restrict" in m):
        return {"causa": "El video pide verificacion de edad.",
                "accion": "cookies", "codigo": "edad"}
    if any(t in m for t in ("login", "log in", "sign in", "private video",
                            "is private", "members only", "members-only",
                            "authenticat", "subscription", "premium")):
        return {"causa": "El video es privado o pide iniciar sesion.",
                "accion": "cookies", "codigo": "sesion"}
    if "geo" in m or "not available in your country" in m \
            or "not available from your location" in m:
        return {"causa": "El video esta bloqueado en tu pais.",
                "accion": "vpn", "codigo": "geo"}
    if "unsupported url" in m or "no suitable extractor" in m:
        return {"causa": "Ese sitio no esta soportado.",
                "accion": "verificar_url", "codigo": "sin_extractor"}
    if "404" in m or "video unavailable" in m or "has been removed" in m \
            or "not found" in m:
        return {"causa": "El video ya no existe.",
                "accion": "ninguna", "codigo": "404"}
    if any(t in m for t in ("timed out", "timeout", "connection", "resolve",
                            "network", "unreachable", "ssl", "certificate")):
        return {"causa": "Problema de conexion.",
                "accion": "reintentar", "codigo": "red"}
    return {"causa": "El sitio cambio y el motor no pudo leerlo.",
            "accion": "actualizar_motor", "codigo": "desconocido"}
