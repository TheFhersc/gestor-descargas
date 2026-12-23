import 'package:flutter/material.dart';
import 'package:simple_icons/simple_icons.dart';

/// Sitios comprobados con el motor. La lista es informativa: la app acepta
/// cualquier enlace aunque su sitio no aparezca aqui.
const _grupos = <(String, IconData, List<String>)>[
  (
    'Video',
    Icons.smart_display_outlined,
    [
      'YouTube',
      'Vimeo',
      'Dailymotion',
      'Streamable',
      'Bilibili',
      'Twitch (clips)',
      'TED',
      'Archive.org',
    ],
  ),
  (
    'Redes sociales',
    Icons.people_outline_rounded,
    ['Instagram', 'Facebook', 'TikTok', 'X (Twitter)', 'Pinterest', 'Imgur'],
  ),
  ('Audio', Icons.music_note_rounded, ['SoundCloud', 'Bandcamp']),
];

/// Logos de Simple Icons. Los sitios sin logo muestran su inicial.
const _logos = <String, (IconData, Color)>{
  'YouTube': (SimpleIcons.youtube, SimpleIconColors.youtube),
  'Vimeo': (SimpleIcons.vimeo, SimpleIconColors.vimeo),
  'Dailymotion': (SimpleIcons.dailymotion, SimpleIconColors.dailymotion),
  'Bilibili': (SimpleIcons.bilibili, SimpleIconColors.bilibili),
  'Twitch (clips)': (SimpleIcons.twitch, SimpleIconColors.twitch),
  'TED': (SimpleIcons.ted, SimpleIconColors.ted),
  'Archive.org': (
    SimpleIcons.internetarchive,
    SimpleIconColors.internetarchive
  ),
  'Instagram': (SimpleIcons.instagram, SimpleIconColors.instagram),
  'Facebook': (SimpleIcons.facebook, SimpleIconColors.facebook),
  'TikTok': (SimpleIcons.tiktok, SimpleIconColors.tiktok),
  'X (Twitter)': (SimpleIcons.x, SimpleIconColors.x),
  'Pinterest': (SimpleIcons.pinterest, SimpleIconColors.pinterest),
  'Imgur': (SimpleIcons.imgur, SimpleIconColors.imgur),
  'SoundCloud': (SimpleIcons.soundcloud, SimpleIconColors.soundcloud),
  'Bandcamp': (SimpleIcons.bandcamp, SimpleIconColors.bandcamp),
};

Widget _logo(String sitio, ColorScheme esquema) {
  final logo = _logos[sitio];
  if (logo == null) {
    return CircleAvatar(
      radius: 12,
      child: Text(sitio[0], style: const TextStyle(fontSize: 12)),
    );
  }
  // Los logos casi negros no se verian en modo oscuro.
  final (icono, color) = logo;
  final oculto =
      esquema.brightness == Brightness.dark && color.computeLuminance() < 0.1;
  return Icon(icono, color: oculto ? esquema.onSurface : color);
}

class PantallaSitios extends StatefulWidget {
  const PantallaSitios({super.key});

  @override
  State<PantallaSitios> createState() => _PantallaSitiosState();
}

class _PantallaSitiosState extends State<PantallaSitios> {
  String _busqueda = '';

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final apagado = tema.colorScheme.onSurfaceVariant;
    final filtro = _busqueda.trim().toLowerCase();

    final visibles = [
      for (final (grupo, icono, sitios) in _grupos)
        (
          grupo,
          icono,
          sitios.where((s) => s.toLowerCase().contains(filtro)).toList(),
        ),
    ].where((g) => g.$3.isNotEmpty).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Sitios compatibles')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            onChanged: (v) => setState(() => _busqueda = v),
            decoration: const InputDecoration(
              hintText: 'Buscar un sitio',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
          if (visibles.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 20),
              child:
                  Text('No está en la lista. Aun así puedes probar el enlace.'),
            ),
          for (final (grupo, _, sitios) in visibles) ...[
            const SizedBox(height: 20),
            Text(grupo, style: tema.textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  for (final sitio in sitios)
                    ListTile(
                      dense: true,
                      leading: _logo(sitio, tema.colorScheme),
                      title: Text(sitio),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          Text(
            'Otros sitios también pueden funcionar: pega el enlace y prueba. '
            'El contenido privado o con protección DRM no se puede descargar.',
            style: TextStyle(fontSize: 13, color: apagado),
          ),
        ],
      ),
    );
  }
}
