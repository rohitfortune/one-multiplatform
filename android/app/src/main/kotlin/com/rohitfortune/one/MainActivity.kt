package com.rohitfortune.one

import android.content.Intent
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val wifiChannelName = "com.rohitfortune.one/wifi_foreground"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, wifiChannelName)

        WifiTransferForegroundService.onStopRequested = {
            runOnUiThread {
                channel.invokeMethod("stopFromNotification", null)
            }
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startForeground" -> {
                    val url = call.argument<String>("url") ?: "HTTPS server active"
                    val intent = Intent(this, WifiTransferForegroundService::class.java).apply {
                        action = WifiTransferForegroundService.ACTION_START
                        putExtra(WifiTransferForegroundService.EXTRA_URL, url)
                    }
                    ContextCompat.startForegroundService(this, intent)
                    result.success(null)
                }
                "stopForeground" -> {
                    val intent = Intent(this, WifiTransferForegroundService::class.java)
                    stopService(intent)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        WifiTransferForegroundService.onStopRequested = null
        super.onDestroy()
    }
}
