import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Diferencias entre las cinco plataformas, reunidas en un solo sitio.
///
/// El resto de la app no pregunta nunca "¿estoy en Windows?": pide lo que
/// necesita y esta clase resuelve cómo se consigue en cada sistema. Así, si
/// mañana cambia la forma de localizar ffmpeg en Android, se toca solo aquí.
class Plataforma {
  // --- Clasificación ---------------------------------------------------------

  static bool get esEscritorio =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  static bool get esMovil => Platform.isAndroid || Platform.isIOS;

  /// Nombre corto para mostrar y para elegir el binario correcto.
  static String get nombre {
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isLinux) return 'linux';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return 'desconocida';
  }

  /// Si el sistema permite lanzar un proceso hijo.
  ///
  /// Es la diferencia que más condiciona el diseño: iOS lo prohíbe, así que
  /// allí ni Python ni ffmpeg pueden ejecutarse como programas sueltos.
  static bool get permiteProcesos => !Platform.isIOS;

  // --- ffmpeg ----------------------------------------------------------------

  /// Nombre del ejecutable de ffmpeg en este sistema.
  static String get binarioFfmpeg =>
      Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';

  /// Busca ffmpeg y devuelve su ruta, o null si no hay forma de ejecutarlo.
  ///
  /// Orden de búsqueda:
  ///   1. El que la app lleva dentro (lo normal en escritorio).
  ///   2. El del sistema, si el usuario ya tiene uno instalado.
  ///   3. En Android, el que viaja en la carpeta de librerías nativas, que es
  ///      el único sitio desde el que el sistema permite ejecutar binarios.
  ///   4. En iOS: null. No se puede ejecutar nada; la fusión tendría que
  ///      hacerla Dart con una librería enlazada.
  static Future<String?> buscarFfmpeg() async {
    if (Platform.isIOS) return null;

    // 1. El que la app lleva dentro: es el que funciona en cualquier equipo.
    for (final carpeta in _carpetasRecursos()) {
      final ruta = '$carpeta${Platform.pathSeparator}$binarioFfmpeg';
      if (await _funciona(ruta)) return ruta;
    }

    // 2. Rutas absolutas conocidas. Se prueban antes que `which` porque una
    // app lanzada desde Finder no hereda el PATH de la terminal.
    for (final ruta in _rutasConocidas()) {
      if (await _funciona(ruta)) return ruta;
    }

    // 3. En el PATH, por si esta en un sitio no previsto.
    try {
      final cual = Platform.isWindows ? 'where' : 'which';
      final r = await Process.run(cual, [binarioFfmpeg]);
      if (r.exitCode == 0) {
        final ruta = (r.stdout as String).trim().split('\n').first.trim();
        if (ruta.isNotEmpty && await _funciona(ruta)) return ruta;
      }
    } catch (_) {
      // Sin shell disponible: se sigue sin el.
    }

    // 4. Android: libffmpeg.so en la carpeta de librerias nativas.
    if (Platform.isAndroid) {
      final nativo = await _ffmpegAndroid();
      if (nativo != null) return nativo;
    }

    return null;
  }

  /// Que exista el archivo no basta: tiene que poder ejecutarse.
  static Future<bool> _funciona(String ruta) async {
    if (!await File(ruta).exists()) return false;
    try {
      return (await Process.run(ruta, ['-version'])).exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Sitios donde ffmpeg suele estar instalado en cada sistema.
  static List<String> _rutasConocidas() {
    if (Platform.isMacOS) {
      return [
        '/opt/homebrew/bin/ffmpeg', // Homebrew en Apple Silicon
        '/usr/local/bin/ffmpeg', // Homebrew en Intel
        '/opt/local/bin/ffmpeg', // MacPorts
      ];
    }
    if (Platform.isLinux) {
      return ['/usr/bin/ffmpeg', '/usr/local/bin/ffmpeg', '/snap/bin/ffmpeg'];
    }
    if (Platform.isWindows) {
      return [
        r'C:\ffmpeg\bin\ffmpeg.exe',
        r'C:\Program Files\ffmpeg\bin\ffmpeg.exe',
      ];
    }
    return const [];
  }

  /// Carpetas donde puede quedar un ffmpeg incluido con la app.
  ///
  /// En macOS van en Contents/MacOS, copiados y firmados al compilar por
  /// scripts/incluir_ffmpeg.sh.
  static List<String> _carpetasRecursos() {
    final exe = File(Platform.resolvedExecutable).parent.path;
    if (Platform.isMacOS) {
      return [exe]; // .app/Contents/MacOS
    }
    if (Platform.isLinux) {
      return ['$exe/data/flutter_assets/bin', exe];
    }
    return [exe, '$exe\\data\\flutter_assets\\bin'];
  }

  /// En Android los binarios solo se pueden ejecutar desde la carpeta de
  /// librerías nativas, y deben llamarse lib*.so para que el instalador los
  /// extraiga y les ponga permiso de ejecución.
  static Future<String?> _ffmpegAndroid() async {
    try {
      final soporte = await getApplicationSupportDirectory();
      final base = soporte.parent.path; // /data/data/<paquete>
      for (final candidata in [
        '$base/lib/libffmpeg.so',
        '$base/lib/arm64/libffmpeg.so',
      ]) {
        if (await File(candidata).exists()) return candidata;
      }
    } catch (_) {}
    return null;
  }

  // --- Carpeta de descargas --------------------------------------------------

  /// Carpeta donde se guardan los videos la primera vez, antes de que el
  /// usuario elija otra. Cada sistema tiene su convención.
  static Future<Directory> carpetaDescargasInicial() async {
    Directory? elegida;

    if (esEscritorio) {
      // En escritorio, la carpeta de Descargas del usuario es lo esperable.
      try {
        elegida = await getDownloadsDirectory();
      } catch (_) {}
      elegida ??= await getApplicationDocumentsDirectory();
      final destino = Directory(
        '${elegida.path}${Platform.pathSeparator}GestorDescargas',
      );
      return _asegurar(destino);
    }

    if (Platform.isAndroid) {
      // Carpeta pública: así los videos aparecen en la galería y en el
      // explorador de archivos, no escondidos dentro de la app.
      final publica = Directory('/storage/emulated/0/Download/GestorDescargas');
      try {
        return await _asegurar(publica);
      } catch (_) {
        // Sin permiso todavía: se usa la privada y se reintenta más adelante.
      }
    }

    // iOS y respaldo de Android: la carpeta de la app, que en iOS es la única
    // escribible y además se ve desde la app Archivos.
    final docs = await getApplicationDocumentsDirectory();
    return _asegurar(
      Directory('${docs.path}${Platform.pathSeparator}Descargas'),
    );
  }

  static Future<Directory> _asegurar(Directory d) async {
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  // --- Mensajes al usuario ---------------------------------------------------

  /// Explicación de por qué la calidad está limitada, cuando lo está.
  static String? avisoCalidad(bool hayFfmpeg) {
    // En iPhone y iPad las pistas las une la propia app: no hay limite.
    if (hayFfmpeg || Platform.isIOS) return null;
    return 'No encontré ffmpeg. Sin él solo se pueden descargar calidades que '
        'ya traen video y audio juntos, normalmente hasta 720p.';
  }
}
