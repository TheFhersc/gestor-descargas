import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../modelos/descarga.dart';
import '../servicios/carpetas.dart';
import '../servicios/compartir.dart';
import '../servicios/listas.dart';
import '../servicios/motor_python.dart';
import '../tema.dart';
import '../widgets/lista_descargados.dart';
import '../widgets/selector_carpeta.dart';
import '../widgets/ventana_lista.dart';
import 'ajustes.dart';
import 'historial.dart';

/// Pantalla principal: pegar una o varias URLs, elegir calidad y ver progreso.
class PantallaInicio extends StatefulWidget {
  const PantallaInicio({super.key});

  @override
  State<PantallaInicio> createState() => _PantallaInicioState();
}

class _PantallaInicioState extends State<PantallaInicio> {
  final _texto = TextEditingController();
  final List<Descarga> _descargas = [];
  StreamSubscription? _sub;

  int? _alturaElegida; // null = mejor disponible
  bool _soloAudio = false;

  // La cola la lleva la app: al motor va una direccion por orden.
  Descarga? _activa;
  bool _cancelando = false;
  bool _leyendo = false;
  late final Future<void> _preferencias;
  Future<void> _compartidos = Future.value();
  int _bien = 0;
  int _mal = 0;

  bool get _enMarcha => _activa != null;

  String? _base; // carpeta general
  String _carpeta = ''; // la elegida para la proxima descarga

  @override
  void initState() {
    super.initState();
    final motor = context.read<MotorPython>();
    _sub = motor.eventos.listen(_alEvento);
    _preferencias = _cargarPreferencias();
    motor.iniciar().catchError((e) {
      if (mounted) _avisar('No pude arrancar el motor: $e', error: true);
    });
    Compartir.escuchar(_alCompartir);
  }

  Future<void> _cargarPreferencias() async {
    final prefs = await SharedPreferences.getInstance();
    await _cargarCarpetas();
    if (!mounted) return;
    setState(() {
      _soloAudio = prefs.getBool('solo_audio') ?? false;
      final altura = prefs.getInt('altura') ?? 0;
      _alturaElegida = altura > 0 ? altura : null;
    });
  }

