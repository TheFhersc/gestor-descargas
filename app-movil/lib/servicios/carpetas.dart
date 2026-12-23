import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'plataforma.dart';

/// Carpetas donde se puede guardar cada descarga.
///
/// La elegida se anota como texto: vacio es la general, un nombre es una
/// subcarpeta de la general y una ruta completa es una carpeta externa (solo
/// Mac). En iOS la carpeta de la app cambia de ruta al reinstalar, por eso las
/// subcarpetas nunca se guardan completas.
class Carpetas {
  static const _claveElegida = 'carpeta';
  static const _claveExternas = 'carpetas_extra';
  static const _marcaIOS = '/Documents/Descargas/';

  /// Carpeta general: en la Mac la de Ajustes; en iOS siempre la de la app.
  static Future<String> base() async {
    if (!Platform.isIOS) {
      final prefs = await SharedPreferences.getInstance();
      final ajustes = prefs.getString('destino');
      if (ajustes != null) return ajustes;
    }
    return (await Plataforma.carpetaDescargasInicial()).path;
  }

  static String resolver(String base, String eleccion) {
    if (eleccion.isEmpty) return base;
    if (eleccion.startsWith('/')) return eleccion;
    return '$base/$eleccion';
  }

  static String etiqueta(String eleccion) => eleccion.isEmpty
      ? 'Descargas (general)'
      : eleccion.split('/').where((p) => p.isNotEmpty).last;

  static List<String> subcarpetas(String base) {
    final carpeta = Directory(base);
    if (!carpeta.existsSync()) return [];
    return [
      for (final d in carpeta.listSync().whereType<Directory>())
        d.path.split('/').last,
    ].where((n) => !n.startsWith('.') && !n.endsWith('.app')).toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  /// Por que no sirve un nombre de carpeta, o null si sirve.
  static String? errorDeNombre(String nombre) {
    final n = nombre.trim();
    if (n.isEmpty) return 'Escribe un nombre.';
    if (n.startsWith('.')) return 'No puede empezar con punto.';
    if (n.contains('/') || n.contains(':')) return 'No uses / ni :';
    if (n.length > 60) return 'Usa 60 letras como máximo.';
    return null;
  }

  /// Crea la subcarpeta y devuelve su nombre. Si ya habia una igual (sin
  /// distinguir mayusculas) devuelve esa.
  static String crear(String base, String nombre) {
    final n = nombre.trim();
    for (final existente in subcarpetas(base)) {
      if (existente.toLowerCase() == n.toLowerCase()) return existente;
    }
    Directory('$base/$n').createSync(recursive: true);
    return n;
  }

  /// La ultima carpeta elegida, o la general si ya no existe.
  static Future<String> elegida(String base) async {
    final prefs = await SharedPreferences.getInstance();
    final eleccion = prefs.getString(_claveElegida) ?? '';
    return Directory(resolver(base, eleccion)).existsSync() ? eleccion : '';
  }

  static Future<void> elegir(String eleccion) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_claveElegida, eleccion);
    if (!eleccion.startsWith('/')) return;
    final previas = prefs.getStringList(_claveExternas) ?? const <String>[];
    await prefs.setStringList(_claveExternas,
        [eleccion, ...previas.where((r) => r != eleccion)].take(8).toList());
  }

  /// Carpetas de fuera de la general que se han usado antes (solo Mac).
  static Future<List<String>> externas() async {
    final prefs = await SharedPreferences.getInstance();
    return [
      for (final r in prefs.getStringList(_claveExternas) ?? const <String>[])
        if (Directory(r).existsSync()) r,
    ];
  }

  /// Lo que sigue a la carpeta de descargas de la app en una ruta de iOS.
  static String? relativaIOS(String ruta) {
    final i = ruta.indexOf(_marcaIOS);
    return i < 0 ? null : ruta.substring(i + _marcaIOS.length);
  }
}
