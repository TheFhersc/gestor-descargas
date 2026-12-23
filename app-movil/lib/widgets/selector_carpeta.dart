import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../servicios/carpetas.dart';
import '../servicios/rutas.dart';
import '../tema.dart';

/// Fila "Guardar en": muestra la carpeta elegida y deja cambiarla o crear una.
class SelectorCarpeta extends StatelessWidget {
  const SelectorCarpeta({
    super.key,
    required this.base,
    required this.eleccion,
    required this.alElegir,
    this.activo = true,
  });

  final String base;
  final String eleccion;
  final ValueChanged<String> alElegir;
  final bool activo;

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          enabled: activo,
          leading: const Icon(Icons.folder_outlined),
          title: Text('Guardar en: ${Carpetas.etiqueta(eleccion)}'),
          trailing: const Icon(Icons.expand_more_rounded),
          onTap: () => _abrir(context),
        ),
      );

  Future<void> _abrir(BuildContext context) async {
    final externas = Platform.isIOS ? <String>[] : await Carpetas.externas();
    if (!context.mounted) return;
    var subcarpetas = <String>[];
    try {
      subcarpetas = Carpetas.subcarpetas(base);
    } on FileSystemException {
      // Sin permiso o disco desconectado: queda la general y elegir otra.
    }

    final respuesta = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (hoja) {
        Widget fila(String valor, {String? detalle}) => ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: Text(Carpetas.etiqueta(valor)),
              subtitle: detalle == null
                  ? null
                  : Text(detalle, style: const TextStyle(fontSize: 12)),
              trailing:
                  valor == eleccion ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(hoja, valor),
            );
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              fila(''),
              for (final n in subcarpetas) fila(n),
              for (final r in externas) fila(r, detalle: rutaAmigable(r)),
              ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
                title: const Text('Nueva carpeta…'),
                onTap: () => Navigator.pop(hoja, _nueva),
              ),
              if (Platform.isMacOS)
                ListTile(
                  leading: const Icon(Icons.folder_open_outlined),
                  title: const Text('Elegir otra carpeta…'),
                  onTap: () => Navigator.pop(hoja, _otra),
                ),
            ],
          ),
        );
      },
    );
    if (respuesta == null || !context.mounted) return;

    String? nueva = respuesta;
    if (respuesta == _nueva) nueva = await _crear(context);
    if (respuesta == _otra) {
      nueva = await FilePicker.platform
          .getDirectoryPath(dialogTitle: 'Donde guardar los videos');
    }
    if (nueva == null) return;
    await Carpetas.elegir(nueva);
    alElegir(nueva);
  }

  // Ninguna carpeta puede llamarse asi: llevan ':'.
  static const _nueva = ':nueva';
  static const _otra = ':otra';

  Future<String?> _crear(BuildContext context) async {
    final nombre = await showDialog<String>(
      context: context,
      builder: (_) => const _DialogoNombre(),
    );
    if (nombre == null) return null;
    try {
      return Carpetas.crear(base, nombre);
    } on FileSystemException {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No pude crear la carpeta. Prueba con otro nombre.'),
          backgroundColor: Tema.error,
        ));
      }
      return null;
    }
  }
}

class _DialogoNombre extends StatefulWidget {
  const _DialogoNombre();

  @override
  State<_DialogoNombre> createState() => _DialogoNombreState();
}

class _DialogoNombreState extends State<_DialogoNombre> {
  final _nombre = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _nombre.dispose();
    super.dispose();
  }

  void _aceptar() {
    final error = Carpetas.errorDeNombre(_nombre.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, _nombre.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Nueva carpeta'),
        content: TextField(
          controller: _nombre,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: 'Música', errorText: _error),
          onSubmitted: (_) => _aceptar(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(onPressed: _aceptar, child: const Text('Crear')),
        ],
      );
}
