package com.example.context_os

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import java.util.concurrent.Executors
import kotlin.math.abs

data class WidgetTelemetry(
    val batteryPercent: Int,
    val isCharging: Boolean,
    val currentMa: Double,
    val temperatureC: Double,
    val noiseDb: Double,
    val peakNoiseDb: Double,
    val hasAudioPermission: Boolean,
    val isNoiseActive: Boolean,
    val motionMs2: Double,
    val peakMotionMs2: Double,
    val isMotionLive: Boolean,
    val networkLabel: String,
    val isNetworkConnected: Boolean,
)

data class BackgroundSosConfig(
    val bgEnabled: Boolean = true,
    val phone: String = "",
    val ntfyTopic: String = "",
    val webhookUrl: String = "",
    val autoSosEnabled: Boolean = true,
    val modeLabel: String = "Balanced",
)

// Application-scoped singleton holding the 5 hardware monitors so UI and ForegroundService share one sensor pipeline
object ContextSensorRuntime {

    private const val PREFS_NAME = "context_os_bg_sos"
    private const val KEY_BG_ENABLED = "bg_enabled"
    private const val KEY_PHONE = "guardian_phone"
    private const val KEY_NTFY_TOPIC = "ntfy_topic"
    private const val KEY_WEBHOOK_URL = "webhook_url"
    private const val KEY_AUTO_SOS = "auto_sos_enabled"
    private const val KEY_MODE_LABEL = "mode_label"

    private val lock = Any()
    private val widgetExecutor = Executors.newSingleThreadExecutor()

    @Volatile
    private var initialized = false

    @Volatile
    private var lastWidgetPushMs: Long = 0L

    @Volatile
    private var widgetUpdateScheduled: Boolean = false

    @Volatile
    private var lastWidgetBat: Int = -1

    @Volatile
    private var lastWidgetCharging: Boolean? = null

    @Volatile
    private var lastWidgetDb: Double = -1.0

    @Volatile
    private var lastWidgetMotion: Double = -1.0

    @Volatile
    private var lastWidgetNet: String = ""

    private lateinit var appContext: Context
    lateinit var powerMonitor: PowerMonitor
        private set
    lateinit var connectivityMonitor: ConnectivityMonitor
        private set
    lateinit var motionMonitor: MotionMonitor
        private set
    lateinit var noiseMonitor: NoiseMonitor
        private set
    lateinit var adaptiveActuator: AdaptiveActuator
        private set

    @Volatile
    var lowPowerSensors: Boolean = false

    @Volatile
    var noiseLowPower: Boolean = false

    @Volatile
    var currentGpsMode: String = "balanced"

    @Volatile
    var tickerIntervalMs: Long = 1000L

    @Volatile
    private var uiListener: (() -> Unit)? = null

    @Volatile
    private var serviceWatchdogListener: ((MotionSnapshot, NoiseSnapshot) -> Unit)? = null

    @Volatile
    var pendingWidgetAction: String? = null

    fun consumePendingWidgetAction(): String? {
        val action = pendingWidgetAction
        pendingWidgetAction = null
        return action
    }

    val hasUiListener: Boolean
        get() = uiListener != null

    fun ensureInitialized(context: Context) {
        if (initialized) return
        synchronized(lock) {
            if (initialized) return
            appContext = context.applicationContext
            powerMonitor = PowerMonitor(appContext) { notifyListeners() }
            connectivityMonitor = ConnectivityMonitor(appContext) { notifyListeners() }
            motionMonitor = MotionMonitor(appContext) { snap ->
                notifyListeners()
                serviceWatchdogListener?.invoke(snap, noiseMonitor.latestSnapshot())
            }
            noiseMonitor = NoiseMonitor(appContext) { snap ->
                notifyListeners()
                serviceWatchdogListener?.invoke(motionMonitor.latestSnapshot(), snap)
            }
            adaptiveActuator = AdaptiveActuator(appContext) { notifyListeners() }
            initialized = true
        }
    }

    private fun notifyListeners() {
        uiListener?.invoke()
        maybeScheduleWidgetRefresh()
    }

