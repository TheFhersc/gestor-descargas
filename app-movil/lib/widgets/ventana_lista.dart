import 'package:flutter/material.dart';

import '../servicios/listas.dart';

/// Los videos de una lista con casillas. Devuelve los elegidos, o null.
class VentanaLista extends StatefulWidget {
  const VentanaLista({super.key, required this.lista, this.soloEste});

  final ListaVideos lista;

  /// Enlace del video concreto, si el pegado estaba dentro de la lista.
  final String? soloEste;

  @override
  State<VentanaLista> createState() => _VentanaListaState();
}

class _VentanaListaState extends State<VentanaLista> {
  late final _marcados = {
    for (var i = 0; i < widget.lista.videos.length; i++) i
  };

  @override
  Widget build(BuildContext context) {
    final videos = widget.lista.videos;
    final n = _marcados.length;
    final todos = n == videos.length;
    return AlertDialog(
      title: Text('Lista: ${widget.lista.titulo}',
          maxLines: 2, overflow: TextOverflow.ellipsis),
      contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Text('$n de ${videos.length} elegidos'),
            ),
            TextButton(
              onPressed: () => setState(() {
                _marcados.clear();
                if (!todos) {
                  _marcados.addAll(List.generate(videos.length, (i) => i));
                }
              }),
              child: Text(todos ? 'Desmarcar todos' : 'Marcar todos'),
            ),
          ]),
          if (widget.lista.recortada)
            Text('Solo se muestran los primeros ${videos.length}.',
                style: const TextStyle(fontSize: 12)),
          Expanded(
            child: ListView.builder(
              itemCount: videos.length,
              itemBuilder: (_, i) => CheckboxListTile(
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: _marcados.contains(i),
                title: Text('${i + 1}. ${videos[i].titulo}',
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                onChanged: (si) => setState(
                    () => si! ? _marcados.add(i) : _marcados.remove(i)),
              ),
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        if (widget.soloEste != null)
          TextButton(
            onPressed: () => Navigator.pop(context, [
              (url: widget.soloEste!, titulo: null as String?),
            ]),
            child: const Text('Solo este video'),
          ),
        FilledButton(
          onPressed: n == 0
              ? null
              : () => Navigator.pop(context, [
                    for (var i = 0; i < videos.length; i++)
                      if (_marcados.contains(i))
                        (
                          url: videos[i].url,
                          titulo: videos[i].titulo as String?
                        ),
                  ]),
          child: Text('Agregar $n a la cola'),
        ),
      ],
    );
  }
}
