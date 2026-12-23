import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../servicios/motor_python.dart';
import '../servicios/rutas.dart';
import '../tema.dart';
import 'sitios.dart';

/// Ajustes: carpeta de destino y actualizacion del motor de descargas.
class PantallaAjustes extends StatefulWidget {
  const PantallaAjustes({super.key});

  @override
  State<PantallaAjustes> createState() => _PantallaAjustesState();
}

class _PantallaAjustesState extends State<PantallaAjustes> {
  StreamSubscription? _sub;
  String? _destino;
  String? _etapa;
  int? _pct;

  @override
  void initState() {
    super.initState();
    _cargar();
    _sub = context.read<MotorPython>().eventos.listen((e) {
      if (!mounted) return;
      if (e['evt'] == 'actualizacion') {
        setState(() {
          _etapa = e['etapa'] as String?;
          _pct = e['pct'] as int?;
        });
        if (_etapa == 'listo') {
          _mensaje('Motor actualizado a ${e['version']}');
        } else if (_etapa == 'error') {
          _mensaje(e['mensaje'] as String? ?? 'No se pudo actualizar',
              error: true);
        }
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _cargar() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _destino = prefs.getString('destino'));
  }

  Future<void> _elegirCarpeta() async {
    final ruta = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Donde guardar los videos',
    );
    if (ruta == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('destino', ruta);
    if (!mounted) return;
    setState(() => _destino = ruta);
  }

  void _mensaje(String texto, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(texto),
      backgroundColor: error ? Tema.error : null,
      behavior: SnackBarBehavior.floating,
    ));
  }

  String get _textoEtapa => switch (_etapa) {
        'consultando' => 'Buscando version nueva...',
        'descargando' => 'Descargando...',
        'verificando' => 'Verificando la firma...',
        'instalando' => 'Instalando...',
        'activando' => 'Activando...',
        'comprobando' => 'Comprobando...',
        _ => 'Actualizando...',
      };

  @override
  Widget build(BuildContext context) {
    final motor = context.watch<MotorPython>();
    final esquema = Theme.of(context).colorScheme;
    final actualizando =
        _etapa != null && _etapa != 'listo' && _etapa != 'error';

    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Carpeta de destino',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: Text(
                rutaAmigable((Platform.isIOS ? null : _destino) ??
                    motor.destinoPorDefecto ??
                    'Carpeta de la app'),
                style: const TextStyle(fontSize: 13),
              ),
              trailing: Platform.isIOS
                  ? null
                  : const Icon(Icons.chevron_right_rounded),
              onTap: Platform.isIOS ? null : _elegirCarpeta,
            ),
          ),
          const SizedBox(height: 28),
          Text('Ayuda', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.public_rounded),
              title: const Text('Sitios compatibles'),
              subtitle: const Text('De dónde puedes descargar',
                  style: TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const PantallaSitios(),
              )),
            ),
          ),
          const SizedBox(height: 28),
          Text('Motor de descargas',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Cuando un sitio cambia y deja de funcionar, la solucion casi '
            'siempre es actualizar el motor. No hace falta reinstalar la app.',
            style: TextStyle(fontSize: 13, color: esquema.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Icon(Icons.memory_rounded, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'yt-dlp ${motor.versionMotor ?? "no disponible"}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                    motor.origenMotor == 'descargado'
                        ? 'Version descargada, mas reciente que la incluida'
                        : 'Version incluida en la app',
                    style: TextStyle(
                        fontSize: 12, color: esquema.onSurfaceVariant),
                  ),
                  const SizedBox(height: 14),
                  if (actualizando) ...[
                    LinearProgressIndicator(
                      value: _pct != null ? _pct! / 100 : null,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    const SizedBox(height: 8),
                    Text(_textoEtapa, style: const TextStyle(fontSize: 12)),
                  ] else
                    FilledButton.icon(
                      onPressed: () => motor.actualizarMotor(),
                      icon: const Icon(Icons.system_update_alt_rounded),
                      label: const Text('Buscar actualizacion'),
                    ),
                  if (motor.origenMotor == 'descargado' && !actualizando)
                    TextButton(
                      onPressed: () => motor.revertirMotor(),
                      child: const Text('Volver a la version incluida'),
                    ),
                ],
              ),
            ),
          ),
          if (!Platform.isIOS) ...[
            const SizedBox(height: 28),
            Card(
              color: motor.hayFfmpeg
                  ? Tema.exito.withValues(alpha: 0.10)
                  : Tema.aviso.withValues(alpha: 0.12),
              child: ListTile(
                leading: Icon(
                  motor.hayFfmpeg
                      ? Icons.check_circle_outline_rounded
                      : Icons.warning_amber_rounded,
                  color: motor.hayFfmpeg ? Tema.exito : Tema.aviso,
                ),
                title: Text(motor.hayFfmpeg ? 'ffmpeg activo' : 'Sin ffmpeg'),
                subtitle: Text(
                  motor.hayFfmpeg
                      ? 'Se pueden unir pistas separadas: 1080p y 4K disponibles.'
                      : 'Solo calidades con video y audio juntos, hasta 720p.',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
