package com.example.context_os

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.sin

// Renders lightweight monochrome Canvas mini-UIs (Power arc, Acoustic dot-orb, Motion radial dial)
// sized safely (~45KB each) for Android RemoteViews home screen widgets.
object WidgetGaugeRenderer {

    private const val SIZE = 108
    private const val CENTER = SIZE / 2f

    private val colorBone = Color.parseColor("#F4F4F0")
    private val colorSage = Color.parseColor("#98B899")
    private val colorOchre = Color.parseColor("#C98A4B")
    private val colorCrimson = Color.parseColor("#C84B4B")
    private val colorTaupe = Color.parseColor("#B5A898")
    private val colorTrack = Color.parseColor("#2B2B32")
    private val colorDisc = Color.parseColor("#131317")
    private val colorDiscRing = Color.parseColor("#25252C")
    private val colorMuted = Color.parseColor("#6E6E77")

    fun renderPowerGauge(batteryPct: Int, isCharging: Boolean): Bitmap {
        val bitmap = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        drawBaseDisc(canvas)

        val clampedPct = batteryPct.coerceIn(0, 100)
        val accent = when {
            isCharging -> colorSage
            clampedPct <= 15 -> colorCrimson
            clampedPct <= 30 -> colorOchre
            else -> colorBone
        }

        val tickPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = colorDiscRing
            strokeWidth = 2f
            strokeCap = Paint.Cap.ROUND
        }
        for (i in 0 until 12) {
            val rad = (i * 30.0) * PI / 180.0
            val sx = CENTER + cos(rad).toFloat() * 44f
            val sy = CENTER + sin(rad).toFloat() * 44f
            val ex = CENTER + cos(rad).toFloat() * 48f
            val ey = CENTER + sin(rad).toFloat() * 48f
            canvas.drawLine(sx, sy, ex, ey, tickPaint)
        }

