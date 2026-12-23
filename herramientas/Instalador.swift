// Ventana para compilar e instalar Gestor de Descargas.
// El trabajo lo hace instalar.sh; aquí solo se elige y se muestra el avance.
import AppKit
import SwiftUI

struct Aparato {
  let udid, nombre, tipo: String
}

enum Opcion: CaseIterable {
  case mac, iphone, ipad, moviles, ipa, todo

  var titulo: String {
    switch self {
    case .mac: "Mac"
    case .iphone: "Solo iPhone"
    case .ipad: "Solo iPad"
    case .moviles: "iPhone y iPad"
    case .ipa: "Archivo .ipa"
    case .todo: "Todo"
    }
  }

  var icono: String {
    switch self {
    case .mac: "laptopcomputer"
    case .iphone: "iphone"
    case .ipad: "ipad"
    case .moviles: "macbook.and.iphone"
    case .ipa: "shippingbox"
    case .todo: "square.stack.3d.up"
    }
  }

  func aparatos(_ todos: [Aparato]) -> [Aparato] {
    switch self {
    case .iphone: todos.filter { $0.tipo == "iPhone" }
    case .ipad: todos.filter { $0.tipo == "iPad" }
    case .moviles, .todo: todos
    case .mac, .ipa: []
    }
  }
}

@MainActor
final class Modelo: ObservableObject {
  let raiz = Bundle.main.object(forInfoDictionaryKey: "Raiz") as? String ?? "."
  @Published var aparatos: [Aparato] = []
  @Published var buscando = false
  @Published var trabajando = false
  @Published var paso = ""
  @Published var eleccion = Opcion.mac

  var salida: String { raiz + "/Instaladores" }
  var registro: String { salida + "/registro.log" }

  var version: String {
    let texto = (try? String(contentsOfFile: raiz + "/app-movil/pubspec.yaml", encoding: .utf8)) ?? ""
    let linea = texto.split(separator: "\n").first { $0.hasPrefix("version:") } ?? ""
    return String(linea.dropFirst(8).prefix { $0 != "+" }).trimmingCharacters(in: .whitespaces)
  }

  private func proceso(_ argumentos: [String]) -> (Process, Pipe) {
    let p = Process()
    let tubo = Pipe()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = [raiz + "/herramientas/instalar.sh"] + argumentos
    p.standardOutput = tubo
    p.standardError = tubo
    return (p, tubo)
  }

  func buscar() {
    buscando = true
    let (p, tubo) = proceso(["aparatos"])
    Task.detached {
      var texto = ""
      if (try? p.run()) != nil {
        texto = String(decoding: tubo.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      }
      let lista = texto.split(separator: "\n").compactMap { linea -> Aparato? in
        let c = linea.split(separator: "|").map(String.init)
        return c.count == 4 ? Aparato(udid: c[0], nombre: c[1], tipo: c[2]) : nil
      }
      await MainActor.run {
        self.aparatos = lista
        self.buscando = false
      }
    }
  }

  func compilar() {
    let udids = eleccion.aparatos(aparatos).map(\.udid)
    if [.iphone, .ipad, .moviles].contains(eleccion) && udids.isEmpty {
      avisar(
        "No hay ningún aparato disponible",
        "Conéctalo por cable o a la misma Wi-Fi, desbloquéalo y toca «Buscar aparatos».")
      return
    }
    let accion: String =
      switch eleccion {
      case .mac: "mac"
      case .iphone, .ipad, .moviles: "ios"
      case .ipa: "ipa"
      case .todo: "todo"
      }
    trabajando = true
    paso = "Empezando…"
    try? FileManager.default.createDirectory(atPath: salida, withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: registro, contents: nil)

    let (p, tubo) = proceso([accion] + udids)
    let destino = registro
    Task.detached {
      let archivo = FileHandle(forWritingAtPath: destino)
      var errores: [String] = []
      var resto = ""
      var codigo: Int32 = -1
      if (try? p.run()) != nil {
        while true {
          let datos = tubo.fileHandleForReading.availableData
          if datos.isEmpty { break }
          archivo?.write(datos)
          var lineas = (resto + String(decoding: datos, as: UTF8.self))
            .components(separatedBy: "\n")
          resto = lineas.removeLast()
          for linea in lineas {
            if linea.hasPrefix("ERROR: ") { errores.append(String(linea.dropFirst(7))) }
            if linea.hasPrefix("PASO: ") {
              let texto = String(linea.dropFirst(6))
              await MainActor.run { self.paso = texto }
            }
          }
        }
        p.waitUntilExit()
        codigo = p.terminationStatus
      }
      let fin = (codigo, errores.joined(separator: "\n"))
      await MainActor.run { self.terminar(fin.0, fin.1) }
    }
  }

  private func terminar(_ codigo: Int32, _ errores: String) {
    trabajando = false
    paso = ""
    switch codigo {
    case 0:
      let nota =
        [.mac, .ipa].contains(eleccion)
        ? "" : "\n\nCon un Apple ID gratuito la app caduca a los 7 días."
      avisar("Listo", "\(eleccion.titulo): terminado.\(nota)")
    case 3:
      if avisar(
        "Falta tu firma de Apple",
        "En Xcode elige Runner › Signing & Capabilities: selecciona tu equipo y pon un identificador tuyo.",
        otro: "Abrir Xcode")
      {
        NSWorkspace.shared.open(URL(fileURLWithPath: raiz + "/app-movil/ios/Runner.xcworkspace"))
      }
    default:
      if avisar(
        "Algo falló", errores.isEmpty ? "Mira el registro para ver el motivo." : errores,
        otro: "Ver el registro")
      {
        NSWorkspace.shared.open(URL(fileURLWithPath: registro))
      }
    }
  }

  @discardableResult
  private func avisar(_ titulo: String, _ texto: String, otro: String? = nil) -> Bool {
    let alerta = NSAlert()
    alerta.messageText = titulo
    alerta.informativeText = texto
    if let otro { alerta.addButton(withTitle: otro) }
    alerta.addButton(withTitle: "Cerrar")
    return alerta.runModal() == .alertFirstButtonReturn && otro != nil
  }

  func abrirSalida() {
    try? FileManager.default.createDirectory(atPath: salida, withIntermediateDirectories: true)
    NSWorkspace.shared.open(URL(fileURLWithPath: salida))
  }
}

struct Tarjeta: View {
  let opcion: Opcion
  let aparatos: [Aparato]
  let elegida: Bool

