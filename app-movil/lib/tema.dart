import 'package:flutter/material.dart';

/// Tema visual de la app.
///
/// Un solo acento y mucho espacio en blanco: la pantalla principal es una caja
/// de texto y un boton, y conviene que se note cual es la accion importante.
/// Material 3 se ve nativo en Android y suficientemente neutro en iOS.
class Tema {
  static const Color acento = Color(0xFF4F46E5);
  static const Color exito = Color(0xFF16A34A);
  static const Color error = Color(0xFFDC2626);
  static const Color aviso = Color(0xFFD97706);

  static ThemeData claro() => _construir(Brightness.light);
  static ThemeData oscuro() => _construir(Brightness.dark);

  static ThemeData _construir(Brightness brillo) {
    final esquema = ColorScheme.fromSeed(
      seedColor: acento,
      brightness: brillo,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: esquema,
      scaffoldBackgroundColor: esquema.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: esquema.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: esquema.onSurface,
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: esquema.surfaceContainerHighest.withValues(alpha: 0.45),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.all(16),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: esquema.surfaceContainerHighest.withValues(alpha: 0.35),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        margin: const EdgeInsets.symmetric(vertical: 6),
      ),
    );
  }

  /// Color que corresponde al estado de una descarga.
  static Color porEstado(String estado, ColorScheme esquema) =>
      switch (estado) {
        'listo' => exito,
        'error' => error,
        'omitido' => aviso,
        _ => esquema.primary,
      };
}
