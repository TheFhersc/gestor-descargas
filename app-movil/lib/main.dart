import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'pantallas/inicio.dart';
import 'servicios/motor_python.dart';
import 'tema.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AppGestorDescargas());
}

class AppGestorDescargas extends StatelessWidget {
  const AppGestorDescargas({super.key});

  @override
  Widget build(BuildContext context) {
    // El motor vive por encima de las pantallas: sobrevive a la navegacion y
    // una descarga sigue en curso aunque el usuario entre a Ajustes.
    return ChangeNotifierProvider(
      create: (_) => MotorPython(),
      child: MaterialApp(
        title: 'Descargas',
        debugShowCheckedModeBanner: false,
        theme: Tema.claro(),
        darkTheme: Tema.oscuro(),
        themeMode: ThemeMode.system,
        home: const PantallaInicio(),
      ),
    );
  }
}
