package com.example.context_os

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
// 3D magnitude (sqrt), peak max, aur decimal rounding ke liye Kotlin math helpers
import kotlin.math.max
import kotlin.math.round
import kotlin.math.sqrt

// Motion sensor ka saara live data ek immutable packet me store karta hai
data class MotionSnapshot(
    val magnitudeMs2: Double = 0.0,                 // Abhi ki gravity-free acceleration (m/s^2)
    val peakWindowMs2: Double = 0.0,                // Recent sliding window ki highest peak (shake/walk ke liye)
    val sensorType: String = "unavailable",         // "linear_acceleration", "accelerometer_fallback", ya "unavailable"
    val samplingMode: String = "ui",                // "ui" (fast) ya "normal" (eco power-saving)
    val eventCount: Long = 0L,                      // Total hardware wakeups/events (Benchmark Lab ke liye)
    val timestampMs: Long = System.currentTimeMillis(),
)

class MotionMonitor(
    context: Context,
    private val onUpdate: (MotionSnapshot) -> Unit,
) {
    // Activity leak se bachne ke liye poore app ka applicationContext cache karte hain
    private val appContext: Context = context.applicationContext

    // SensorManager service ko sirf pehli zaroorat par lazily load karte hain
    private val sensorManager: SensorManager by lazy {
        appContext.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    }

    // Best hardware sensor chuno: pehle gravity-free Linear Acceleration, warna Accelerometer fallback
    private val activeSensor: Sensor? by lazy {
        sensorManager.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
            ?: sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    }

    // Check karta hai ki device par fallback raw Accelerometer chal raha hai ya nahi
    private val isFallbackAccelerometer: Boolean by lazy {
        activeSensor?.type == Sensor.TYPE_ACCELEROMETER
    }

    // Thread-safe state flags aur current sampling rate store karne ke liye variables
    @Volatile
    private var isStarted: Boolean = false

    @Volatile
    private var currentDelay: Int = SensorManager.SENSOR_DELAY_UI

    @Volatile
    private var latestMotion: MotionSnapshot = MotionSnapshot()

    // Sensor math aur peak-window state ko thread-safe rakhne ke liye dedicated lock & arrays
    private val motionLock = Any()
    private val gravity = FloatArray(3)
    private var gravitySeeded = false

    // Two-bucket O(1) sliding peak window (bina loop/array banaye 1s-2s ki max peak track karta hai)
    private var bucketStartMs = System.currentTimeMillis()
    private var currentBucketMax = 0.0
    private var prevBucketMax = 0.0

    // Real hardware wakeups count (Benchmark Lab) aur UI emission throttle timer
    private var totalEvents = 0L
    private var lastEmitMs = 0L

    // Hardware se motion events receive karne wala callback object
    private val sensorListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent?) {
            if (event != null) {
                // Hardware sensor reading aate hi gravity filter + peak window process karo
                handleSensorEvent(event)
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
            // Sensor accuracy updates abhi ignore karte hain
        }
    }

    // Motion sensor listener ko chosen speed (UI fast ya Normal eco) par start karta hai
    @Synchronized
    fun start(useLowPower: Boolean = false) {
        if (isStarted) return

        // Agar device me koi bhi motion sensor nahi hai toh crash ke bina unavailable emit karo
        val sensor = activeSensor
        if (sensor == null) {
            latestMotion = MotionSnapshot(
                sensorType = "unavailable",
                timestampMs = System.currentTimeMillis(),
            )
            onUpdate(latestMotion)
            return
        }

        // Eco mode me SENSOR_DELAY_NORMAL (~200ms) aur active mode me SENSOR_DELAY_UI (~16ms) set karo
        currentDelay = if (useLowPower) {
            SensorManager.SENSOR_DELAY_NORMAL
        } else {
            SensorManager.SENSOR_DELAY_UI
        }

        val registered = sensorManager.registerListener(sensorListener, sensor, currentDelay)
        isStarted = registered

        // Initial sensor type aur mode ke sath ek starting snapshot emit karo
        val typeLabel = if (isFallbackAccelerometer) "accelerometer_fallback" else "linear_acceleration"
        val modeLabel = if (useLowPower) "normal" else "ui"
        latestMotion = MotionSnapshot(
            sensorType = if (registered) typeLabel else "unavailable",
            samplingMode = modeLabel,
            timestampMs = System.currentTimeMillis(),
        )
        onUpdate(latestMotion)
    }

        // Motion sensor listener ko band karta hai taaki sensor hardware chip sleep mode me ja sake
    @Synchronized
    fun stop() {
        // Agar sensor pehle se band hai toh extra HAL/OS call kiye bina wahin se return karo
        if (!isStarted) return

        // Hardware listener release karo; finally ensure karta hai ki flag hamesha false reset ho
        try {
            sensorManager.unregisterListener(sensorListener)
        } finally {
            isStarted = false
        }
    }

        // Dart policy engine ke feedback par sensor ki speed live switch karta hai (UI fast <-> Eco normal)
    @Synchronized
    fun setSamplingDelay(useLowPower: Boolean) {
        val targetDelay = if (useLowPower) {
            SensorManager.SENSOR_DELAY_NORMAL
        } else {
            SensorManager.SENSOR_DELAY_UI
        }

        // Agar sensor pehle se isi speed par chal raha hai toh faltu unregister/register mat karo
        if (targetDelay == currentDelay) return
        currentDelay = targetDelay

        // Agar monitor abhi band hai toh sirf delay yaad rakho, hardware sensor ko mat jagao
        val sensor = activeSensor
        if (!isStarted || sensor == null) return

        // Purani speed wala listener hata kar nayi adaptive speed par re-register karo
        sensorManager.unregisterListener(sensorListener)
        isStarted = sensorManager.registerListener(sensorListener, sensor, targetDelay)

        // UI aur Benchmark Lab ko turant batane ke liye updated samplingMode emit karo
        val modeLabel = if (useLowPower) "normal" else "ui"
        val updated = latestMotion.copy(
            samplingMode = modeLabel,
            timestampMs = System.currentTimeMillis(),
        )
        latestMotion = updated
        onUpdate(updated)

    }

        // Sensor reading se gravity hatakar magnitude aur O(1) sliding peak window calculate karta hai
    private fun handleSensorEvent(event: SensorEvent) {
        if (!isStarted || event.values.size < 3) return

        val now = System.currentTimeMillis()
        var snapshotToEmit: MotionSnapshot? = null

        synchronized(motionLock) {
            if (!isStarted) return

            // Raw X, Y, Z lo; agar fallback Accelerometer hai toh low-pass filter se gravity hatao
            val rawX = event.values[0]
            val rawY = event.values[1]
            val rawZ = event.values[2]

            val lx: Float
            val ly: Float
            val lz: Float
            if (isFallbackAccelerometer) {
                // Pehli reading par gravity seed karo taaki startup par fake 9.8 m/s^2 spike na aaye
                if (!gravitySeeded) {
                    gravity[0] = rawX
                    gravity[1] = rawY
                    gravity[2] = rawZ
                    gravitySeeded = true
                } else {
                    val alpha = 0.8f
                    gravity[0] = alpha * gravity[0] + (1f - alpha) * rawX
                    gravity[1] = alpha * gravity[1] + (1f - alpha) * rawY
                    gravity[2] = alpha * gravity[2] + (1f - alpha) * rawZ
                }
                lx = rawX - gravity[0]
                ly = rawY - gravity[1]
                lz = rawZ - gravity[2]
            } else {
                lx = rawX
                ly = rawY
                lz = rawZ
            }

            // 3D Euclidean acceleration magnitude nikalo aur 2 decimal places par round karo
            val rawMag = sqrt((lx * lx + ly * ly + lz * lz).toDouble())
            val mag = round(rawMag * 100.0) / 100.0

            // Two-bucket O(1) peak tracker: har 1s par bucket swap karke 1s-2s peak safely hold karta hai
            val elapsed = now - bucketStartMs
            if (elapsed >= 2000L) {
                prevBucketMax = 0.0
                currentBucketMax = 0.0
                bucketStartMs = now
            } else if (elapsed >= 1000L) {
                prevBucketMax = currentBucketMax
                currentBucketMax = 0.0
                bucketStartMs = now
            }
            currentBucketMax = max(currentBucketMax, mag)
            val peak = round(max(prevBucketMax, currentBucketMax) * 100.0) / 100.0

            // Har hardware event gino (Benchmark Lab me real wakeups/min proof ke liye)
            totalEvents++

            // Latest snapshot RAM me update rakho, par stream par sirf 150ms ya violent spike (>=12) par bhejo
            val typeLabel = if (isFallbackAccelerometer) "accelerometer_fallback" else "linear_acceleration"
            val modeLabel = if (currentDelay == SensorManager.SENSOR_DELAY_NORMAL) "normal" else "ui"
            val snapshot = MotionSnapshot(
                magnitudeMs2 = mag,
                peakWindowMs2 = peak,
                sensorType = typeLabel,
                samplingMode = modeLabel,
                eventCount = totalEvents,
                timestampMs = now,
            )
            latestMotion = snapshot

            val isViolentSpike = mag >= 12.0 && (now - lastEmitMs) >= 60L
            if (isViolentSpike || (now - lastEmitMs) >= 150L) {
                lastEmitMs = now
                snapshotToEmit = snapshot
            }
        }

        // Deadlock rokne ke liye external callback hamesha lock ke bahar call karte hain
        snapshotToEmit?.let(onUpdate)
    }
    

        // Latest motion snapshot (magnitude, peak window, sampling mode, total wakeups) lock-free return karta hai
    fun latestSnapshot(): MotionSnapshot {
        // @Volatile read se bina motionLock block kiye turant latest immutable snapshot lo
        val current = latestMotion
        val now = System.currentTimeMillis()

        // Agar 2s se koi sensor event nahi aaya toh purana peak stale na rahe (false SOS rokne ke liye 0.0 reset)
        return if (isStarted && (now - current.timestampMs) >= 2000L && current.peakWindowMs2 > 0.0) {
            current.copy(
                magnitudeMs2 = 0.0,
                peakWindowMs2 = 0.0,
                timestampMs = now,
            )
        } else {
            current
        }
    }
}