    private fun maybeScheduleWidgetRefresh() {
        if (!initialized || widgetUpdateScheduled) return
        val pm = appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
        if (pm != null && !pm.isInteractive) return

        val now = System.currentTimeMillis()
        val elapsed = now - lastWidgetPushMs
        if (elapsed < 2_200L) return

        val power = powerMonitor.latestSnapshot(false)
        val noise = noiseMonitor.latestSnapshot()
        val motion = motionMonitor.latestSnapshot()
        val net = connectivityMonitor.latestSnapshot(false)
        val netLabel = formatNetworkLabel(net.isConnected, net.transport)

        val changed =
            power.batteryPercent != lastWidgetBat ||
                power.isCharging != lastWidgetCharging ||
                abs(noise.decibels - lastWidgetDb) >= 2.0 ||
                abs(motion.magnitudeMs2 - lastWidgetMotion) >= 0.45 ||
                netLabel != lastWidgetNet
        if (!changed && elapsed < 10_000L) return
        if (!ContextWidgetProvider.hasInstalledWidgets(appContext)) return

        lastWidgetBat = power.batteryPercent
        lastWidgetCharging = power.isCharging
        lastWidgetDb = noise.decibels
        lastWidgetMotion = motion.magnitudeMs2
        lastWidgetNet = netLabel
        lastWidgetPushMs = now
        widgetUpdateScheduled = true

        widgetExecutor.execute {
            try {
                ContextWidgetProvider.updateAllWidgets(appContext)
            } finally {
                widgetUpdateScheduled = false
            }
        }
    }

    fun readWidgetTelemetry(context: Context): WidgetTelemetry {
        val appCtx = context.applicationContext
        if (initialized) {
            val power = powerMonitor.latestSnapshot(refreshCurrent = true)
            val net = connectivityMonitor.latestSnapshot(refresh = true)
            val motion = motionMonitor.latestSnapshot()
            val noise = noiseMonitor.latestSnapshot()
            val sensorsRunning = uiListener != null || ContextForegroundService.isRunning
            return WidgetTelemetry(
                batteryPercent = power.batteryPercent.coerceIn(0, 100),
                isCharging = power.isCharging,
                currentMa = power.currentMa,
                temperatureC = power.temperatureC,
                noiseDb = noise.decibels,
                peakNoiseDb = noise.peakDecibels,
                hasAudioPermission = noise.hasPermission,
                isNoiseActive = sensorsRunning && noise.isActive,
                motionMs2 = motion.magnitudeMs2,
                peakMotionMs2 = motion.peakWindowMs2,
                isMotionLive = sensorsRunning,
                networkLabel = formatNetworkLabel(net.isConnected, net.transport),
                isNetworkConnected = net.isConnected,
            )
        }

        val bm = appCtx.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        val cap = (bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: 0).coerceIn(0, 100)
        val rawUa = bm?.getLongProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW) ?: Long.MIN_VALUE
        val currentMa = if (rawUa == Long.MIN_VALUE || rawUa == Int.MIN_VALUE.toLong()) {
            0.0
        } else {
            abs(rawUa) / 1000.0
        }