  private var detalle: (String, Bool) {
    switch opcion {
    case .mac: return ("App e instalador .dmg", false)
    case .ipa: return ("Para compartir", false)
    default:
      let suyos = opcion.aparatos(aparatos)
      if suyos.isEmpty { return ("Sin conectar", false) }
      return (suyos.count == 1 ? suyos[0].nombre : "\(suyos.count) conectados", true)
    }
  }

  var body: some View {
    let (texto, conectado) = detalle
    VStack(alignment: .leading, spacing: 8) {
      Image(systemName: opcion.icono)
        .font(.system(size: 24))
        .foregroundStyle(elegida ? Color.accentColor : .secondary)
        .frame(height: 30)
      Text(opcion.titulo).font(.headline)
      HStack(spacing: 5) {
        if conectado { Circle().fill(.green).frame(width: 7, height: 7) }
        Text(texto).font(.caption).foregroundStyle(.secondary).lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .contentShape(RoundedRectangle(cornerRadius: 12))
    .overlay(
      RoundedRectangle(cornerRadius: 12)
        .stroke(elegida ? Color.accentColor : .secondary.opacity(0.25), lineWidth: elegida ? 2 : 1))
  }
}

struct Ventana: View {
  @StateObject private var modelo = Modelo()

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        VStack(alignment: .leading) {
          Text("Gestor de Descargas \(modelo.version)").font(.title2.bold())
          Text("¿Qué quieres instalar?").foregroundStyle(.secondary)
        }
        Spacer()
        Button {
          modelo.buscar()
        } label: {
          Label(modelo.buscando ? "Buscando…" : "Buscar aparatos", systemImage: "arrow.clockwise")
        }
        .disabled(modelo.buscando || modelo.trabajando)
      }
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
        ForEach(Opcion.allCases, id: \.self) { opcion in
          Button {
            modelo.eleccion = opcion
          } label: {
            Tarjeta(opcion: opcion, aparatos: modelo.aparatos, elegida: modelo.eleccion == opcion)
          }
          .buttonStyle(.plain)
          .disabled(modelo.trabajando)
        }
      }
      if modelo.trabajando {
        HStack {
          ProgressView().controlSize(.small)
          Text("\(modelo.paso)  (no cierres esta ventana)").foregroundStyle(.secondary)
        }
      }
      HStack {
        Button("Abrir Instaladores") { modelo.abrirSalida() }
        Spacer()
        Button("Compilar e instalar") { modelo.compilar() }
          .buttonStyle(.borderedProminent)
          .disabled(modelo.trabajando || modelo.buscando)
      }
    }
    .padding(20)
    .frame(width: 620)
    .onAppear { modelo.buscar() }
  }
}

final class Delegado: NSObject, NSApplicationDelegate {
  func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
}

@main
struct Instalador: App {
  @NSApplicationDelegateAdaptor(Delegado.self) private var delegado

  var body: some Scene {
    Window("Gestor de Descargas · Instalar", id: "principal") { Ventana() }
      .windowResizability(.contentSize)
  }
}