        val arcBounds = RectF(20f, 20f, SIZE - 20f, SIZE - 20f)
        val trackPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 7.5f
            color = colorTrack
        }
        canvas.drawOval(arcBounds, trackPaint)

        val sweep = (clampedPct / 100f) * 360f
        if (sweep > 0.5f) {
            val arcPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 7.5f
                strokeCap = Paint.Cap.ROUND
                color = accent
            }
            canvas.drawArc(arcBounds, -90f, sweep, false, arcPaint)
        }

        if (isCharging) {
            val boltPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = colorSage
            }
            val bolt = Path().apply {
                moveTo(CENTER + 2f, CENTER - 14f)
                lineTo(CENTER - 9f, CENTER + 2f)
                lineTo(CENTER - 1f, CENTER + 2f)
                lineTo(CENTER - 3f, CENTER + 14f)
                lineTo(CENTER + 9f, CENTER - 2f)
                lineTo(CENTER + 1f, CENTER - 2f)
                close()
            }
            canvas.drawPath(bolt, boltPaint)
        } else {
            // Minimal battery cell silhouette in center
            val outlinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 2.2f
                color = accent
            }
            val body = RectF(CENTER - 8f, CENTER - 11f, CENTER + 8f, CENTER + 13f)
            canvas.drawRoundRect(body, 2.5f, 2.5f, outlinePaint)

            val capPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = accent
            }
            canvas.drawRoundRect(
                RectF(CENTER - 3.5f, CENTER - 14f, CENTER + 3.5f, CENTER - 11f),
                1f,
                1f,
                capPaint,
            )

            val fillTop = (CENTER + 10.5f) - (19f * (clampedPct / 100f))
            canvas.drawRoundRect(
                RectF(CENTER - 5f, fillTop, CENTER + 5f, CENTER + 10.5f),
                1.2f,
                1.2f,
                capPaint,
            )
        }

        return bitmap
    }

    fun renderAcousticOrb(
        decibels: Double,
        peakDecibels: Double,
        hasPermission: Boolean,
        isLive: Boolean,
    ): Bitmap {
        val bitmap = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        drawBaseDisc(canvas)

        val effectiveDb = if (hasPermission) max(decibels, peakDecibels * 0.85) else 25.0
        val energy = if (!hasPermission) {
            0.05f
        } else {
            dbToEnergy(effectiveDb).let { if (isLive) it else max(0.08f, it * 0.65f) }
        }

        val accent = when {
            !hasPermission -> colorMuted
            peakDecibels >= 85.0 || decibels >= 85.0 -> colorCrimson
            decibels >= 65.0 -> colorOchre
            isLive -> colorBone
            else -> colorTaupe
        }

        val haloRadius = 33f + (energy * 12f)
        val haloPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2f
            color = withAlpha(
                if (!hasPermission) colorMuted else if (energy > 0.55f) accent else colorSage,
                (55 + (energy * 145)).roundToInt().coerceIn(40, 220),
            )
        }
        canvas.drawCircle(CENTER, CENTER, haloRadius, haloPaint)

        // Concentric dotted particle sphere (matching AcousticOrbScreen)
        val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
        }
        val expand = 1f + (energy * 0.25f)

        // Core center particle
        dotPaint.color = withAlpha(accent, if (hasPermission) 245 else 130)
        canvas.drawCircle(CENTER, CENTER, 2.8f + (energy * 1.4f), dotPaint)

        val rings = listOf(
            Pair(9.5f * expand, 6),
            Pair(18.5f * expand, 12),
            Pair(27.5f * expand, 18),
        )
        for ((ringIndex, spec) in rings.withIndex()) {
            val radius = spec.first
            val count = spec.second
            val baseAlpha = when (ringIndex) {
                0 -> 230
                1 -> 195
                else -> 145
            }
            for (i in 0 until count) {
                val angle = (i.toDouble() / count.toDouble()) * (2.0 * PI) + (ringIndex * 0.28)
                val x = CENTER + cos(angle).toFloat() * radius
                // Subtle foreshortening for 3D spherical feel
                val y = CENTER + sin(angle).toFloat() * radius * 0.94f
                val depthBoost = (0.72f + 0.28f * sin(angle - PI / 3).toFloat().coerceIn(-1f, 1f))
                val alpha = ((baseAlpha * (if (hasPermission) 1f else 0.45f)) * depthBoost)
                    .roundToInt()
                    .coerceIn(55, 255)
                val dotRadius = (2.1f - ringIndex * 0.25f + energy * 0.9f) *
                    (0.85f + 0.15f * depthBoost)
                dotPaint.color = withAlpha(accent, alpha)
                canvas.drawCircle(x, y, dotRadius, dotPaint)
            }
        }

        return bitmap
    }

    fun renderMotionDial(
        magnitudeMs2: Double,
        peakWindowMs2: Double,
        isLive: Boolean,
    ): Bitmap {
        val bitmap = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        drawBaseDisc(canvas)

        val combined = max(magnitudeMs2, peakWindowMs2 * 0.82)
        val energy = forceToEnergy(combined).let { if (isLive) it else max(0.06f, it * 0.65f) }

        val accent = when {
            peakWindowMs2 >= 22.0 || magnitudeMs2 >= 22.0 -> colorCrimson
            combined >= 7.5 -> colorOchre
            combined >= 2.0 -> colorBone
            isLive -> colorSage
            else -> colorMuted
        }

        // 24 radial spokes around the dial (matching MotionMonitorScreen)
        val totalSpokes = 24
        val activeSpokes = (energy * totalSpokes).roundToInt().coerceIn(if (isLive) 2 else 1, totalSpokes)
        val spokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            strokeCap = Paint.Cap.ROUND
        }

        for (i in 0 until totalSpokes) {
            val angleDeg = -90.0 + (i * (360.0 / totalSpokes))
            val rad = angleDeg * PI / 180.0
            val active = i < activeSpokes
            val innerR = if (active) 25f else 28f
            val outerR = if (active) 41f + (energy * 6f) else 36f
            spokePaint.color = if (active) accent else colorTrack
            spokePaint.strokeWidth = if (active) 2.7f else 2.0f
            val sx = CENTER + cos(rad).toFloat() * innerR
            val sy = CENTER + sin(rad).toFloat() * innerR
            val ex = CENTER + cos(rad).toFloat() * outerR
            val ey = CENTER + sin(rad).toFloat() * outerR
            canvas.drawLine(sx, sy, ex, ey, spokePaint)
        }

        // Inner stability ring
        val innerRingPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2.0f
            color = withAlpha(accent, if (isLive) 150 else 80)
        }
        canvas.drawCircle(CENTER, CENTER, 18.5f, innerRingPaint)

        // Core inertia mass dot
        val corePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = accent
        }
        canvas.drawCircle(CENTER, CENTER, 4.5f + (energy * 4.5f), corePaint)

        return bitmap
    }

    private fun drawBaseDisc(canvas: Canvas) {
        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = colorDisc
        }
        canvas.drawCircle(CENTER, CENTER, CENTER - 2f, fillPaint)

        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1.4f
            color = colorDiscRing
        }
        canvas.drawCircle(CENTER, CENTER, CENTER - 2.5f, borderPaint)
    }

    private fun dbToEnergy(db: Double): Float {
        if (db <= 38.0) {
            return (((db - 25.0) / 13.0).coerceIn(0.0, 1.0) * 0.10).toFloat()
        }
        if (db <= 62.0) {
            return (0.10 + ((db - 38.0) / 24.0) * 0.28).toFloat()
        }
        if (db <= 75.0) {
            return (0.38 + ((db - 62.0) / 13.0) * 0.30).toFloat()
        }
        if (db <= 85.0) {
            return (0.68 + ((db - 75.0) / 10.0) * 0.18).toFloat()
        }
        return (0.86 + ((db - 85.0) / 15.0) * 0.14).coerceIn(0.86, 1.0).toFloat()
    }

    private fun forceToEnergy(force: Double): Float {
        if (force <= 0.6) {
            return ((force / 0.6).coerceIn(0.0, 1.0) * 0.08).toFloat()
        }
        if (force <= 6.0) {
            return (0.08 + ((force - 0.6) / 5.4) * 0.28).toFloat()
        }
        if (force <= 12.5) {
            return (0.36 + ((force - 6.0) / 6.5) * 0.26).toFloat()
        }
        if (force <= 26.0) {
            return (0.62 + ((force - 12.5) / 13.5) * 0.26).toFloat()
        }
        return (0.88 + ((force - 26.0) / 10.0) * 0.12).coerceIn(0.88, 1.0).toFloat()
    }

    private fun withAlpha(color: Int, alpha: Int): Int {
        return Color.argb(
            alpha.coerceIn(0, 255),
            Color.red(color),
            Color.green(color),
            Color.blue(color),
        )
    }
}
