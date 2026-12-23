package com.tapna.app

import android.content.Intent
import android.nfc.NfcAdapter
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var linksChannel: MethodChannel? = null
    private var pendingLink: String? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        pendingLink = intent?.dataString
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = intent.dataString
        if (!link.isNullOrBlank()) {
            pendingLink = link
            linksChannel?.invokeMethod("onLink", link)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.tapna.app/nfc")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setPayload" -> {
                        NdefHostApduService.payload = call.argument<String>("payload") ?: ""
                        result.success(true)
                    }
                    "nfcEnabled" -> {
                        val nfc = NfcAdapter.getDefaultAdapter(this)
                        result.success(nfc != null && nfc.isEnabled)
                    }
                    else -> result.notImplemented()
                }
            }
        linksChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.tapna.app/links")
        linksChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> result.success(pendingLink)
                else -> result.notImplemented()
            }
        }
    }
}
