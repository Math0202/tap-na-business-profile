package com.tapna.app

import android.content.Intent
import android.nfc.NfcAdapter
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var linksChannel: MethodChannel? = null
    private var pendingLink: String? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        // Drop a leftover notification from a previous process so the QR
        // only appears while this app session is running.
        LockQrNotification.hide(this)
        super.onCreate(savedInstanceState)
        LockQrNotification.startWatching(this)
        pendingLink = intent?.dataString
    }

    override fun onResume() {
        super.onResume()
        LockQrNotification.syncVisibility(this)
    }

    override fun onDestroy() {
        if (isFinishing) {
            LockQrNotification.hide(this)
        }
        super.onDestroy()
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.tapna.app/lock_qr")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "show" -> {
                        LockQrNotification.show(
                            this,
                            call.argument<String>("name") ?: "",
                            call.argument<String>("title") ?: "",
                            call.argument<String>("company") ?: "",
                        )
                        result.success(true)
                    }
                    "refresh" -> {
                        LockQrNotification.refreshIfActive(this)
                        result.success(true)
                    }
                    "hide" -> {
                        LockQrNotification.hide(this)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
