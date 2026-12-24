import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  /// La app estaba cerrada y la abrió "Compartir".
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    recibir(connectionOptions.urlContexts)
  }

  /// La app ya estaba abierta.
  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    recibir(URLContexts)
  }

  private func recibir(_ contextos: Set<UIOpenURLContext>) {
    for contexto in contextos {
      let partes = URLComponents(url: contexto.url, resolvingAgainstBaseURL: false)
      guard partes?.host == "compartir",
        let enlace = partes?.queryItems?.first(where: { $0.name == "url" })?.value
      else { continue }
      Compartidos.agregar(enlace)
    }
  }
}

/// Enlaces que llegaron desde "Compartir" y Dart aún no ha recogido.
enum Compartidos {
  private static var pendientes: [String] = []
  private static var canal: FlutterMethodChannel?

  static func conectar(_ mensajero: FlutterBinaryMessenger) {
    canal = FlutterMethodChannel(name: "gestor/compartir", binaryMessenger: mensajero)
    canal?.setMethodCallHandler { llamada, responder in
      guard llamada.method == "recoger" else {
        responder(FlutterMethodNotImplemented)
        return
      }
      responder(pendientes)
      pendientes = []
    }
  }

  static func agregar(_ enlace: String) {
    pendientes.append(enlace)
    canal?.invokeMethod("hayEnlaces", arguments: nil)
  }
}
