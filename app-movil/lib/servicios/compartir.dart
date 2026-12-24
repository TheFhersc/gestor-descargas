import 'package:flutter/services.dart';

/// Enlaces que llegan desde el menu "Compartir" de iPhone y iPad.
class Compartir {
  static const canal = MethodChannel('gestor/compartir');

  /// Entrega los que ya habia al arrancar y los que vayan llegando.
  static void escuchar(void Function(String enlace) alLlegar) {
    Future<void> recoger() async {
      try {
        final enlaces = await canal.invokeListMethod<String>('recoger');
        enlaces?.forEach(alLlegar);
      } on MissingPluginException {
        // En el Mac no hay menu de compartir.
      }
    }

    canal.setMethodCallHandler((llamada) async {
      if (llamada.method == 'hayEnlaces') await recoger();
    });
    recoger();
  }

  static void dejarDeEscuchar() => canal.setMethodCallHandler(null);
}