        val stickyBattery = appCtx.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val plugged = stickyBattery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
        val status = stickyBattery?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val isCharging = plugged != 0 || status == BatteryManager.BATTERY_STATUS_CHARGING
        val tempTenths = stickyBattery?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) ?: 0
        val tempC = tempTenths / 10.0

        val (isNetConnected, netLabel) = readFallbackNetworkLabel(appCtx)
        val hasMic = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            appCtx.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }

        return WidgetTelemetry(
            batteryPercent = cap,
            isCharging = isCharging,
            currentMa = currentMa,
            temperatureC = tempC,
            noiseDb = 0.0,
            peakNoiseDb = 0.0,
            hasAudioPermission = hasMic,
            isNoiseActive = false,
            motionMs2 = 0.0,
            peakMotionMs2 = 0.0,
            isMotionLive = false,
            networkLabel = netLabel,
            isNetworkConnected = isNetConnected,
        )
    }

    private fun readFallbackNetworkLabel(context: Context): Pair<Boolean, String> {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return Pair(false, "Offline")
        val caps = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            cm.getNetworkCapabilities(cm.activeNetwork)
        } else {
            null
        } ?: return Pair(false, "Offline")

        return when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> Pair(true, "Wi-Fi")
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> Pair(true, "Cell")
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> Pair(true, "Eth")
            else -> Pair(true, "Net")
        }
    }

    private fun formatNetworkLabel(isConnected: Boolean, transport: String): String {
        if (!isConnected) return "Offline"
        return when (transport.lowercase()) {
            "wifi" -> "Wi-Fi"
            "cellular" -> "Cell"
            "ethernet" -> "Eth"
            "offline" -> "Offline"
            else -> "Net"
        }
    }

    fun attachUiListener(context: Context, listener: () -> Unit) {
        ensureInitialized(context)
        uiListener = listener
        ensureMonitorsRunning(context)
    }

    fun detachUiListener() {
        uiListener = null
        stopMonitorsIfIdle()
    }

    fun attachServiceWatchdog(
        context: Context,
        listener: (MotionSnapshot, NoiseSnapshot) -> Unit,
    ) {
        ensureInitialized(context)
        serviceWatchdogListener = listener
        ensureMonitorsRunning(context)
    }

    fun detachServiceWatchdog() {
        serviceWatchdogListener = null
        stopMonitorsIfIdle()
    }

    fun ensureMonitorsRunning(context: Context) {
        ensureInitialized(context)
        powerMonitor.start()
        connectivityMonitor.start()
        motionMonitor.start(lowPowerSensors)
        noiseMonitor.start(noiseLowPower)
        adaptiveActuator.startLocation(currentGpsMode)
    }

    fun refreshPermissionSensitiveMonitors() {
        if (!initialized) return
        if (uiListener == null && !ContextForegroundService.isRunning) return
        if (noiseMonitor.hasAudioPermission()) {
            noiseMonitor.start(noiseLowPower)
        }
        if (adaptiveActuator.hasAnyLocationPermission()) {
            adaptiveActuator.updateGpsMode(currentGpsMode)
        }
    }

    fun stopMonitorsIfIdle() {
        if (!initialized) return
        if (uiListener != null || ContextForegroundService.isRunning) return
        powerMonitor.stop()
        connectivityMonitor.stop()
        motionMonitor.stop()
        noiseMonitor.stop()
        adaptiveActuator.stopLocation()
    }

    fun updateAdaptiveConfig(
        nextLowPowerSensors: Boolean,
        nextNoiseLowPower: Boolean,
        nextGpsMode: String,
        nextTickerMs: Long,
    ): Boolean {
        val changed = nextLowPowerSensors != lowPowerSensors ||
            nextNoiseLowPower != noiseLowPower ||
            nextGpsMode != currentGpsMode ||
            nextTickerMs != tickerIntervalMs

        lowPowerSensors = nextLowPowerSensors
        noiseLowPower = nextNoiseLowPower
        currentGpsMode = nextGpsMode
        tickerIntervalMs = nextTickerMs

        if (initialized) {
            motionMonitor.setSamplingDelay(nextLowPowerSensors)
            noiseMonitor.setLowPowerMode(nextNoiseLowPower)
            adaptiveActuator.updateGpsMode(nextGpsMode)
        }
        return changed
    }

    fun hasNotificationPermission(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    fun isBackgroundEnabled(context: Context): Boolean {
        return context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_BG_ENABLED, true)
    }

    fun setBackgroundEnabled(context: Context, enabled: Boolean) {
        val appCtx = context.applicationContext
        appCtx
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_BG_ENABLED, enabled)
            .apply()
        lastWidgetPushMs = System.currentTimeMillis()
        widgetExecutor.execute { ContextWidgetProvider.updateAllWidgets(appCtx) }
    }

    fun saveSosConfig(
        context: Context,
        phone: String,
        ntfyTopic: String,
        webhookUrl: String,
        autoSosEnabled: Boolean,
        modeLabel: String,
    ) {
        val appCtx = context.applicationContext
        appCtx
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_PHONE, phone.trim())
            .putString(KEY_NTFY_TOPIC, ntfyTopic.trim().lowercase())
            .putString(KEY_WEBHOOK_URL, webhookUrl.trim())
            .putBoolean(KEY_AUTO_SOS, autoSosEnabled)
            .putString(KEY_MODE_LABEL, modeLabel.trim())
            .apply()
        lastWidgetPushMs = System.currentTimeMillis()
        widgetExecutor.execute { ContextWidgetProvider.updateAllWidgets(appCtx) }
    }

    fun loadSosConfig(context: Context): BackgroundSosConfig {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return BackgroundSosConfig(
            bgEnabled = prefs.getBoolean(KEY_BG_ENABLED, true),
            phone = prefs.getString(KEY_PHONE, "") ?: "",
            ntfyTopic = prefs.getString(KEY_NTFY_TOPIC, "") ?: "",
            webhookUrl = prefs.getString(KEY_WEBHOOK_URL, "") ?: "",
            autoSosEnabled = prefs.getBoolean(KEY_AUTO_SOS, true),
            modeLabel = prefs.getString(KEY_MODE_LABEL, "Balanced") ?: "Balanced",
        )
    }
}
