package com.example.context_os

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

// Persistent Foreground Service keeping motion, acoustic scream detection, and SOS alert network active even when minimized or closed
class ContextForegroundService : Service() {

    companion object {
        private const val TAG = "ContextOS-FGS"
        private const val CHANNEL_SHIELD = "context_os_shield"
        private const val CHANNEL_SOS = "context_os_sos_alerts"
        private const val SHIELD_NOTIFICATION_ID = 4101
        private const val SOS_NOTIFICATION_ID = 4102

        const val ACTION_START = "com.example.context_os.ACTION_START_SHIELD"
        const val ACTION_REFRESH = "com.example.context_os.ACTION_REFRESH_SHIELD"
        const val ACTION_STOP = "com.example.context_os.ACTION_STOP_SHIELD"
        const val ACTION_CANCEL_SOS = "com.example.context_os.ACTION_CANCEL_HEADLESS_SOS"

        @Volatile
        var isRunning: Boolean = false
            private set

        fun startOrRefresh(context: Context, action: String = ACTION_START) {
            val appCtx = context.applicationContext
            val intent = Intent(appCtx, ContextForegroundService::class.java).apply {
                this.action = action
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    appCtx.startForegroundService(intent)
                } else {
                    appCtx.startService(intent)
                }
            } catch (e: Exception) {
                Log.e(TAG, "Unable to start foreground service: ${e.message}")
            }
        }

        fun updateStatusNotification(context: Context, modeLabel: String) {
            if (!isRunning) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val serviceIntent = Intent(context.applicationContext, ContextForegroundService::class.java).apply {
                action = ACTION_REFRESH
                putExtra("modeLabel", modeLabel)
            }
            try {
                context.applicationContext.startService(serviceIntent)
            } catch (_: Exception) {
                nm.notify(SHIELD_NOTIFICATION_ID, buildStaticShieldNotification(context, modeLabel))
            }
        }

        fun stop(context: Context) {
            val appCtx = context.applicationContext
            ContextSensorRuntime.setBackgroundEnabled(appCtx, false)
            isRunning = false
            appCtx.stopService(Intent(appCtx, ContextForegroundService::class.java))
            ContextSensorRuntime.stopMonitorsIfIdle()
        }

        private fun smallIconRes(context: Context): Int {
            val appIcon = context.applicationInfo.icon
            return if (appIcon != 0) appIcon else android.R.drawable.ic_dialog_info
        }

        private fun buildStaticShieldNotification(context: Context, modeLabel: String): Notification {
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openPending = PendingIntent.getActivity(
                context,
                1,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val stopIntent = Intent(context, ContextForegroundService::class.java).apply {
                action = ACTION_STOP
            }
            val stopPending = PendingIntent.getService(
                context,
                2,
                stopIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_SHIELD)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }

            return builder
                .setSmallIcon(smallIconRes(context))
                .setContentTitle("ContextOS Active · $modeLabel")
                .setContentText("Monitoring impact, scream distress & adaptive policy in background")
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(openPending)
                .addAction(
                    Notification.Action.Builder(
                        null as android.graphics.drawable.Icon?,
                        "Stop",
                        stopPending,
                    ).build(),
                )
                .build()
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()

    private var screamStartMs: Long? = null
    private var lastHeadlessSosMs: Long = 0L
    private var pendingCountdownReason: String? = null
    private var countdownRemaining: Int = 5
    private var activeModeLabel: String = "Balanced"

    private val countdownRunnable = object : Runnable {
        override fun run() {
            val reason = pendingCountdownReason ?: return
            if (ContextSensorRuntime.hasUiListener) {
                cancelHeadlessCountdown()
                return
            }
            if (countdownRemaining <= 1) {
                pendingCountdownReason = null
                cancelNotification(SOS_NOTIFICATION_ID)
                dispatchHeadlessSos(reason)
            } else {
                countdownRemaining--
                ContextSensorRuntime.adaptiveActuator.triggerHaptic("tick")
                postCountdownNotification(reason, countdownRemaining)
                mainHandler.postDelayed(this, 1000L)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureNotificationChannels()
        ContextSensorRuntime.ensureInitialized(applicationContext)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                ContextSensorRuntime.setBackgroundEnabled(applicationContext, false)
                cancelHeadlessCountdown()
                ContextSensorRuntime.detachServiceWatchdog()
                isRunning = false
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                } else {
                    @Suppress("DEPRECATION")
                    stopForeground(true)
                }
                stopSelf()
                return START_NOT_STICKY
            }

            ACTION_CANCEL_SOS -> {
                cancelHeadlessCountdown()
                lastHeadlessSosMs = System.currentTimeMillis()
                return START_STICKY
            }
        }

        val incomingLabel = intent?.getStringExtra("modeLabel")?.trim()
        activeModeLabel = if (!incomingLabel.isNullOrEmpty()) {
            incomingLabel
        } else {
            ContextSensorRuntime.loadSosConfig(applicationContext).modeLabel
        }

        if (!promoteToForeground(activeModeLabel)) {
            isRunning = false
            stopSelf()
            return START_NOT_STICKY
        }

        isRunning = true
        ContextWidgetProvider.updateAllWidgets(applicationContext)
        ContextSensorRuntime.attachServiceWatchdog(applicationContext) { motion, noise ->
            handleHeadlessTelemetry(motion, noise)
        }
        return START_STICKY
    }

