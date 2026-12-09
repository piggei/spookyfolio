package io.github.piggei.spookyfolio

import io.flutter.embedding.android.FlutterActivity

import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var privacyChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        privacyChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "spookyfolio/credential_privacy"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "setSecure") {
                    result.notImplemented()
                } else {
                    val enabled = call.arguments as? Boolean
                    if (enabled == null) {
                        result.error("invalid_argument", "Expected boolean", null)
                    } else {
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        privacyChannel?.setMethodCallHandler(null)
        privacyChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
