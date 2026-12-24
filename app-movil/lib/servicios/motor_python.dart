import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:serious_python/serious_python.dart';

import 'historial.dart';
import 'plataforma.dart';
import 'listas.dart';

/// Puente entre Flutter y el motor Python.
///
/// `SeriousPython.run()` ejecuta Python **dentro del proceso de la app**, en un
/// hilo de fondo. No devuelve un intérprete que se pueda lanzar como proceso
/// hijo, así que no hay stdin ni stdout que conectar.
///
/// Por eso el intercambio va por dos archivos `.jsonl` en la carpeta de
/// soporte de la app: Flutter escribe órdenes en uno y vigila el otro. Es el
/// mismo mecanismo en las cinco plataformas, lo cual además evita tener dos
/// caminos distintos que mantener.
class MotorPython extends ChangeNotifier {
  /// Funciones nativas de iOS (ver AppDelegate.swift).
  static const _medios = MethodChannel('gestor/medios');

  final _eventos = StreamController<Map<String, dynamic>>.broadcast();
  Completer<void>? _arrancado;
  Timer? _vigilante;
  File? _entrada;
  bool _enMarcha = false;

  Stream<Map<String, dynamic>> get eventos => _eventos.stream;
  bool get activo => _enMarcha;

  // --- Estado publicado ------------------------------------------------------
  String? versionMotor;
  String origenMotor = 'desconocido';
  bool hayFfmpeg = false;
  String? destinoPorDefecto;
  /// Los pone la pantalla principal, que lleva la cola: cuantos videos esperan
  /// turno y cuantos ya terminaron desde que empezo.
  int enEspera = 0;
  int hechos = 0;
  double _avance = 0; // de 0 a 10000
  double? _restante;
  String? rutaFfmpeg;
  String get plataforma => Plataforma.nombre;

  /// Arranca el motor. Idempotente: llamarlo dos veces no lo duplica.
  Future<void>? _inicio;

  /// Quien llame mientras arranca espera al mismo arranque.
  Future<void> iniciar() => _inicio ??= _arrancar().catchError((Object e) {
        _inicio = null;
        throw e;
      });

  Future<void> _arrancar() async {
    _enMarcha = true;
    _arrancado = Completer<void>();

    final soporte = await getApplicationSupportDirectory();
    final destino = await Plataforma.carpetaDescargasInicial();
    rutaFfmpeg = await Plataforma.buscarFfmpeg();
    final av1 = Platform.isIOS &&
        (await _medios.invokeMethod<bool>('admiteAv1') ?? false);

    // Canal de intercambio. Se vacía en cada arranque para no reprocesar
    // órdenes viejas ni releer eventos de la sesión anterior.
    final canal = Directory('${soporte.path}/canal');
    if (await canal.exists()) await canal.delete(recursive: true);
    await canal.create(recursive: true);

    _entrada = File('${canal.path}/entrada.jsonl');
    await _entrada!.writeAsString('');
    final salida = File('${canal.path}/salida.jsonl');
    await salida.writeAsString('');

    final entorno = <String, String>{
      'GD_DIR_DATOS': soporte.path,
      'GD_DIR_DESTINO': destino.path,
      'GD_CANAL': canal.path,
      'PYTHONUNBUFFERED': '1',
      if (rutaFfmpeg != null) 'GD_FFMPEG': rutaFfmpeg!,
      if (Platform.isIOS) 'GD_FUSION': '1',
      if (av1) 'GD_AV1': '1',
    };

    _vigilar(salida);

    // sync: false lo deja en un hilo de fondo; con true bloquearía la interfaz.
    unawaited(
      SeriousPython.run(
        appFileName: 'motor.py',
        environmentVariables: entorno,
        sync: false,
      ),
    );

    try {
      await _arrancado!.future.timeout(const Duration(seconds: 60));
    } catch (e) {
      _enMarcha = false;
      _vigilante?.cancel();
      rethrow;
    }

    await _escribir({'cmd': 'estado'});
  }

  /// Lee el archivo de eventos a medida que el motor lo va escribiendo.
  void _vigilar(File salida) {
    var leidas = 0;
    var leyendo = false;
    _vigilante?.cancel();
    _vigilante = Timer.periodic(const Duration(milliseconds: 120), (_) async {
      // Dos lecturas a la vez repetirian eventos.
      if (leyendo) return;
      leyendo = true;
      try {
        if (!await salida.exists()) return;
        // Solo se procesan líneas ya terminadas en '\n': la última puede
        // estar a medio escribir y, si se contara, se perdería para siempre.
        final lineas = (await salida.readAsString()).split('\n')..removeLast();
        for (var i = leidas; i < lineas.length; i++) {
          _recibir(lineas[i]);
        }
        leidas = lineas.length;
      } catch (_) {
        // Lectura a medio escribir: se reintenta en el siguiente ciclo.
      } finally {
        leyendo = false;
      }
    });
  }

  /// Para las pruebas: entrega un evento como si llegara del motor.
  @visibleForTesting
  void recibirParaPrueba(String linea) => _recibir(linea);

