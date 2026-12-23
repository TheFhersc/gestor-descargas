import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'carpetas.dart';

/// Una descarga terminada, tal como se muestra en el historial.
class Registro {
  Registro({
    required this.titulo,
    required this.ruta,
    required this.resolucion,
    required this.plataforma,
    required this.fecha,
  });

  final String titulo;
  final String ruta;
  final String resolucion;
  final String plataforma;
  final DateTime fecha;

  String get nombre => ruta.split(Platform.pathSeparator).last;

  /// Identifica el archivo. En iOS la ruta completa cambia al reinstalar.
  String get clave => Carpetas.relativaIOS(ruta) ?? ruta;

  Map<String, String> aMapa() => {
        'titulo': titulo,
        'ruta': ruta,
        'resolucion': resolucion,
        'plataforma': plataforma,
        'fecha': fecha.toIso8601String(),
      };

  static Registro deMapa(Map<String, dynamic> m) => Registro(
        titulo: m['titulo'] as String? ?? '',
        ruta: m['ruta'] as String? ?? '',
        resolucion: m['resolucion'] as String? ?? '',
        plataforma: m['plataforma'] as String? ?? '',
        fecha: DateTime.tryParse(m['fecha'] as String? ?? '') ?? DateTime.now(),
      );

  /// Donde esta hoy el archivo. En iOS la carpeta de la app cambia de nombre
  /// al reinstalar, asi que se recompone con la parte que no cambia.
  Future<String> rutaActual() async {
    if (!Platform.isIOS) return ruta;
    final docs = await getApplicationDocumentsDirectory();
    return '${docs.path}/Descargas/${Carpetas.relativaIOS(ruta) ?? nombre}';
  }
}

/// Lista de las ultimas descargas. Quitar una no borra el archivo.
class Historial {
  static const _clave = 'historial';
  static const _maximo = 100;

  /// Avisa a las pantallas de que la lista cambio.
  static final cambios = ValueNotifier<int>(0);

  // Las escrituras van en fila: dos videos seguidos no deben pisarse.
  static Future<void> _cola = Future.value();

  static Future<List<Registro>> cargar() async {
    final prefs = await SharedPreferences.getInstance();
    return [
      for (final linea in prefs.getStringList(_clave) ?? const <String>[])
        Registro.deMapa(jsonDecode(linea) as Map<String, dynamic>),
    ];
  }

  static Future<void> _cambiar(List<Registro> Function(List<Registro>) f) {
    return _cola = _cola.then((_) async {
      final lista = f(await cargar());
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _clave,
        [for (final r in lista.take(_maximo)) jsonEncode(r.aMapa())],
      );
      cambios.value++;
    }).catchError((_) {});
  }

  /// Anota una descarga; si el archivo ya estaba, sube al principio.
  static Future<void> anotar(Registro nuevo) =>
      _cambiar((l) => [nuevo, ...l.where((r) => r.clave != nuevo.clave)]);

  static Future<void> quitar(Registro registro) =>
      _cambiar((l) => l.where((r) => r.ruta != registro.ruta).toList());

  static Future<void> vaciar() => _cambiar((_) => []);
}
