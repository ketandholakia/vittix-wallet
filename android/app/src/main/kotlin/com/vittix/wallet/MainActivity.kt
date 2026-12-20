package com.vittix.wallet

import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.embedding.android.FlutterFragmentActivity

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "com.vittix.wallet/sms_capture"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "pullCapturedSms" -> {
                    if (!SmsCaptureIo.submit {
                        try {
                            val items = SmsCaptureStore(applicationContext).pullAll()
                            runOnUiThread { result.success(items) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("SMS_CAPTURE_FAILED", "Unable to read captured transactions.", null) }
                        }
                    }) {
                        result.error("SMS_CAPTURE_BUSY", "SMS capture is busy. Try again.", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
