import Flutter
import UIKit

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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SegepesRelogio") {
      RelogioMonotonico.registrar(no: registrar.messenger())
    }
  }
}

/// Relógio monotônico para a hora de captura da fila offline do professor:
/// não muda quando o usuário altera a hora do aparelho e conta também com o
/// aparelho dormindo (CLOCK_MONOTONIC no iOS); só zera ao reiniciar.
enum RelogioMonotonico {
  static func registrar(no messenger: FlutterBinaryMessenger) {
    let canal = FlutterMethodChannel(name: "br.com.segepes.app/relogio", binaryMessenger: messenger)
    canal.setMethodCallHandler { chamada, resultado in
      guard chamada.method == "ler" else {
        resultado(FlutterMethodNotImplemented)
        return
      }
      let monotonicoMs = Int64(clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1_000_000)
      resultado(["monotonicoMs": monotonicoMs, "inicializacao": inicializacao()])
    }
  }

  /// Instante da última inicialização (segundos), para saber se o aparelho
  /// reiniciou desde a última leitura guardada.
  private static func inicializacao() -> String {
    var boot = timeval()
    var tamanho = MemoryLayout<timeval>.stride
    var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
    guard sysctl(&mib, 2, &boot, &tamanho, nil, 0) == 0 else { return "" }
    return String(boot.tv_sec)
  }
}
