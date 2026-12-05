package com.example.context_os

import android.Manifest
import android.app.Activity
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.concurrent.atomic.AtomicBoolean

// Connects Flutter EventChannel/MethodChannel to shared ContextSensorRuntime + Background Foreground Service
class ContextBridgeManager(activity: Activity) :
    EventChannel.StreamHandler,
    MethodChannel.MethodCallHandler {

    companion object {
        // Dart aur Kotlin ke beech exact matching channel names
        const val EVENT_CHANNEL_NAME = "context_os/context_stream"
        const val METHOD_CHANNEL_NAME = "context_os/control"
        private const val PERMISSION_REQUEST_CODE = 3701
    }

    private val appContext = activity.applicationContext
    private val activityRef = WeakReference(activity)
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    @Volatile
    private var pendingPermissionResult: MethodChannel.Result? = null

    @Volatile
    private var isStreaming: Boolean = false
    private val emitQueued = AtomicBoolean(false)

    init {
        ContextSensorRuntime.ensureInitialized(appContext)
    }

    private val emitRunnable = Runnable {
        emitQueued.set(false)
        if (isStreaming) {
            eventSink?.success(buildSnapshotMap())
        }
    }

    private val tickerRunnable = object : Runnable {
        override fun run() {
            if (!isStreaming) return
            emitToMainThread()
            mainHandler.postDelayed(this, ContextSensorRuntime.tickerIntervalMs)
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        isStreaming = true
        ContextSensorRuntime.attachUiListener(appContext) { emitToMainThread() }

        // Keep background foreground service alive whenever Background Guard is enabled
        if (ContextSensorRuntime.isBackgroundEnabled(appContext)) {
            ContextForegroundService.startOrRefresh(appContext)
        }
        emitToMainThread()

        mainHandler.removeCallbacks(tickerRunnable)
        mainHandler.postDelayed(tickerRunnable, ContextSensorRuntime.tickerIntervalMs)
    }

    override fun onCancel(arguments: Any?) {
        isStreaming = false
        eventSink = null
        mainHandler.removeCallbacks(tickerRunnable)
        mainHandler.removeCallbacks(emitRunnable)
        emitQueued.set(false)

        // Leaves sensors active in background if ContextForegroundService is running
        ContextSensorRuntime.detachUiListener()
    }

    fun buildSnapshotMap(): Map<String, Any?> {
        val power = ContextSensorRuntime.powerMonitor.latestSnapshot(refreshCurrent = true)
        val net = ContextSensorRuntime.connectivityMonitor.latestSnapshot()
        val motion = ContextSensorRuntime.motionMonitor.latestSnapshot()
        val noise = ContextSensorRuntime.noiseMonitor.latestSnapshot()
        val loc = ContextSensorRuntime.adaptiveActuator.latestLocationSnapshot()

        return mapOf(
            "timestampMs" to System.currentTimeMillis(),
            "tickerIntervalMs" to ContextSensorRuntime.tickerIntervalMs,
            "power" to mapOf(
                "batteryPercent" to power.batteryPercent,
                "isCharging" to power.isCharging,
                "currentMa" to power.currentMa,
                "temperatureC" to power.temperatureC,
            ),
            "network" to mapOf(
                "transport" to net.transport,
                "isConnected" to net.isConnected,
                "isValidated" to net.isValidated,
                "isMetered" to net.isMetered,
                "downstreamKbps" to net.downstreamKbps,
                "isWeakSignal" to net.isWeakSignal,
                "rssiDbm" to net.rssiDbm,
            ),
            "motion" to mapOf(
                "magnitudeMs2" to motion.magnitudeMs2,
                "peakWindowMs2" to motion.peakWindowMs2,
                "sensorType" to motion.sensorType,
                "samplingMode" to motion.samplingMode,
                "eventCount" to motion.eventCount,
            ),
            "noise" to mapOf(
                "decibels" to noise.decibels,
                "peakDecibels" to noise.peakDecibels,
                "hasPermission" to noise.hasPermission,
                "isActive" to noise.isActive,
                "status" to noise.status,
            ),
            "location" to mapOf(
                "latitude" to loc.latitude,
                "longitude" to loc.longitude,
                "accuracyMeters" to loc.accuracyMeters?.toDouble(),
                "provider" to loc.provider,
                "gpsMode" to loc.gpsMode,
                "hasPermission" to loc.hasPermission,
            ),
        )
    }

    private fun emitToMainThread() {
        if (!isStreaming || eventSink == null) return
        if (!emitQueued.compareAndSet(false, true)) return
        mainHandler.post(emitRunnable)
    }

    fun updateAdaptiveConfig(args: Map<*, *>?) {
        if (args == null) return

        val nextLowPowerSensors =
            (args["lowPowerSensors"] as? Boolean) ?: ContextSensorRuntime.lowPowerSensors
        val nextNoiseLowPower =
            (args["noiseLowPower"] as? Boolean) ?: ContextSensorRuntime.noiseLowPower
        val nextGpsMode =
            (args["gpsMode"] as? String)?.lowercase() ?: ContextSensorRuntime.currentGpsMode
        val rawTicker =
            (args["tickerIntervalMs"] as? Number)?.toLong() ?: ContextSensorRuntime.tickerIntervalMs
        val nextTickerMs = rawTicker.coerceIn(500L, 5000L)

        val prevTickerMs = ContextSensorRuntime.tickerIntervalMs
        val changed = ContextSensorRuntime.updateAdaptiveConfig(
            nextLowPowerSensors = nextLowPowerSensors,
            nextNoiseLowPower = nextNoiseLowPower,
            nextGpsMode = nextGpsMode,
            nextTickerMs = nextTickerMs,
        )

        if (nextTickerMs != prevTickerMs && isStreaming) {
            mainHandler.removeCallbacks(tickerRunnable)
            mainHandler.postDelayed(tickerRunnable, nextTickerMs)
        }

        if (changed) {
            emitToMainThread()
        }
    }

    fun getPermissionStatusMap(): Map<String, Boolean> {
        return mapOf(
            "audio" to ContextSensorRuntime.noiseMonitor.hasAudioPermission(),
            "location" to ContextSensorRuntime.adaptiveActuator.hasAnyLocationPermission(),
            "sms" to ContextSensorRuntime.adaptiveActuator.hasSmsPermission(),
        )
    }

    fun requestRuntimePermissions(result: MethodChannel.Result, includeSms: Boolean = false) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            result.success(getPermissionStatusMap())
            return
        }

        val missing = mutableListOf<String>()
        if (!includeSms) {
            if (!ContextSensorRuntime.noiseMonitor.hasAudioPermission()) {
                missing.add(Manifest.permission.RECORD_AUDIO)
            }
            if (!ContextSensorRuntime.adaptiveActuator.hasAnyLocationPermission()) {
                missing.add(Manifest.permission.ACCESS_FINE_LOCATION)
                missing.add(Manifest.permission.ACCESS_COARSE_LOCATION)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                !ContextSensorRuntime.hasNotificationPermission(appContext)
            ) {
                missing.add(Manifest.permission.POST_NOTIFICATIONS)
            }
        } else {
            if (!ContextSensorRuntime.adaptiveActuator.hasSmsPermission()) {
                missing.add(Manifest.permission.SEND_SMS)
            }
            if (!ContextSensorRuntime.adaptiveActuator.hasPhoneStatePermission()) {
                missing.add(Manifest.permission.READ_PHONE_STATE)
            }
        }

        if (missing.isEmpty()) {
            ContextSensorRuntime.refreshPermissionSensitiveMonitors()
            result.success(getPermissionStatusMap())
            return
        }

        val activity = activityRef.get()
        if (activity == null || activity.isFinishing || activity.isDestroyed) {
            result.success(getPermissionStatusMap())
            return
        }

        if (pendingPermissionResult != null) {
            result.error("PERMISSION_IN_PROGRESS", "Permission request already in progress", null)
            return
        }

        pendingPermissionResult = result
        activity.requestPermissions(missing.toTypedArray(), PERMISSION_REQUEST_CODE)
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != PERMISSION_REQUEST_CODE) return false

        val callback = pendingPermissionResult
        pendingPermissionResult = null

        ContextSensorRuntime.refreshPermissionSensitiveMonitors()
        if (ContextSensorRuntime.isBackgroundEnabled(appContext)) {
            // Re-promote FGS types from Activity foreground context so Mic/Location stay active in background
            ContextForegroundService.startOrRefresh(appContext, ContextForegroundService.ACTION_REFRESH)
        }
        if (isStreaming) {
            emitToMainThread()
        }

        callback?.success(getPermissionStatusMap())
        return true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getSnapshot" -> result.success(buildSnapshotMap())
            "updateAdaptiveConfig" -> {
                updateAdaptiveConfig(call.arguments as? Map<*, *>)
                result.success(true)
            }
            "triggerHaptic" -> {
                val pattern = call.argument<String>("pattern") ?: "quiet"
                result.success(ContextSensorRuntime.adaptiveActuator.triggerHaptic(pattern))
            }
            "openEmergencyDialer" -> {
                val number = call.argument<String>("number") ?: "112"
                result.success(ContextSensorRuntime.adaptiveActuator.openEmergencyDialer(number))
            }
            "sendGuardianSms" -> {
                val number = call.argument<String>("number") ?: ""
                val message = call.argument<String>("message") ?: ""
                ContextSensorRuntime.adaptiveActuator.sendGuardianSmsAsync(number, message) { status ->
                    result.success(status)
                }
            }
            "openSmsComposer" -> {
                val number = call.argument<String>("number") ?: ""
                val message = call.argument<String>("message") ?: ""
                result.success(ContextSensorRuntime.adaptiveActuator.openSmsComposer(number, message))
            }
            "openAppSettings" -> {
                result.success(ContextSensorRuntime.adaptiveActuator.openAppSettings())
            }
            "openExternalUrl" -> {
                val url = call.argument<String>("url") ?: ""
                result.success(ContextSensorRuntime.adaptiveActuator.openExternalUrl(url))
            }
            "setBackgroundMonitoring" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                ContextSensorRuntime.setBackgroundEnabled(appContext, enabled)
                if (enabled) {
                    ContextSensorRuntime.ensureMonitorsRunning(appContext)
                    ContextForegroundService.startOrRefresh(appContext, ContextForegroundService.ACTION_START)
                } else {
                    ContextForegroundService.stop(appContext)
                }
                result.success(enabled)
            }
            "getBackgroundMonitoringStatus" -> {
                result.success(ContextSensorRuntime.isBackgroundEnabled(appContext))
            }
            "consumePendingWidgetAction" -> {
                result.success(ContextSensorRuntime.consumePendingWidgetAction())
            }
            "requestPinHomeWidget" -> {
                result.success(ContextWidgetProvider.requestPinWidget(appContext))
            }
            "syncBackgroundSosConfig" -> {
                val phone = call.argument<String>("phone") ?: ""
                val ntfyTopic = call.argument<String>("ntfyTopic") ?: ""
                val webhookUrl = call.argument<String>("webhookUrl") ?: ""
                val autoSosEnabled = call.argument<Boolean>("autoSosEnabled") ?: true
                val modeLabel = call.argument<String>("modeLabel") ?: "Balanced"
                ContextSensorRuntime.saveSosConfig(
                    context = appContext,
                    phone = phone,
                    ntfyTopic = ntfyTopic,
                    webhookUrl = webhookUrl,
                    autoSosEnabled = autoSosEnabled,
                    modeLabel = modeLabel,
                )
                ContextForegroundService.updateStatusNotification(appContext, modeLabel)
                result.success(true)
            }
            "getPermissionStatus" -> result.success(getPermissionStatusMap())
            "requestRuntimePermissions" -> {
                val includeSms = call.argument<Boolean>("includeSms") == true
                requestRuntimePermissions(result, includeSms = includeSms)
            }
            "refreshSensors" -> {
                if (isStreaming) {
                    ContextSensorRuntime.connectivityMonitor.latestSnapshot(refresh = true)
                    emitToMainThread()
                }
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    fun dispose() {
        pendingPermissionResult = null
        onCancel(null)
        activityRef.clear()
    }
}
