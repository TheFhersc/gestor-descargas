"""
Resuelve los retos de JavaScript de YouTube con JavaScriptCore, el motor que
ya trae el sistema en iPhone, iPad y Mac. Sustituye a deno donde no se pueden
ejecutar programas (iOS).

registrar() debe llamarse despues de importar yt_dlp, y de nuevo si el
actualizador lo recarga.
"""

import ctypes
import os

_MARCO = "/System/Library/Frameworks/JavaScriptCore.framework"


def _cargar():
    jsc = ctypes.CDLL(_MARCO + "/JavaScriptCore")
    p, n = ctypes.c_void_p, ctypes.c_size_t
    firmas = {
        "JSGlobalContextCreate": (p, [p]),
        "JSGlobalContextRelease": (None, [p]),
        "JSStringCreateWithUTF8CString": (p, [ctypes.c_char_p]),
        "JSStringRelease": (None, [p]),
        "JSEvaluateScript": (p, [p, p, p, p, ctypes.c_int, ctypes.POINTER(p)]),
        "JSValueToStringCopy": (p, [p, p, ctypes.POINTER(p)]),
        "JSStringGetMaximumUTF8CStringSize": (n, [p]),
        "JSStringGetUTF8CString": (n, [p, ctypes.c_char_p, n]),
    }
    for nombre, (salida, entrada) in firmas.items():
        funcion = getattr(jsc, nombre)
        funcion.restype, funcion.argtypes = salida, entrada
    return jsc


def ejecutar(codigo):
    """Ejecuta el codigo y devuelve lo que haya escrito con console.log."""
    jsc = _cargar()
    programa = (
        "var __salida = [];"
        "globalThis.console = {"
        " log: function (s) { __salida.push(String(s)); },"
        " warn: function () {}, error: function () {},"
        " info: function () {}, debug: function () {} };\n"
        + codigo
        + "\n;__salida.join('\\n');"
    )
    contexto = jsc.JSGlobalContextCreate(None)
    fuente = jsc.JSStringCreateWithUTF8CString(programa.encode("utf-8"))
    try:
        error = ctypes.c_void_p()
        valor = jsc.JSEvaluateScript(
            contexto, fuente, None, None, 1, ctypes.byref(error))
        texto = _a_texto(jsc, contexto, error.value or valor)
        if error.value:
            raise RuntimeError(f"JavaScriptCore: {texto[:300]}")
        return texto
    finally:
        jsc.JSStringRelease(fuente)
        jsc.JSGlobalContextRelease(contexto)


def _a_texto(jsc, contexto, valor):
    cadena = jsc.JSValueToStringCopy(contexto, valor, None)
    if not cadena:
        return ""
    try:
        tam = jsc.JSStringGetMaximumUTF8CStringSize(cadena)
        buffer = ctypes.create_string_buffer(tam)
        jsc.JSStringGetUTF8CString(cadena, buffer, tam)
        return buffer.value.decode("utf-8", "replace")
    finally:
        jsc.JSStringRelease(cadena)


def registrar():
    """Da de alta el proveedor en yt-dlp. Devuelve False si no se puede."""
    if not os.path.exists(_MARCO):
        return False
    try:
        from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP
        from yt_dlp.extractor.youtube.jsc._registry import _jsc_providers
        from yt_dlp.extractor.youtube.jsc.provider import (
            JsChallengeProviderError,
            register_preference,
            register_provider,
        )
        from yt_dlp.extractor.youtube.pot._provider import (
            BuiltinIEContentProvider)
        _cargar()
    except Exception:
        return False

    if "JavaScriptCore" in _jsc_providers.value:
        return True

    class JavaScriptCoreJCP(EJSBaseJCP, BuiltinIEContentProvider):
        PROVIDER_NAME = "jscore"
        JS_RUNTIME_NAME = "jscore"

        def is_available(self):
            return self._available

        def _run_js_runtime(self, stdin, /):
            try:
                return ejecutar(stdin)
            except RuntimeError as e:
                raise JsChallengeProviderError(str(e)) from e

    register_provider(JavaScriptCoreJCP)
    register_preference(JavaScriptCoreJCP)(lambda proveedor, retos: 1100)
    return True
