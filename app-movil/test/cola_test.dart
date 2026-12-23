import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_descargas/pantallas/inicio.dart';
import 'package:gestor_descargas/servicios/historial.dart';
import 'package:gestor_descargas/servicios/motor_python.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'carpetas_test.dart' show MotorFalso;

void main() {
  Future<MotorPython> abrir(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final motor = MotorPython();
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: motor,
      child: const MaterialApp(home: PantallaInicio()),
    ));
    await esperar(tester);
    return motor;
  }

  testWidgets('Descargados muestra 5 y se vacia con la lista', (tester) async {
    SharedPreferences.setMockInitialValues({
      'destino': '/no/existe',
      'historial': [
        for (var i = 1; i <= 7; i++)
          jsonEncode({'titulo': 'Video $i', 'ruta': '/no/existe/$i.mp4'}),
      ],
    });
    await abrir(tester);
    expect(find.text('Video 5'), findsOneWidget);
    expect(find.text('Video 6'), findsNothing);
    expect(find.text('Cola'), findsNothing);

    await tester.runAsync(Historial.vaciar);
    await esperar(tester);
    expect(find.text('Descargados'), findsNothing);
    expect((await Historial.cargar()), isEmpty);
  });

  testWidgets('cola: de una en una, agregar, quitar, cancelar y errores',
      (tester) async {
    SharedPreferences.setMockInitialValues({'destino': '/no/existe'});
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final motor = MotorFalso();
    await tester.pumpWidget(ChangeNotifierProvider<MotorPython>.value(
      value: motor,
      child: const MaterialApp(home: PantallaInicio()),
    ));
    await esperar(tester);

    Future<void> evento(Map<String, Object> e) async {
      motor.recibirParaPrueba(jsonEncode(e));
      await esperar(tester);
    }

    Future<void> tocar(Finder f) async {
      await tester.tap(f);
      await esperar(tester);
    }

    Future<void> agregar(String urls, String boton) async {
      await tester.enterText(find.byType(TextField), urls);
      await tocar(find.text(boton));
    }

    List<String> pedidas() => [for (final p in motor.pedidas) p.split('|')[0]];

    await agregar('https://a.test/1;https://a.test/2', 'Descargar');
    expect(pedidas(), ['https://a.test/1']);
    expect(motor.enEspera, 1);

    // Mientras baja: otra calidad, y una repetida no se duplica.
    await tocar(find.text('720p'));
    await agregar('https://a.test/3;https://a.test/2', 'Agregar a la cola');
    expect(find.text('3 pendientes'), findsOneWidget);
    expect(motor.enEspera, 2);

    // Un error no detiene la cola.
    await evento({'evt': 'video_error', 'indice': 1, 'causa': 'Fallo X'});
    await evento({'evt': 'fin_lote'});
    expect(motor.pedidas.last, 'https://a.test/2|null|false');
    expect(find.text('Fallo X'), findsOneWidget);

    // Reintentar mientras baja otro: va al final.
    await tocar(find.text('Reintentar'));
    expect(find.text('Fallo X'), findsNothing);
    expect(pedidas().length, 2);

    // La X del que baja cancela y sigue con el siguiente.
    await tocar(find.byTooltip('Quitar').first);
    expect(motor.canceladas, 1);
    expect(find.text('Cancelando…'), findsOneWidget);
    await evento({'evt': 'fin_lote'});
    expect(find.text('a.test/2'), findsNothing);
    expect(motor.pedidas.last, 'https://a.test/3|720|false');

    // La X de uno en espera solo lo saca de la lista.
    await tocar(find.byTooltip('Quitar').last);
    expect(motor.canceladas, 1);
    expect(find.text('1 pendiente'), findsOneWidget);

    // Un fallo grave tampoco detiene la cola.
    await agregar('https://a.test/4;https://a.test/5', 'Agregar a la cola');
    await evento({'evt': 'fatal', 'mensaje': 'Sin permiso'});
    expect(pedidas().last, 'https://a.test/4');

    await tocar(find.text('Cancelar todo'));
    expect(find.text('a.test/5'), findsNothing);
    await evento({'evt': 'fin_lote'});
    expect(pedidas().length, 4);
    expect(find.text('Descargar'), findsOneWidget);
    expect(find.text('Sin permiso'), findsWidgets);
  });
}

/// Las lecturas de archivos y preferencias necesitan tiempo real.
Future<void> esperar(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump();
  }
}
