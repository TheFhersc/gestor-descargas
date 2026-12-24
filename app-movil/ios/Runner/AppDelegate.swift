import AVFoundation
import BackgroundTasks
import Flutter
import UIKit
import VideoToolbox

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    Compartidos.conectar(engineBridge.applicationRegistrar.messenger())

    let medios = FlutterMethodChannel(
      name: "gestor/medios",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    let fondo = SegundoPlano()
    medios.setMethodCallHandler { llamada, responder in
      switch llamada.method {
      case "fondoIniciar":
        fondo.iniciar()
        responder(nil)
      case "fondoProgreso":
        let datos = llamada.arguments as? [String: Any]
        fondo.avanzar(
          datos?["porcentaje"] as? Int ?? 0, texto: datos?["texto"] as? String ?? "")
        responder(nil)
      case "fondoFin":
        fondo.terminar()
        responder(nil)
      case "admiteAv1":
        responder(VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1))
      case "unir":
        guard let datos = llamada.arguments as? [String: String],
          let video = datos["video"], let audio = datos["audio"],
          let salida = datos["salida"]
        else {
          responder(FlutterError(code: "datos", message: "Faltan rutas", details: nil))
          return
        }
        Task {
          do {
            try await unirPistas(
              video: URL(fileURLWithPath: video), audio: URL(fileURLWithPath: audio),
              salida: URL(fileURLWithPath: salida))
            await MainActor.run { responder(nil) }
          } catch {
            await MainActor.run {
              responder(
                FlutterError(code: "union", message: error.localizedDescription, details: nil))
            }
          }
        }
      default:
        responder(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Tarea de procesamiento continuo: la descarga sigue al salir de la app y
/// iOS muestra su avance. En iOS anteriores a 26 no hace nada.
final class SegundoPlano {
  private var tarea: BGTask?
  private var identificador: String?

  func iniciar() {
    guard #available(iOS 26.0, *), identificador == nil,
      let paquete = Bundle.main.bundleIdentifier
    else { return }
    let id = "\(paquete).descarga.\(UUID().uuidString)"
    BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) {
      [weak self] nueva in
      guard let self, self.identificador == id,
        let continua = nueva as? BGContinuedProcessingTask
      else {
        nueva.setTaskCompleted(success: true)
        return
      }
      continua.progress.totalUnitCount = 10000
      continua.expirationHandler = { [weak self] in
        DispatchQueue.main.async { self?.terminar() }
      }
      self.tarea = continua
    }
    let pedido = BGContinuedProcessingTaskRequest(
      identifier: id, title: "Descargando", subtitle: "Preparando")
    pedido.strategy = .fail
    do {
      try BGTaskScheduler.shared.submit(pedido)
      identificador = id
    } catch {
      NSLog("Sin segundo plano: \(error)")
    }
  }

  func avanzar(_ porcentaje: Int, texto: String) {
    guard #available(iOS 26.0, *), let continua = tarea as? BGContinuedProcessingTask
    else { return }
    continua.progress.completedUnitCount = Int64(porcentaje)
    continua.updateTitle("Descargando", subtitle: texto)
  }

  func terminar() {
    tarea?.setTaskCompleted(success: true)
    tarea = nil
    identificador = nil
  }
}

/// Duracion del audio contando sus muestras. En el aparato, la duracion
/// declarada y la de la ultima muestra pueden venir al doble, asi que todas
/// se cuentan con la duracion de la primera (en AAC es constante).
private func duracionReal(_ url: URL) async throws -> CMTime {
  let fallo = NSError(
    domain: "union", code: 2,
    userInfo: [NSLocalizedDescriptionKey: "No se pudo medir el audio"])
  let recurso = AVURLAsset(url: url)
  guard let pista = try await recurso.loadTracks(withMediaType: .audio).first
  else { throw fallo }
  let lector = try AVAssetReader(asset: recurso)
  let salida = AVAssetReaderTrackOutput(track: pista, outputSettings: nil)
  salida.alwaysCopiesSampleData = false
  lector.add(salida)
  guard lector.startReading() else { throw lector.error ?? fallo }
  var normal = CMTime.invalid
  var fin = CMTime.zero
  while let muestra = salida.copyNextSampleBuffer() {
    let cuantas = CMSampleBufferGetNumSamples(muestra)
    let inicio = CMSampleBufferGetPresentationTimeStamp(muestra)
    guard cuantas > 0, inicio.isNumeric else { continue }
    if !normal.isNumeric {
      var tiempos = CMSampleTimingInfo()
      guard CMSampleBufferGetSampleTimingInfo(muestra, at: 0, timingInfoOut: &tiempos) == noErr
      else { continue }
      normal = tiempos.duration
    }
    let largo = CMTimeMultiply(normal, multiplier: Int32(cuantas))
    fin = CMTimeMaximum(fin, CMTimeAdd(inicio, largo))
  }
  guard lector.status == .completed, fin > .zero else { throw lector.error ?? fallo }
  return fin
}

/// Junta una pista de video y una de audio en un MP4, sin recodificar.
private func unirPistas(video: URL, audio: URL, salida: URL) async throws {
  let fallo = NSError(
    domain: "union", code: 1,
    userInfo: [NSLocalizedDescriptionKey: "Formato que el aparato no puede unir"])
  let mezcla = AVMutableComposition()
  // En los MP4 fragmentados de YouTube iOS puede declarar el doble de la
  // duracion real; se mide leyendo las muestras del audio y sirve de tope.
  let tope = try await duracionReal(audio)
  for (url, tipo) in [(video, AVMediaType.video), (audio, AVMediaType.audio)] {
    let recurso = AVURLAsset(url: url)
    guard let pista = try await recurso.loadTracks(withMediaType: tipo).first,
      let destino = mezcla.addMutableTrack(
        withMediaType: tipo, preferredTrackID: kCMPersistentTrackID_Invalid)
    else { throw fallo }
    var rango = try await pista.load(.timeRange)
    rango.duration = CMTimeMinimum(rango.duration, tope)
    try destino.insertTimeRange(rango, of: pista, at: .zero)
    destino.preferredTransform = try await pista.load(.preferredTransform)
  }
  guard
    let sesion = AVAssetExportSession(
      asset: mezcla, presetName: AVAssetExportPresetPassthrough)
  else { throw fallo }
  sesion.outputURL = salida
  sesion.outputFileType = .mp4
  await sesion.export()
  if sesion.status != .completed {
    try? FileManager.default.removeItem(at: salida)
    throw sesion.error ?? fallo
  }
}
