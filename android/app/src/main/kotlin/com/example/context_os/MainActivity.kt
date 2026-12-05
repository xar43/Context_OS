package com.example.context_os

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

// Android MainActivity aur Flutter Engine ko ContextBridgeManager ke zariye connect karta hai
class MainActivity : FlutterActivity() {

    // Bridge manager aur dono communication channels ke clean references
    private var bridgeManager: ContextBridgeManager? = null
    private var eventChannel: EventChannel? = null
    private var methodChannel: MethodChannel? = null

    // Flutter engine boot hote hi EventChannel (live stream) aur MethodChannel (commands) register karte hain
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        captureWidgetIntent(intent)

        // Agar engine dubara configure ho toh purane bridge ko pehle cleanly dispose karo
        bridgeManager?.dispose()

        val manager = ContextBridgeManager(this)
        bridgeManager = manager

        // Dart aur Kotlin ke beech exact matching channel names attach karo
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        eventChannel = EventChannel(messenger, ContextBridgeManager.EVENT_CHANNEL_NAME).apply {
            setStreamHandler(manager)
        }
        methodChannel = MethodChannel(messenger, ContextBridgeManager.METHOD_CHANNEL_NAME).apply {
            setMethodCallHandler(manager)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureWidgetIntent(intent)
    }

    private fun captureWidgetIntent(launchIntent: Intent?) {
        val action = launchIntent?.getStringExtra("widget_action")?.takeIf { it.isNotBlank() }
            ?: return
        ContextSensorRuntime.pendingWidgetAction = action
        launchIntent.removeExtra("widget_action")
    }

    // Android runtime permission popup (Mic / GPS) ka result bridgeManager ko forward karta hai
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (bridgeManager?.onRequestPermissionsResult(requestCode, permissions, grantResults) == true) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    // Activity destroy hone par channels detach karta hai aur saare 5 hardware sensors band karta hai
    override fun onDestroy() {
        eventChannel?.setStreamHandler(null)
        methodChannel?.setMethodCallHandler(null)
        bridgeManager?.dispose()
        bridgeManager = null
        eventChannel = null
        methodChannel = null
        super.onDestroy()
    }
}