package com.example.context_os

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.widget.RemoteViews
import java.util.Locale
import kotlin.math.max
import kotlin.math.roundToInt

// Home Screen Widget showing live Power Ring, Acoustic Dot-Orb, and Motion Radial Dial UIs
// alongside active policy mode, 24/7 Guard toggle, Refresh trigger, and 1-tap SOS button.
class ContextWidgetProvider : AppWidgetProvider() {

    companion object {
        const val ACTION_STOP_GUARD = "com.example.context_os.ACTION_WIDGET_STOP_GUARD"
        private const val ACTION_WIDGET_REFRESH = "com.example.context_os.ACTION_WIDGET_REFRESH"
        private const val ACTION_WIDGET_OPEN = "com.example.context_os.ACTION_WIDGET_OPEN"
        private const val ACTION_WIDGET_ACOUSTIC = "com.example.context_os.ACTION_WIDGET_ACOUSTIC"
        private const val ACTION_WIDGET_MOTION = "com.example.context_os.ACTION_WIDGET_MOTION"
        private const val ACTION_WIDGET_SOS = "com.example.context_os.ACTION_WIDGET_SOS"
        private const val ACTION_WIDGET_ENABLE_GUARD = "com.example.context_os.ACTION_WIDGET_ENABLE_GUARD"

        private val colorBone = Color.parseColor("#F4F4F0")
        private val colorSage = Color.parseColor("#98B899")
        private val colorOchre = Color.parseColor("#C98A4B")
        private val colorCrimson = Color.parseColor("#C84B4B")
        private val colorMuted = Color.parseColor("#8E8E95")

        fun hasInstalledWidgets(context: Context): Boolean {
            val appCtx = context.applicationContext
            val manager = AppWidgetManager.getInstance(appCtx) ?: return false
            val ids = manager.getAppWidgetIds(
                ComponentName(appCtx, ContextWidgetProvider::class.java),
            )
            return ids != null && ids.isNotEmpty()
        }

        fun requestPinWidget(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
            val appCtx = context.applicationContext
            val manager = appCtx.getSystemService(AppWidgetManager::class.java) ?: return false
            if (!manager.isRequestPinAppWidgetSupported) return false
            val provider = ComponentName(appCtx, ContextWidgetProvider::class.java)
            return try {
                manager.requestPinAppWidget(provider, null, null)
            } catch (_: Exception) {
                false
            }
        }

        fun updateAllWidgets(context: Context) {
            val appCtx = context.applicationContext
            val manager = AppWidgetManager.getInstance(appCtx) ?: return
            val ids = manager.getAppWidgetIds(
                ComponentName(appCtx, ContextWidgetProvider::class.java),
            )
            if (ids == null || ids.isEmpty()) return

            val cfg = ContextSensorRuntime.loadSosConfig(appCtx)
            val guardOn = ContextSensorRuntime.isBackgroundEnabled(appCtx)
            val telemetry = ContextSensorRuntime.readWidgetTelemetry(appCtx)

            val modeLabel = cfg.modeLabel.ifEmpty { "Balanced" }
            val modeColor = when {
                modeLabel.contains("Eco", ignoreCase = true) -> colorSage
                modeLabel.contains("Weak", ignoreCase = true) -> colorOchre
                modeLabel.contains("Motion", ignoreCase = true) -> colorCrimson
                modeLabel.contains("Emergency", ignoreCase = true) -> colorCrimson
                else -> colorBone
            }

            val isAnySensorLive = telemetry.isMotionLive || telemetry.isNoiseActive
            val liveLabel = when {
                isAnySensorLive -> "LIVE"
                guardOn -> "GUARD ON"
                else -> "STANDBY"
            }
            val headerLine = "· $liveLabel · ${telemetry.networkLabel}"
            val headerColor = if (isAnySensorLive || guardOn) colorSage else colorMuted

            // Render crisp monochrome Canvas mini-UIs once and share across installed widget IDs
            val powerBitmap = WidgetGaugeRenderer.renderPowerGauge(
                batteryPct = telemetry.batteryPercent,
                isCharging = telemetry.isCharging,
            )
            val acousticBitmap = WidgetGaugeRenderer.renderAcousticOrb(
                decibels = telemetry.noiseDb,
                peakDecibels = telemetry.peakNoiseDb,
                hasPermission = telemetry.hasAudioPermission,
                isLive = telemetry.isNoiseActive,
            )
            val motionBitmap = WidgetGaugeRenderer.renderMotionDial(
                magnitudeMs2 = telemetry.motionMs2,
                peakWindowMs2 = telemetry.peakMotionMs2,
                isLive = telemetry.isMotionLive,
            )

            // Format Power telemetry text
            val powerValText = "${telemetry.batteryPercent}%"
            val powerSubText = when {
                telemetry.isCharging -> "Charging"
                telemetry.currentMa >= 1.0 -> "${telemetry.currentMa.roundToInt()} mA"
                telemetry.temperatureC > 0.5 -> "${telemetry.temperatureC.roundToInt()}°C"
                else -> "Battery"
            }
            val powerSubColor = when {
                telemetry.isCharging -> colorSage
                telemetry.batteryPercent <= 15 -> colorCrimson
                telemetry.batteryPercent <= 30 -> colorOchre
                else -> colorMuted
            }

            // Format Acoustic telemetry text
            val acousticValText = when {
                !telemetry.hasAudioPermission -> "Mic Off"
                !telemetry.isNoiseActive && telemetry.noiseDb <= 0.1 -> "Standby"
                else -> "${telemetry.noiseDb.roundToInt()} dB"
            }
            val acousticSubText = when {
                !telemetry.hasAudioPermission -> "Allow Mic"
                !telemetry.isNoiseActive -> "Tap Orb"
                telemetry.peakNoiseDb >= 85.0 || telemetry.noiseDb >= 85.0 -> "SCREAM!"
                telemetry.noiseDb >= 65.0 -> "Loud · ${telemetry.peakNoiseDb.roundToInt()}"
                else -> "Quiet · ${telemetry.peakNoiseDb.roundToInt()}"
            }
            val acousticSubColor = when {
                !telemetry.hasAudioPermission -> colorOchre
                !telemetry.isNoiseActive -> colorMuted
                telemetry.peakNoiseDb >= 85.0 || telemetry.noiseDb >= 85.0 -> colorCrimson
                telemetry.noiseDb >= 65.0 -> colorOchre
                else -> colorSage
            }

            // Format Motion telemetry text
            val motionValText = if (!telemetry.isMotionLive && telemetry.motionMs2 <= 0.01) {
                "Standby"
            } else {
                String.format(Locale.US, "%.1f m/s²", telemetry.motionMs2)
            }
            val combinedMotion = max(telemetry.motionMs2, telemetry.peakMotionMs2)
            val motionSubText = when {
                !telemetry.isMotionLive -> "Tap Dial"
                telemetry.peakMotionMs2 >= 22.0 -> "IMPACT!"
                combinedMotion >= 7.5 -> String.format(Locale.US, "Move %.0f", telemetry.peakMotionMs2)
                else -> String.format(Locale.US, "Still · %.1f", telemetry.peakMotionMs2)
            }
            val motionSubColor = when {
                !telemetry.isMotionLive -> colorMuted
                telemetry.peakMotionMs2 >= 22.0 -> colorCrimson
                combinedMotion >= 7.5 -> colorOchre
                else -> colorSage
            }

            val guardBtnText = "Guard: ${if (guardOn) "ON" else "OFF"} · ${
                if (cfg.phone.isNotEmpty()) "Ready" else "Setup"
            }"

            for (appWidgetId in ids) {
                val views = RemoteViews(appCtx.packageName, R.layout.context_os_widget)

                views.setTextViewText(R.id.widget_mode_badge, modeLabel)
                views.setTextColor(R.id.widget_mode_badge, modeColor)
                views.setTextViewText(R.id.widget_status_line, headerLine)
                views.setTextColor(R.id.widget_status_line, headerColor)

                // 1) Power UI tile
                views.setImageViewBitmap(R.id.widget_power_img, powerBitmap)
                views.setTextViewText(R.id.widget_power_value, powerValText)
                views.setTextViewText(R.id.widget_power_sub, powerSubText)
                views.setTextColor(R.id.widget_power_sub, powerSubColor)

                // 2) Acoustic UI tile
                views.setImageViewBitmap(R.id.widget_acoustic_img, acousticBitmap)
                views.setTextViewText(R.id.widget_acoustic_value, acousticValText)
                views.setTextViewText(R.id.widget_acoustic_sub, acousticSubText)
                views.setTextColor(R.id.widget_acoustic_sub, acousticSubColor)

                // 3) Motion UI tile
                views.setImageViewBitmap(R.id.widget_motion_img, motionBitmap)
                views.setTextViewText(R.id.widget_motion_value, motionValText)
                views.setTextViewText(R.id.widget_motion_sub, motionSubText)
                views.setTextColor(R.id.widget_motion_sub, motionSubColor)

                views.setTextViewText(R.id.widget_guard_btn, guardBtnText)
                views.setTextColor(R.id.widget_guard_btn, if (guardOn) colorSage else colorBone)

                // Click targets
                val openPending = activityPendingIntent(appCtx, 101, ACTION_WIDGET_OPEN, null)
                views.setOnClickPendingIntent(R.id.widget_root, openPending)
                views.setOnClickPendingIntent(R.id.widget_tile_power, openPending)

                val acousticPending = activityPendingIntent(
                    appCtx,
                    105,
                    ACTION_WIDGET_ACOUSTIC,
                    "open_acoustic",
                )
                views.setOnClickPendingIntent(R.id.widget_tile_acoustic, acousticPending)

                val motionPending = activityPendingIntent(
                    appCtx,
                    106,
                    ACTION_WIDGET_MOTION,
                    "open_motion",
                )
                views.setOnClickPendingIntent(R.id.widget_tile_motion, motionPending)

                val sosPending = activityPendingIntent(
                    appCtx,
                    102,
                    ACTION_WIDGET_SOS,
                    "trigger_sos",
                )
                views.setOnClickPendingIntent(R.id.widget_sos_btn, sosPending)

                val refreshIntent = Intent(appCtx, ContextWidgetProvider::class.java).apply {
                    action = ACTION_WIDGET_REFRESH
                }
                val refreshPending = PendingIntent.getBroadcast(
                    appCtx,
                    107,
                    refreshIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
                views.setOnClickPendingIntent(R.id.widget_refresh_btn, refreshPending)

                val guardPending = if (guardOn) {
                    val stopIntent = Intent(appCtx, ContextWidgetProvider::class.java).apply {
                        action = ACTION_STOP_GUARD
                    }
                    PendingIntent.getBroadcast(
                        appCtx,
                        103,
                        stopIntent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                    )
                } else {
                    activityPendingIntent(appCtx, 104, ACTION_WIDGET_ENABLE_GUARD, "enable_guard")
                }
                views.setOnClickPendingIntent(R.id.widget_guard_btn, guardPending)

                manager.updateAppWidget(appWidgetId, views)
            }
        }

        private fun activityPendingIntent(
            appCtx: Context,
            requestCode: Int,
            actionName: String,
            widgetAction: String?,
        ): PendingIntent {
            val intent = Intent(appCtx, MainActivity::class.java).apply {
                action = actionName
                if (widgetAction != null) {
                    putExtra("widget_action", widgetAction)
                }
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            return PendingIntent.getActivity(
                appCtx,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        updateAllWidgets(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_STOP_GUARD -> {
                ContextForegroundService.stop(context)
                updateAllWidgets(context)
            }
            ACTION_WIDGET_REFRESH -> {
                updateAllWidgets(context)
            }
        }
    }
}
