import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_descargas/pantallas/inicio.dart';
import 'package:gestor_descargas/servicios/carpetas.dart';
import 'package:gestor_descargas/servicios/historial.dart';
import 'package:gestor_descargas/servicios/motor_python.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cola_test.dart' show esperar;

/// No arranca Python: solo anota a que carpeta se pidio cada descarga.
class MotorFalso extends MotorPython {
  final destinos = <String>[];
  final pedidas = <String>[];
  int canceladas = 0;

  @override
  Future<void> cancelar() async => canceladas++;

  @override
  Future<void> iniciar() async {}

  @override
  Future<void> descargar({
    required String urls,
    required String destino,
    int? altura,
    bool soloAudio = false,
    String formatoAudio = 'm4a',
  }) async {
    destinos.add(destino);
    pedidas.add('$urls|$altura|$soloAudio');
  }
}

void main() {
  late Directory base;
  setUp(() => base = Directory.systemTemp.createTempSync('gd'));
  tearDown(() => base.deleteSync(recursive: true));

  test('nombres, subcarpetas y duplicados', () {
    for (final malo in ['', '  ', '.temp', 'a/b', 'a:b', 'x' * 61]) {
      expect(Carpetas.errorDeNombre(malo), isNotNull, reason: malo);
    }
    expect(Carpetas.crear(base.path, ' Música '), 'Música');
    expect(Carpetas.crear(base.path, 'música'), 'Música');
    Directory('${base.path}/.temp').createSync();
    expect(Carpetas.subcarpetas(base.path), ['Música']);
  });

  test('en iOS se conserva la subcarpeta y distingue copias', () {
    const raiz = '/var/x/Data/Application/A/Documents/Descargas';
    expect(Carpetas.relativaIOS('$raiz/Música/v.mp4'), 'Música/v.mp4');
    expect(Carpetas.relativaIOS('$raiz/v.mp4'), 'v.mp4');
    Registro r(String ruta) => Registro(
        titulo: '',
        ruta: ruta,
        resolucion: '',
        plataforma: '',
        fecha: DateTime(2026));
    expect(r('$raiz/Música/v.mp4').clave, isNot(r('$raiz/v.mp4').clave));
  });

  testWidgets('crear carpeta, descargar en ella y reintentar en la misma',
      (tester) async {
    SharedPreferences.setMockInitialValues({'destino': base.path});
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final motor = MotorFalso();
    await tester.pumpWidget(ChangeNotifierProvider<MotorPython>.value(
      value: motor,
      child: const MaterialApp(home: PantallaInicio()),
    ));
    await esperar(tester);
    Future<void> tocar(String texto) async {
      await tester.tap(find.text(texto).last);
      await esperar(tester);
      // No pumpAndSettle: la barra de progreso no para de animarse.
      await tester.pump(const Duration(seconds: 1));
    }

    await tocar('Guardar en: Descargas (general)');
    await tocar('Nueva carpeta…');
    await tester.enterText(find.byType(TextField).last, 'Música');
    await tocar('Crear');
    expect(find.text('Guardar en: Música'), findsOneWidget);
    expect(Directory('${base.path}/Música').existsSync(), isTrue);

    await tester.enterText(find.byType(TextField).first, 'https://a.test/uno');
    await tocar('Descargar');
    expect(motor.destinos, ['${base.path}/Música']);

    motor.recibirParaPrueba(
        jsonEncode({'evt': 'video_error', 'indice': 1, 'causa': 'Fallo X'}));
    motor.recibirParaPrueba(jsonEncode({'evt': 'fin_lote'}));
    await esperar(tester);
    await tocar('Guardar en: Música');
    await tocar('Descargas (general)');
    await tocar('Reintentar');
    expect(motor.destinos.last, '${base.path}/Música');
    expect(find.text('Guardar en: Descargas (general)'), findsOneWidget);
  });
}
