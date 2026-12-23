/// Una descarga en curso o terminada, tal como la pinta la interfaz.
class Descarga {
  final String url;

  /// Calidad pedida, para reintentar igual.
  final int? altura;
  final bool soloAudio;

  /// Carpeta elegida (ver Carpetas), para reintentar en la misma.
  final String carpeta;

  /// Ruta completa, fijada al entrar en la cola.
  String destino = '';

  String estado; // en_cola | descargando | listo | error | omitido
  int? pct;
  int bytes;
  int? totalBytes;
  double? velocidad;
  int? eta;

  String? titulo;
  String? plataforma;
  String? archivo;
  String? pesoLegible;
  String? resolucion;

  String? causa;
  String? accion;
  String? codigo;

  Descarga({
    required this.url,
    this.altura,
    this.soloAudio = false,
    this.carpeta = '',
    this.estado = 'en_cola',
    this.pct,
    this.bytes = 0,
    this.totalBytes,
    this.velocidad,
    this.eta,
  });

  bool get terminada =>
      estado == 'listo' || estado == 'error' || estado == 'omitido';

  /// Nombre a mostrar: el titulo real si el motor ya lo leyo, y si no la URL
  /// recortada, que al menos permite distinguir una descarga de otra.
  String get etiqueta {
    if (titulo != null && titulo!.isNotEmpty) return titulo!;
    final limpia = url.replaceFirst(RegExp(r'^https?://(www\.)?'), '');
    return limpia.length > 48 ? '${limpia.substring(0, 48)}...' : limpia;
  }

  String get velocidadLegible {
    final v = velocidad;
    if (v == null || v <= 0) return '';
    if (v > 1048576) return '${(v / 1048576).toStringAsFixed(1)} MB/s';
    return '${(v / 1024).toStringAsFixed(0)} KB/s';
  }

  String get etaLegible {
    final s = eta;
    if (s == null || s <= 0) return '';
    if (s < 60) return '${s}s';
    final m = s ~/ 60;
    if (m < 60) return '${m}m ${s % 60}s';
    return '${m ~/ 60}h ${m % 60}m';
  }
}

/// Una calidad disponible para un video concreto.
class Calidad {
  final int altura;
  final double? fps;
  final String ext;
  final int tam;
  final bool progresivo;

  Calidad({
    required this.altura,
    this.fps,
    required this.ext,
    required this.tam,
    required this.progresivo,
  });

  factory Calidad.desdeJson(Map<String, dynamic> j) => Calidad(
        altura: j['altura'] as int,
        fps: (j['fps'] as num?)?.toDouble(),
        ext: (j['ext'] as String?) ?? '?',
        tam: (j['tam'] as int?) ?? 0,
        progresivo: j['progresivo'] == true,
      );

  String get etiqueta =>
      fps != null && fps! > 0 ? '${altura}p${fps!.round()}' : '${altura}p';

  String get pesoAprox {
    if (tam <= 0) return 'tamano desconocido';
    if (tam > 1073741824) return '~${(tam / 1073741824).toStringAsFixed(1)} GB';
    return '~${(tam / 1048576).toStringAsFixed(0)} MB';
  }
}
