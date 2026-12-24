/// Reconocer enlaces de listas de reproduccion y lo que devuelve el motor.
class ListaVideos {
  ListaVideos(this.titulo, this.videos, {this.recortada = false});

  final String titulo;
  final List<({String url, String titulo})> videos;

  /// Habia mas videos que el tope que se lee.
  final bool recortada;
}

class ErrorDeLista implements Exception {
  const ErrorDeLista(this.causa);
  final String causa;
}

bool _esYouTube(String host) =>
    host == 'youtu.be' ||
    host == 'youtube.com' ||
    host.endsWith('.youtube.com');

bool esLista(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return false;
  if (_esYouTube(u.host)) return u.queryParameters.containsKey('list');
  if (u.host.endsWith('soundcloud.com')) return u.pathSegments.contains('sets');
  if (u.host.endsWith('bandcamp.com')) return u.pathSegments.contains('album');
  return false;
}

/// Si el enlace es un video concreto dentro de una lista de YouTube, el enlace
/// de ese video sin la lista; si no, null.
String? soloElVideo(String url) {
  final u = Uri.tryParse(url);
  if (u == null || !_esYouTube(u.host)) return null;
  final v = u.host == 'youtu.be'
      ? (u.pathSegments.isEmpty ? null : u.pathSegments.first)
      : u.queryParameters['v'];
  if (v == null || v.isEmpty) return null;
  return 'https://www.youtube.com/watch?v=$v';
}
