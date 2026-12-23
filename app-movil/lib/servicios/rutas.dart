import 'dart:io';

import 'carpetas.dart';

/// Nombre legible de una carpeta, sin la ruta interna del sistema.
String rutaAmigable(String ruta) {
  if (Platform.isIOS) {
    const raiz = 'Archivos › Gestor Descargas › Descargas';
    if (ruta.endsWith('/Documents/Descargas')) return raiz;
    final resto = Carpetas.relativaIOS(ruta);
    if (resto != null) return '$raiz › ${resto.split('/').join(' › ')}';
  }
  final casa = Platform.environment['HOME'];
  var corta = ruta;
  if (casa != null && ruta.startsWith('$casa/')) {
    corta = ruta.substring(casa.length + 1);
  }
  const traducidas = {
    'Downloads': 'Descargas',
    'Documents': 'Documentos',
    'Desktop': 'Escritorio',
    'Movies': 'Películas',
    'Volumes': 'Discos',
  };
  return corta
      .split(Platform.pathSeparator)
      .where((p) => p.isNotEmpty)
      .map((p) => traducidas[p] ?? p)
      .join(' › ');
}
