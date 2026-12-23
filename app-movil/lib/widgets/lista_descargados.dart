import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../servicios/historial.dart';

/// Filas de las ultimas descargas. Se recarga sola cuando cambia el historial.
class ListaDescargados extends StatefulWidget {
  const ListaDescargados({super.key, required this.construir, this.limite});

  /// Cuantas mostrar; null = todas.
  final int? limite;

  /// Recibe las filas ya armadas, o null mientras se cargan.
  final Widget Function(List<Widget>? filas) construir;

  @override
  State<ListaDescargados> createState() => _ListaDescargadosState();
}

class _ListaDescargadosState extends State<ListaDescargados> {
  List<(Registro, String, int?)>? _datos; // registro, ruta, tamano
  int _carga = 0;

  @override
  void initState() {
    super.initState();
    Historial.cambios.addListener(_cargar);
    _cargar();
  }

  @override
  void dispose() {
    Historial.cambios.removeListener(_cargar);
    super.dispose();
  }

  Future<void> _cargar() async {
    final turno = ++_carga;
    var registros = await Historial.cargar();
    final limite = widget.limite;
    if (limite != null) registros = registros.take(limite).toList();
    final datos = <(Registro, String, int?)>[];
    for (final r in registros) {
      final ruta = await r.rutaActual();
      final archivo = File(ruta);
      datos.add(
          (r, ruta, await archivo.exists() ? await archivo.length() : null));
    }
    // Si llego otro cambio mientras se leia, manda la lectura mas nueva.
    if (mounted && turno == _carga) setState(() => _datos = datos);
  }

  Future<void> _abrir(BuildContext boton, String ruta) async {
    if (Platform.isMacOS) {
      await Process.run('open', [ruta]);
      return;
    }
    // En iPad la hoja de compartir necesita saber desde donde sale.
    final caja = boton.findRenderObject() as RenderBox;
    await Share.shareXFiles(
      [XFile(ruta)],
      sharePositionOrigin: caja.localToGlobal(Offset.zero) & caja.size,
    );
  }

  String _detalle(Registro r, int? tamano) {
    final f = r.fecha;
    String dos(int n) => n.toString().padLeft(2, '0');
    final hoy = DateTime.now();
    final dia = f.year == hoy.year && f.month == hoy.month && f.day == hoy.day
        ? 'hoy'
        : '${dos(f.day)}/${dos(f.month)}/${f.year}';
    return [
      r.plataforma,
      r.resolucion,
      tamano == null
          ? 'ya no está en el aparato'
          : '${(tamano / 1048576).toStringAsFixed(1)} MB',
      '$dia ${dos(f.hour)}:${dos(f.minute)}',
    ].where((s) => s.isNotEmpty).join('  ·  ');
  }

  Widget _fila(Registro r, String ruta, int? tamano) => Card(
        child: ListTile(
          leading: const Icon(Icons.movie_outlined),
          title: Text(r.titulo.isEmpty ? r.nombre : r.titulo,
              maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle:
              Text(_detalle(r, tamano), style: const TextStyle(fontSize: 12)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (tamano != null)
                Builder(
                  builder: (boton) => TextButton(
                    onPressed: () => _abrir(boton, ruta),
                    child: const Text('Abrir'),
                  ),
                ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Quitar de la lista',
                onPressed: () => Historial.quitar(r),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => widget.construir(_datos == null
      ? null
      : [for (final (r, ruta, tamano) in _datos!) _fila(r, ruta, tamano)]);
}