  void _recibir(String linea) {
    if (linea.trim().isEmpty) return;
    Map<String, dynamic> evento;
    try {
      evento = jsonDecode(linea) as Map<String, dynamic>;
    } catch (_) {
      debugPrint('[motor] línea no-JSON: $linea');
      return;
    }

    switch (evento['evt']) {
      case 'video_listo':
        unawaited(Historial.anotar(Registro(
          titulo: evento['titulo'] as String? ?? '',
          ruta: evento['archivo'] as String? ?? '',
          resolucion: evento['resolucion'] as String? ?? '',
          plataforma: evento['plataforma'] as String? ?? '',
          fecha: DateTime.now(),
        )));
        break;
      case 'fusionar':
        unawaited(_fusionar(evento));
        break;
      case 'listo_para_ordenes':
        if (_arrancado != null && !_arrancado!.isCompleted) {
          _arrancado!.complete();
        }
        break;
      case 'estado':
        versionMotor = evento['version_motor'] as String?;
        origenMotor = (evento['origen'] as String?) ?? 'desconocido';
        hayFfmpeg = evento['ffmpeg'] == true;
        destinoPorDefecto = evento['destino_por_defecto'] as String?;
        notifyListeners();
        break;
    }
    if (Platform.isIOS) unawaited(_segundoPlano(evento));
    _eventos.add(evento);
  }

  /// Pide a iOS que no pause la app mientras hay descargas (iOS 26 o mas).
  Future<void> _segundoPlano(Map<String, dynamic> e) async {
    switch (e['evt']) {
      case 'inicio_lote':
        // Repetirlo no hace nada si la tarea ya existe.
        await _medios.invokeMethod<void>('fondoIniciar');
        break;
      case 'progreso':
        final pct = e['pct'] as int?;
        if (pct == null) return;
        final total = hechos + 1 + enEspera;
        // Lo que se avanza es la parte de lo que falta, asi la barra nunca
        // retrocede ni se queda quieta al agregar muchos videos.
        final restante = enEspera + 1 - pct / 100;
        final antes = _restante;
        if (antes != null && restante < antes) {
          _avance += (10000 - _avance) * (antes - restante) / antes;
        }
        _restante = restante;
        await _medios.invokeMethod<void>('fondoProgreso', {
          'porcentaje': _avance.round(),
          'texto': 'Video ${hechos + 1} de $total: $pct %',
        });
        break;
      case 'fin_lote':
      case 'fatal':
        // Con videos en espera la tarea sigue: pedir otra con la app
        // minimizada no esta permitido.
        if (enEspera > 0) return;
        _avance = 0;
        _restante = null;
        await _medios.invokeMethod<void>('fondoFin');
        break;
    }
  }

  /// Une el video y el audio que el motor bajó por separado (solo iOS).
  Future<void> _fusionar(Map<String, dynamic> e) async {
    String? error;
    try {
      await _medios.invokeMethod<void>('unir', {
        'video': e['video'],
        'audio': e['audio'],
        'salida': e['salida'],
      });
    } on PlatformException catch (x) {
      error = x.message;
    }
    await enviar({'cmd': 'fusionado', 'ok': error == null, 'error': error});
  }

  /// Añade una orden al archivo que el motor vigila.
  Future<void> enviar(Map<String, dynamic> orden) async {
    await iniciar();
    await _escribir(orden);
  }

  Future<void> _escribir(Map<String, dynamic> orden) async {
    await _entrada?.writeAsString(
      '${jsonEncode(orden)}\n',
      mode: FileMode.append,
      flush: true,
    );
  }

  // --- Órdenes de alto nivel -------------------------------------------------

  int _consulta = 0;

  /// Titulos y enlaces de una lista. Falla con el motivo si no se pudo leer.
  Future<ListaVideos> listar(String url) async {
    final id = ++_consulta;
    final respuesta = eventos
        .firstWhere((e) =>
            (e['evt'] == 'lista' || e['evt'] == 'lista_error') && e['id'] == id)
        .timeout(const Duration(seconds: 90));
    await enviar({'cmd': 'listar', 'id': id, 'url': url});
    final Map<String, dynamic> e;
    try {
      e = await respuesta;
    } on TimeoutException {
      throw const ErrorDeLista('El sitio tardó demasiado en responder.');
    }
    if (e['evt'] == 'lista_error') {
      throw ErrorDeLista(e['causa'] as String? ?? 'No se pudo leer la lista.');
    }
    return ListaVideos(
      e['titulo'] as String? ?? 'Lista',
      [
        for (final v in e['videos'] as List)
          (url: v['url'] as String, titulo: v['titulo'] as String),
      ],
      recortada: e['recortada'] == true,
    );
  }

  Future<void> sondear(String url) => enviar({'cmd': 'sondear', 'url': url});

  Future<void> descargar({
    required String urls,
    required String destino,
    int? altura,
    bool soloAudio = false,
    String formatoAudio = 'm4a',
  }) =>
      enviar({
        'cmd': 'descargar',
        'urls': urls,
        'destino': destino,
        'altura': altura,
        'solo_audio': soloAudio,
        'formato_audio': formatoAudio,
      });

  Future<void> cancelar() => enviar({'cmd': 'cancelar'});
  Future<void> actualizarMotor() => enviar({'cmd': 'actualizar'});
  Future<void> revertirMotor() => enviar({'cmd': 'revertir'});

  /// Texto que explica la limitación de calidad, si la hay.
  String? get avisoCalidad => Plataforma.avisoCalidad(hayFfmpeg);

  @override
  void dispose() {
    _vigilante?.cancel();
    _enMarcha = false;
    _eventos.close();
    super.dispose();
  }
}
