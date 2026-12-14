package br.com.segepes.app

import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Relógio monotônico para a hora de captura da fila offline do
        // professor: não muda quando o usuário altera a hora do aparelho e
        // conta também com o aparelho dormindo; só zera ao reiniciar.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "br.com.segepes.app/relogio")
            .setMethodCallHandler { call, result ->
                if (call.method == "ler") {
                    val inicializacao = try {
                        Settings.Global.getInt(contentResolver, Settings.Global.BOOT_COUNT).toString()
                    } catch (e: Settings.SettingNotFoundException) {
                        ""
                    }
                    result.success(
                        mapOf(
                            "monotonicoMs" to SystemClock.elapsedRealtime(),
                            "inicializacao" to inicializacao,
                        )
                    )
                } else {
                    result.notImplemented()
                }
            }
    }
}