    override fun onDestroy() {
        cancelHeadlessCountdown()
        isRunning = false
        ContextSensorRuntime.detachServiceWatchdog()
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun promoteToForeground(modeLabel: String): Boolean {
        val notification = buildStaticShieldNotification(applicationContext, modeLabel)
        val hasAudio = ContextSensorRuntime.noiseMonitor.hasAudioPermission()
        val hasLocation = ContextSensorRuntime.adaptiveActuator.hasAnyLocationPermission()

        return try {
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> {
                    var typeMask = ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                    if (hasAudio) {
                        typeMask = typeMask or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                    }
                    if (hasLocation) {
                        typeMask = typeMask or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
                    }
                    startForeground(SHIELD_NOTIFICATION_ID, notification, typeMask)
                }

                Build.VERSION.SDK_INT >= Build.VERSION_CODES.R -> {
                    var typeMask = 0
                    if (hasAudio) {
                        typeMask = typeMask or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                    }
                    if (hasLocation) {
                        typeMask = typeMask or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
                    }
                    if (typeMask != 0) {
                        startForeground(SHIELD_NOTIFICATION_ID, notification, typeMask)
                    } else {
                        startForeground(SHIELD_NOTIFICATION_ID, notification)
                    }
                }

                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q -> {
                    if (hasLocation) {
                        startForeground(
                            SHIELD_NOTIFICATION_ID,
                            notification,
                            ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
                        )
                    } else {
                        startForeground(SHIELD_NOTIFICATION_ID, notification)
                    }
                }

                else -> startForeground(SHIELD_NOTIFICATION_ID, notification)
            }
            true
        } catch (sec: SecurityException) {
            Log.w(TAG, "FGS security fallback: ${sec.message}")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                try {
                    startForeground(
                        SHIELD_NOTIFICATION_ID,
                        notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                    )
                    true
                } catch (e: Exception) {
                    Log.e(TAG, "FGS specialUse start failed: ${e.message}")
                    false
                }
            } else {
                false
            }
        } catch (e: Exception) {
            Log.e(TAG, "FGS start failed: ${e.message}")
            false
        }
    }

    // Only triggers when MainActivity UI is destroyed/detached; while Flutter UI is open or minimized, Dart handles SOS
    private fun handleHeadlessTelemetry(motion: MotionSnapshot, noise: NoiseSnapshot) {
        if (ContextSensorRuntime.hasUiListener) return
        if (pendingCountdownReason != null) return

        val cfg = ContextSensorRuntime.loadSosConfig(applicationContext)
        if (!cfg.bgEnabled || !cfg.autoSosEnabled) return

        val now = System.currentTimeMillis()
        if (now - lastHeadlessSosMs < 20_000L) return

        if (motion.peakWindowMs2 >= 26.0) {
            startHeadlessCountdown(
                "Severe Impact / Crash / Snatch (${String.format(java.util.Locale.US, "%.1f", motion.peakWindowMs2)} m/s2 >= 26)",
            )
            return
        }

        val loudScream = noise.isActive && (noise.decibels >= 82.5 || noise.peakDecibels >= 85.0)
        if (motion.peakWindowMs2 >= 12.5 && loudScream) {
            startHeadlessCountdown(
                "Violent struggle (${String.format(java.util.Locale.US, "%.1f", motion.peakWindowMs2)} m/s2) + Scream (${noise.peakDecibels.toInt()} dB)",
            )
            return
        }

        if (loudScream) {
            val start = screamStartMs
            if (start == null) {
                screamStartMs = now
            } else if (now - start >= 1500L) {
                screamStartMs = null
                startHeadlessCountdown("Sustained Scream (${noise.decibels.toInt()} dB for 1.5s+)")
            }
        } else {
            screamStartMs = null
        }
    }

    private fun startHeadlessCountdown(reason: String) {
        pendingCountdownReason = reason
        countdownRemaining = 5
        ContextSensorRuntime.adaptiveActuator.triggerHaptic("sos")
        postCountdownNotification(reason, countdownRemaining)
        mainHandler.removeCallbacks(countdownRunnable)
        mainHandler.postDelayed(countdownRunnable, 1000L)
    }

    private fun cancelHeadlessCountdown() {
        pendingCountdownReason = null
        mainHandler.removeCallbacks(countdownRunnable)
        cancelNotification(SOS_NOTIFICATION_ID)
    }

    private fun dispatchHeadlessSos(reason: String) {
        lastHeadlessSosMs = System.currentTimeMillis()
        val cfg = ContextSensorRuntime.loadSosConfig(applicationContext)
        val loc = ContextSensorRuntime.adaptiveActuator.latestLocationSnapshot()
        val mapsUrl = if (loc.latitude != null && loc.longitude != null) {
            "https://maps.google.com/?q=${String.format(java.util.Locale.US, "%.5f", loc.latitude)},${String.format(java.util.Locale.US, "%.5f", loc.longitude)}"
        } else {
            "GPS unavailable"
        }
        val cleanReason = reason.replace("²", "2").take(75)
        val message = "SOS ALERT! $cleanReason. Location: $mapsUrl"

        val pendingChannels = AtomicInteger(0)
        val delivered = AtomicBoolean(false)
        var simNote = "none"

        fun maybeFinishNotification() {
            if (pendingChannels.decrementAndGet() <= 0) {
                val title = if (delivered.get()) {
                    "ContextOS Background SOS Sent"
                } else {
                    "ContextOS Background SOS Alert"
                }
                val body = if (delivered.get()) {
                    "Alert sent automatically ($cleanReason)."
                } else {
                    "Trigger: $cleanReason ($simNote). Tap to open."
                }
                postResultNotification(title, body)
            }
        }

        val hasSimTarget = cfg.phone.isNotEmpty()
        val hasCloudTarget = cfg.ntfyTopic.isNotEmpty() || cfg.webhookUrl.isNotEmpty()
        val total = (if (hasSimTarget) 1 else 0) + (if (hasCloudTarget) 1 else 0)
        if (total == 0) {
            postResultNotification("Background SOS Triggered", reason)
            return
        }
        pendingChannels.set(total)

        if (hasSimTarget) {
            ContextSensorRuntime.adaptiveActuator.sendGuardianSmsAsync(cfg.phone, message) { status ->
                simNote = status
                if (status == "auto_sent") {
                    delivered.set(true)
                }
                maybeFinishNotification()
            }
        }

        if (hasCloudTarget) {
            ioExecutor.execute {
                val cloudSent = postHeadlessCloudAlert(cfg, message, cleanReason, loc)
                if (cloudSent) {
                    delivered.set(true)
                }
                maybeFinishNotification()
            }
        }
    }

    private fun postHeadlessCloudAlert(
        cfg: BackgroundSosConfig,
        message: String,
        reason: String,
        loc: LocationSnapshot,
    ): Boolean {
        val mapsUrl = if (loc.latitude != null && loc.longitude != null) {
            "https://maps.google.com/?q=${String.format(java.util.Locale.US, "%.5f", loc.latitude)},${String.format(java.util.Locale.US, "%.5f", loc.longitude)}"
        } else {
            null
        }

        if (cfg.ntfyTopic.isNotEmpty()) {
            try {
                val payload = JSONObject().apply {
                    put("topic", cfg.ntfyTopic)
                    put("title", "ContextOS SOS Alert")
                    put("message", if (cfg.phone.isNotEmpty()) "$message\nGuardian: ${cfg.phone}" else message)
                    put("priority", 5)
                    put("tags", JSONArray(listOf("rotating_light", "warning")))
                    if (mapsUrl != null) {
                        put("click", mapsUrl)
                        put(
                            "actions",
                            JSONArray().put(
                                JSONObject().apply {
                                    put("action", "view")
                                    put("label", "Open Google Maps")
                                    put("url", mapsUrl)
                                },
                            ),
                        )
                    }
                }
                if (postJson("https://ntfy.sh/", payload.toString())) {
                    return true
                }
            } catch (e: Exception) {
                Log.e(TAG, "Headless ntfy failed: ${e.message}")
            }
        }

        if (cfg.webhookUrl.startsWith("https://") || cfg.webhookUrl.startsWith("http://")) {
            try {
                val payload = JSONObject().apply {
                    put("phone", cfg.phone)
                    put("message", message)
                    put("reason", reason)
                    put("latitude", loc.latitude)
                    put("longitude", loc.longitude)
                    put("mapsUrl", mapsUrl)
                    put("timestampMs", System.currentTimeMillis())
                }
                return postJson(cfg.webhookUrl, payload.toString())
            } catch (e: Exception) {
                Log.e(TAG, "Headless webhook failed: ${e.message}")
            }
        }
        return false
    }

    private fun postJson(targetUrl: String, jsonBody: String): Boolean {
        val conn = (URL(targetUrl).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 8000
            readTimeout = 8000
            doOutput = true
            setRequestProperty("Content-Type", "application/json; charset=utf-8")
        }
        return try {
            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                writer.write(jsonBody)
            }
            conn.responseCode in 200..299
        } finally {
            conn.disconnect()
        }
    }

    private fun ensureNotificationChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val shield = NotificationChannel(
            CHANNEL_SHIELD,
            "ContextOS Background Shield",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Keeps safety and adaptive context sensors active in the background."
            setShowBadge(false)
        }
        val sos = NotificationChannel(
            CHANNEL_SOS,
            "ContextOS Emergency Alerts",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "5s false-alarm cancel countdown and SOS confirmation alerts."
        }
        nm.createNotificationChannel(shield)
        nm.createNotificationChannel(sos)
    }

    private fun postCountdownNotification(reason: String, secondsLeft: Int) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val cancelIntent = Intent(this, ContextForegroundService::class.java).apply {
            action = ACTION_CANCEL_SOS
        }
        val cancelPending = PendingIntent.getService(
            this,
            3,
            cancelIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_SOS)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notif = builder
            .setSmallIcon(smallIconRes(this))
            .setContentTitle("SOS sending in ${secondsLeft}s")
            .setContentText(reason)
            .setOngoing(true)
            .addAction(
                Notification.Action.Builder(
                    null as android.graphics.drawable.Icon?,
                    "Cancel",
                    cancelPending,
                ).build(),
            )
            .build()
        nm.notify(SOS_NOTIFICATION_ID, notif)
    }

    private fun postResultNotification(title: String, body: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            4,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_SOS)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notif = builder
            .setSmallIcon(smallIconRes(this))
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setContentIntent(openPending)
            .build()
        nm.notify(SOS_NOTIFICATION_ID, notif)
    }

    private fun cancelNotification(id: Int) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        nm.cancel(id)
    }
}
