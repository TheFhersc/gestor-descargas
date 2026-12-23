import 'package:flutter/material.dart';

import '../servicios/historial.dart';
import '../widgets/lista_descargados.dart';

/// Ultimos videos descargados.
class PantallaHistorial extends StatelessWidget {
  const PantallaHistorial({super.key});

  @override
  Widget build(BuildContext context) {
    return ListaDescargados(
      construir: (filas) => Scaffold(
        appBar: AppBar(
          title: const Text('Historial'),
          actions: [
            if (filas != null && filas.isNotEmpty)
              const TextButton(
                onPressed: Historial.vaciar,
                child: Text('Vaciar lista'),
              ),
          ],
        ),
        body: filas == null
            ? const Center(child: CircularProgressIndicator())
            : filas.isEmpty
                ? const Center(child: Text('Todavía no has descargado nada.'))
                : ListView(padding: const EdgeInsets.all(16), children: filas),
      ),
    );
  }
}
