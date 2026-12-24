import UIKit
import UniformTypeIdentifiers

/// "Compartir > Descarga+": saca el enlace y abre la app con él.
@objc(ShareViewController)
final class ShareViewController: UIViewController {
  private var atendido = false

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !atendido else { return }
    atendido = true
    Task { @MainActor in
      guard let enlace = await buscarEnlace() else {
        avisar("No encontré ningún enlace de video en lo que compartiste.")
        return
      }
      abrir(enlace)
    }
  }

  /// Primero los adjuntos que son una dirección; luego, el texto que la traiga.
  private func buscarEnlace() async -> String? {
    let entradas = extensionContext?.inputItems as? [NSExtensionItem] ?? []
    let adjuntos = entradas.flatMap { $0.attachments ?? [] }

    for adjunto in adjuntos where adjunto.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
      if let url = await cargar(adjunto, UTType.url.identifier) as? URL,
        ["http", "https"].contains(url.scheme?.lowercased())
      {
        return url.absoluteString
      }
    }

    var textos: [String] = []
    for adjunto in adjuntos
    where adjunto.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
      if let texto = await cargar(adjunto, UTType.plainText.identifier) as? String {
        textos.append(texto)
      }
    }
    textos += entradas.compactMap { $0.attributedContentText?.string }
    return textos.lazy.compactMap(enlaceDentro).first
  }

  private func cargar(_ adjunto: NSItemProvider, _ tipo: String) async -> NSSecureCoding? {
    try? await adjunto.loadItem(forTypeIdentifier: tipo)
  }

  private func enlaceDentro(_ texto: String) -> String? {
    let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    let rango = NSRange(texto.startIndex..., in: texto)
    return detector?.matches(in: texto, range: rango)
      .compactMap(\.url)
      .first { ["http", "https"].contains($0.scheme?.lowercased()) }?
      .absoluteString
  }

  /// El esquema es el identificador de la app: el de esta extensión sin ".Compartir".
  private func abrir(_ enlace: String) {
    let propio = Bundle.main.bundleIdentifier ?? ""
    var partes = URLComponents()
    partes.scheme = String(propio.dropLast(".Compartir".count))
    partes.host = "compartir"
    partes.queryItems = [URLQueryItem(name: "url", value: enlace)]

    // Apple no ofrece abrir la app desde aquí: se busca UIApplication en la
    // cadena de respuesta. Si una versión de iOS lo impide, se copia el enlace.
    // Se llama por su nombre porque Swift lo prohíbe en una extensión.
    let abrirURL = NSSelectorFromString("openURL:options:completionHandler:")
    typealias Abrir = @convention(c) (
      NSObject, Selector, NSURL, NSDictionary, (@convention(block) (Bool) -> Void)?
    ) -> Void
    var siguiente: UIResponder? = self
    while let actual = siguiente {
      if actual is UIApplication, let destino = partes.url {
        let llamar = unsafeBitCast(actual.method(for: abrirURL), to: Abrir.self)
        llamar(actual, abrirURL, destino as NSURL, [:]) { [weak self] abierta in
          DispatchQueue.main.async {
            if abierta {
              self?.terminar()
            } else {
              self?.copiar(enlace)
            }
          }
        }
        return
      }
      siguiente = actual.next
    }
    copiar(enlace)
  }

  private func copiar(_ enlace: String) {
    UIPasteboard.general.string = enlace
    avisar("No pude abrir la app. Copié el enlace: ábrela y pégalo.")
  }

  private func avisar(_ mensaje: String) {
    let aviso = UIAlertController(title: nil, message: mensaje, preferredStyle: .alert)
    aviso.addAction(UIAlertAction(title: "Cerrar", style: .default) { [weak self] _ in
      self?.terminar()
    })
    present(aviso, animated: true)
  }

  private func terminar() {
    extensionContext?.completeRequest(returningItems: nil)
  }
}
