import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_descargas/main.dart';

/// Prueba minima de que la app levanta.
///
/// `flutter create` genera aqui una prueba que busca una clase `MyApp`, que no
/// existe en este proyecto: la nuestra se llama `AppGestorDescargas`. Este
/// archivo reemplaza esa plantilla.
///
/// No se prueba la descarga: eso necesita el motor Python vivo y se cubre con
/// las pruebas de `python/`, que si se pueden correr sin dispositivo.
void main() {
  testWidgets('La app arranca y muestra la pantalla principal',
      (WidgetTester tester) async {
    await tester.pumpWidget(const AppGestorDescargas());
    await tester.pump();

    expect(find.text('Descargas'), findsWidgets);
  });
}
