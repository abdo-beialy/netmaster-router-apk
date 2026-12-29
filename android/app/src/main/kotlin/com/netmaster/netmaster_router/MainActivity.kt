package com.netmaster.netmaster_router

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "netbig/keep_alive").setMethodCallHandler { call, result ->
            val text = call.argument<String>("text") ?: ""
            val intent = Intent(applicationContext, RouterWorkService::class.java)
            try {
                when (call.method) {
                    "start" -> {
                        applicationContext.startService(intent.putExtra("text", text))
                        result.success(true)
                    }
                    "stop" -> {
                        applicationContext.stopService(intent)
                        if (text.isNotEmpty()) RouterWorkService.showResult(applicationContext, text)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                // The work still goes on while the app is open.
                result.success(false)
            }
        }
    }
}