  /// La calidad elegida se recuerda: es la que usa "Compartir".
  Future<void> _recordarCalidad() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('solo_audio', _soloAudio);
    await prefs.setInt('altura', _alturaElegida ?? 0);
  }

  /// Un enlace detras de otro: puede llegar otro con una lista abierta.
  void _alCompartir(String texto) {
    _compartidos = _compartidos.then((_) async {
      await _preferencias;
      if (!mounted) return;
      await _descargarTexto(texto);
    }).catchError((Object e) {
      if (mounted) _avisar('No pude descargar lo compartido: $e', error: true);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    Compartir.dejarDeEscuchar();
    _texto.dispose();
    super.dispose();
  }

  Future<void> _cargarCarpetas() async {
    final base = await Carpetas.base();
    final carpeta = await Carpetas.elegida(base);
    if (!mounted) return;
    setState(() {
      _base = base;
      _carpeta = carpeta;
    });
  }

  /// Al volver de Ajustes la carpeta general puede ser otra.
  Future<void> _verAjustes() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const PantallaAjustes()),
    );
    await _cargarCarpetas();
  }

  // --- Eventos del motor -----------------------------------------------------

  void _alEvento(Map<String, dynamic> e) {
    final d = _activa;
    if (!mounted || d == null) return;
    switch (e['evt']) {
      case 'progreso':
        setState(() {
          d.pct = e['pct'] as int?;
          d.bytes = (e['bytes'] as int?) ?? 0;
          d.totalBytes = e['total_bytes'] as int?;
          d.velocidad = (e['velocidad'] as num?)?.toDouble();
          d.eta = e['eta'] as int?;
        });
        break;

      case 'video_listo':
        // Terminado: sale de la cola y aparece en Descargados.
        _bien++;
        setState(() => _descargas.remove(d));
        break;

      case 'video_error':
        _mal++;
        setState(() {
          d.estado = 'error';
          d.causa = e['causa'] as String?;
          d.accion = e['accion'] as String?;
          d.codigo = e['codigo'] as String?;
        });
        break;

      case 'video_omitido':
        setState(() => _descargas.remove(d));
        break;

      case 'fin_lote':
        _terminarActiva();
        break;

      case 'fatal':
        _fallar(d, e['mensaje'] as String?);
        break;
    }
  }

  void _fallar(Descarga d, String? causa) {
    _mal++;
    d.estado = 'error';
    d.causa = causa;
    _avisar(causa ?? 'Error inesperado', error: true);
    _terminarActiva();
  }

  /// Cierra el video en curso y pasa al siguiente.
  void _terminarActiva() {
    final d = _activa;
    if (d == null) return;
    setState(() {
      // Cancelado: sale de la cola aunque haya dejado un error.
      if (_cancelando || d.estado != 'error') _descargas.remove(d);
      _cancelando = false;
      _activa = null;
    });
    context.read<MotorPython>().hechos++;
    _siguiente();
  }

  void _avisar(String mensaje, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(mensaje),
      backgroundColor: error ? Tema.error : null,
      behavior: SnackBarBehavior.floating,
    ));
  }

  // --- Acciones --------------------------------------------------------------

  Future<void> _pegar() async {
    final datos = await Clipboard.getData(Clipboard.kTextPlain);
    final t = datos?.text?.trim();
    if (t == null || t.isEmpty) {
      _avisar('No hay texto en el portapapeles');
      return;
    }
    setState(() {
      _texto.text = _texto.text.isEmpty ? t : '${_texto.text};$t';
    });
  }

  Future<void> _descargar() async {
    final entrada = _texto.text.trim();
    if (entrada.isEmpty) {
      _avisar('Pega al menos una direccion de video');
      return;
    }

    if (_separar(entrada).isNotEmpty) _texto.clear();
    await _descargarTexto(entrada);
  }

  /// Lo comun a pegar y a compartir. No toca el cuadro de texto.
  Future<void> _descargarTexto(String entrada) async {
    final urls = _separar(entrada);
    if (urls.isEmpty) {
      _avisar('No reconoci ninguna direccion de video', error: true);
      return;
    }

    // Todo se fija antes de esperar nada: cambiar los chips despues no afecta.
    final altura = _alturaElegida;
    final soloAudio = _soloAudio;
    final carpeta = _carpeta;
    final base = await Carpetas.base();
    if (!mounted) return;

    void agregar(List<({String url, String? titulo})> videos) => _agregar(
        videos, altura, soloAudio, carpeta, Carpetas.resolver(base, carpeta));

    agregar([
      for (final u in urls)
        if (!esLista(u)) (url: u, titulo: null)
    ]);
    for (final enlace in urls.where(esLista)) {
      await _abrirLista(enlace, agregar);
      if (!mounted) return;
    }
  }

  void _agregar(List<({String url, String? titulo})> videos, int? altura,
      bool soloAudio, String carpeta, String destino) {
    if (videos.isEmpty) return;
    var repetidas = 0;
    setState(() {
      for (final v in videos) {
        if (_descargas.any((d) => d.url == v.url && d.estado != 'error')) {
          repetidas++;
          continue;
        }
        _descargas.removeWhere((d) => d.url == v.url);
        _descargas.add(Descarga(
          url: v.url,
          altura: altura,
          soloAudio: soloAudio,
          carpeta: carpeta,
        )
          ..destino = destino
          ..titulo = v.titulo);
      }
    });
    if (repetidas > 0) {
      _avisar(repetidas == 1
          ? 'Esa dirección ya está en la cola'
          : '$repetidas direcciones ya estaban en la cola');
    }
    _siguiente();
  }

  /// Lee la lista y deja elegir que videos entran en la cola.
  Future<void> _abrirLista(String enlace,
      void Function(List<({String url, String? titulo})>) agregar) async {
    final motor = context.read<MotorPython>();
    final uno = soloElVideo(enlace);
    setState(() => _leyendo = true);
    ListaVideos? lista;
    String? causa;
    try {
      lista = await motor.listar(enlace);
    } on ErrorDeLista catch (e) {
      causa = e.causa;
    } catch (e) {
      causa = 'No pude leer la lista: $e';
    }
    if (!mounted) return;
    setState(() => _leyendo = false);

    if (lista == null) {
      // Un video dentro de una lista se puede bajar igual; una lista sola no.
      if (uno != null) {
        _avisar('No pude leer la lista; agrego solo ese video', error: true);
        agregar([(url: uno, titulo: null)]);
      } else {
        _texto.text = _texto.text.isEmpty ? enlace : '${_texto.text};$enlace';
        _avisar(causa!, error: true);
      }
      return;
    }

    final elegidos = await showDialog<List<({String url, String? titulo})>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => VentanaLista(lista: lista!, soloEste: uno),
    );
    if (!mounted || elegidos == null) return;
    agregar(elegidos);
  }

  /// Si el motor esta libre, le manda el primero en espera.
  Future<void> _siguiente() async {
    final motor = context.read<MotorPython>();
    Descarga? d = _activa;
    if (d == null) {
      for (final otra in _descargas) {
        if (otra.estado == 'en_cola') {
          d = otra;
          break;
        }
      }
    }
    motor.enEspera =
        _descargas.where((x) => x.estado == 'en_cola' && x != d).length;
    if (d == null) return _resumir(motor);
    if (_activa != null) return;

    setState(() {
      _activa = d;
      d!.estado = 'descargando';
    });
    try {
      await motor.descargar(
        urls: d.url,
        destino: d.destino,
        altura: d.altura,
        soloAudio: d.soloAudio,
      );
    } catch (e) {
      if (mounted && _activa == d) _fallar(d, 'No pude arrancar el motor: $e');
    }
  }

  /// Un solo aviso al vaciarse la cola.
  void _resumir(MotorPython motor) {
    motor.hechos = 0;
    final ok = _bien;
    final mal = _mal;
    _bien = _mal = 0;
    if (ok == 0 && mal == 0) return;
    _avisar(mal == 0
        ? '$ok ${ok == 1 ? "video descargado" : "videos descargados"}'
        : '$ok listos, $mal con problemas');
  }

  /// La ✕ de un video. El que esta bajando se quita cuando el motor responde.
  void _quitar(Descarga d) {
    if (d == _activa) {
      setState(() => _cancelando = true);
      context.read<MotorPython>().cancelar();
    } else {
      setState(() => _descargas.remove(d));
      _siguiente();
    }
  }

  void _cancelarTodo() {
    setState(() =>
        _descargas.removeWhere((d) => d.estado == 'en_cola' && d != _activa));
    context.read<MotorPython>().enEspera = 0;
    final d = _activa;
    if (d != null) _quitar(d);
  }

  void _reintentar(Descarga d) {
    setState(() {
      _descargas.remove(d);
      _descargas.add(Descarga(
        url: d.url,
        altura: d.altura,
        soloAudio: d.soloAudio,
        carpeta: d.carpeta,
      )
        ..destino = d.destino
        ..titulo = d.titulo);
    });
    _siguiente();
  }

  /// Separacion de URLs equivalente a la del motor, solo para la vista previa.
  List<String> _separar(String texto) {
    final patron =
        RegExp(r'https?://[^\s"' r"'" r'<>;,\]\)]+', caseSensitive: false);
    final vistas = <String>{};
    final salida = <String>[];
    for (final m
        in patron.allMatches(texto.replaceAll(RegExp(r'[\r\n\t]+'), ';'))) {
      var u = m.group(0)!.replaceAll(RegExp(r'''[.,;|)\]"']+$'''), '');
      if (vistas.add(u)) salida.add(u);
    }
    return salida;
  }

  // --- Interfaz --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final motor = context.watch<MotorPython>();
    final esquema = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Descargas'),
        actions: [
          IconButton(
            icon: const Icon(Icons.history_rounded),
            tooltip: 'Historial',
            onPressed: _verHistorial,
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Ajustes',
            onPressed: _verAjustes,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (motor.avisoCalidad != null)
              _avisoSinFfmpeg(motor.avisoCalidad!),
            TextField(
              controller: _texto,
              maxLines: 4,
              minLines: 3,
              keyboardType: TextInputType.multiline,
              decoration: InputDecoration(
                hintText: _enMarcha
                    ? 'Pega otra dirección'
                    : 'Pega aqui una o varias direcciones.\n'
                        'Separa cada una con punto y coma ( ; )',
                suffixIcon: IconButton(
                  icon: const Icon(Icons.content_paste_rounded),
                  tooltip: 'Pegar',
                  onPressed: _pegar,
                ),
              ),
            ),
            const SizedBox(height: 16),
            _selectorCalidad(esquema),
            const SizedBox(height: 16),
            if (_base != null) ...[
              SelectorCarpeta(
                base: _base!,
                eleccion: _carpeta,
                alElegir: (c) => setState(() => _carpeta = c),
              ),
              const SizedBox(height: 16),
            ],
            FilledButton.icon(
              onPressed: _leyendo ? null : _descargar,
              icon:
                  Icon(_enMarcha ? Icons.add_rounded : Icons.download_rounded),
              label: Text(_leyendo
                  ? 'Leyendo la lista…'
                  : (_enMarcha ? 'Agregar a la cola' : 'Descargar')),
            ),
            if (_descargas.isNotEmpty) ...[
              const SizedBox(height: 24),
              Row(children: [
                Expanded(child: _titulo('Cola', _pendientes())),
                if (_enMarcha)
                  TextButton(
                    onPressed: _cancelarTodo,
                    style: TextButton.styleFrom(foregroundColor: Tema.error),
                    child: const Text('Cancelar todo'),
                  ),
              ]),
              const SizedBox(height: 4),
              for (final d in _descargas) _tarjeta(d, esquema),
            ],
            ListaDescargados(
              limite: 5,
              construir: (filas) => filas == null || filas.isEmpty
                  ? const SizedBox.shrink()
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 24),
                        _titulo('Descargados', ''),
                        const SizedBox(height: 4),
                        ...filas,
                        TextButton(
                          onPressed: _verHistorial,
                          child: const Text('Ver historial completo'),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  String _pendientes() {
    final n = _descargas.where((d) => d.estado != 'error').length;
    if (n == 0) return '';
    return n == 1 ? '1 pendiente' : '$n pendientes';
  }

  Widget _titulo(String texto, String detalle) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(texto, style: Theme.of(context).textTheme.titleMedium),
          Text(detalle, style: Theme.of(context).textTheme.bodySmall),
        ],
      );

  void _verHistorial() => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PantallaHistorial()),
      );

  Widget _avisoSinFfmpeg(String texto) => Card(
        color: Tema.aviso.withValues(alpha: 0.12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            const Icon(Icons.info_outline_rounded, color: Tema.aviso),
            const SizedBox(width: 12),
            Expanded(
              child: Text(texto, style: const TextStyle(fontSize: 13)),
            ),
          ]),
        ),
      );

  Widget _selectorCalidad(ColorScheme esquema) {
    const opciones = <String, int?>{
      'Mejor': null,
      '1080p': 1080,
      '720p': 720,
      '480p': 480,
      '360p': 360,
    };
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final e in opciones.entries)
          ChoiceChip(
            label: Text(e.key),
            selected: !_soloAudio && _alturaElegida == e.value,
            onSelected: (_) => setState(() {
              _soloAudio = false;
              _alturaElegida = e.value;
              _recordarCalidad();
            }),
          ),
        ChoiceChip(
          avatar: const Icon(Icons.music_note_rounded, size: 18),
          label: const Text('Solo audio'),
          selected: _soloAudio,
          onSelected: (_) => setState(() {
            _soloAudio = true;
            _recordarCalidad();
          }),
        ),
      ],
    );
  }

  /// Calidad y carpeta que se pidieron.
  String _pedido(Descarga d) => [
        d.soloAudio
            ? 'Solo audio'
            : (d.altura == null ? 'Mejor' : '${d.altura}p'),
        Carpetas.etiqueta(d.carpeta),
      ].join('  ·  ');

  Widget _tarjeta(Descarga d, ColorScheme esquema) {
    final color = Tema.porEstado(d.estado, esquema);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(
                switch (d.estado) {
                  'error' => Icons.error_outline_rounded,
                  'descargando' => Icons.downloading_rounded,
                  _ => Icons.schedule_rounded,
                },
                color: color,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  d.etiqueta,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (d.estado != 'error')
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  tooltip: 'Quitar',
                  visualDensity: VisualDensity.compact,
                  onPressed:
                      d == _activa && _cancelando ? null : () => _quitar(d),
                ),
            ]),
            if (d.estado == 'en_cola')
              Text('En espera  ·  ${_pedido(d)}',
                  style:
                      TextStyle(fontSize: 12, color: esquema.onSurfaceVariant)),
            if (d.estado == 'descargando') ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: d.pct != null ? d.pct! / 100 : null,
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
              ),
              const SizedBox(height: 6),
              Text(
                d == _activa && _cancelando
                    ? 'Cancelando…'
                    : [
                        if (d.pct != null) '${d.pct}%',
                        d.velocidadLegible,
                        if (d.etaLegible.isNotEmpty) 'faltan ${d.etaLegible}',
                        _pedido(d),
                      ].where((s) => s.isNotEmpty).join('  ·  '),
                style: TextStyle(fontSize: 12, color: esquema.onSurfaceVariant),
              ),
            ],
            if (d.estado == 'error') ...[
              const SizedBox(height: 6),
              Text(d.causa ?? 'Error desconocido',
                  style: const TextStyle(fontSize: 13, color: Tema.error)),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 8,
                  children: [
                    if (d.accion == 'actualizar_motor')
                      TextButton(
                        onPressed: _verAjustes,
                        child: const Text('Actualizar el motor'),
                      ),
                    TextButton(
                      onPressed: () => _reintentar(d),
                      child: const Text('Reintentar'),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _descargas.remove(d)),
                      child: const Text('Quitar'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
