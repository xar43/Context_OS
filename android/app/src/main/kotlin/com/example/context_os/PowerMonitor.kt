package com.example.context_os

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
// Math helpers: negative current ko positive banane (abs) aur decimal round karne ke liye
import kotlin.math.abs
import kotlin.math.round

data class PowerSnapshot(
    val batteryPercent: Int = 100,
    val isCharging: Boolean = false,
    val currentMa: Double = 0.0,
    val temperatureC: Double = 0.0,
    val timestampMs: Long = System.currentTimeMillis(),
)

class PowerMonitor(
    context: Context,
    private val onUpdate: (PowerSnapshot) -> Unit,
) {
    private val appContext: Context = context.applicationContext

    private val batteryManager: BatteryManager by lazy {
        appContext.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
    }

    @Volatile
    private var isStarted: Boolean = false

    @Volatile
    private var latestPower: PowerSnapshot = PowerSnapshot()
    // Thread-safety lock aur O(1) moving-average ke liye 5-slot fixed circular buffer
    // (har baar nayi List banaye bina pichhli 5 mA readings ka average store karta hai)
    private val currentLock = Any()
    private val currentSamples = DoubleArray(5)
    private var sampleIndex = 0
    private var sampleCount = 0
    private var sampleSum = 0.0

    // Android OS jab battery change bhejega toh yeh receiver us event ko catch karega
    private val batteryReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            if (intent?.action != Intent.ACTION_BATTERY_CHANGED) return
            // OS se naya battery packet milte hi usse parse karke snapshot emit karo
            parseBatteryIntent(intent)
        }
    }

    @Synchronized
    fun start() {
        if (isStarted) return

        val filter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
        val stickyIntent: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            appContext.registerReceiver(batteryReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            appContext.registerReceiver(batteryReceiver, filter)
        }

        isStarted = true
        if (stickyIntent != null) {
            // App start hote hi sticky broadcast se turant initial battery state read karo
            parseBatteryIntent(stickyIntent)
        }
    }
    
    @Synchronized
    fun stop() {
        if (!isStarted) return
        try {
            appContext.unregisterReceiver(batteryReceiver)
        } catch (_: IllegalArgumentException) {
            // Receiver already unregistered by OS; safely ignore.
        } finally {
            isStarted = false
        }
    }


    // Hardware se live battery current (mA) padh kar smooth O(1) moving average return karta hai
    fun sampleCurrentMa(): Double {
        // Android BatteryManager se abhi ka current microamperes (uA) me read karo
        val rawMicroAmps = batteryManager.getLongProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW)

        // Check karo ki sensor valid hai ya OS ne "unsupported" sentinel value bheji hai
        val isInvalidSentinel =
            rawMicroAmps == Long.MIN_VALUE || rawMicroAmps == Int.MIN_VALUE.toLong()
        val ma = if (isInvalidSentinel) -1.0 else abs(rawMicroAmps) / 1000.0

        // Ek time par sirf ek thread buffer ko touch kare taaki race condition na ho
        synchronized(currentLock) {
            // Invalid reading ya unrealistic spike (>25A) par buffer kharab kiye bina purana average do
            if (isInvalidSentinel || ma > 25000.0) {
                return if (sampleCount > 0) round((sampleSum / sampleCount) * 10.0) / 10.0 else 0.0
            }

            // Agar 5-slot buffer full hai toh sabse purani value sum se ghatao, warna count badhao
            if (sampleCount == currentSamples.size) {
                sampleSum -= currentSamples[sampleIndex]
            } else {
                sampleCount++
            }

            // Nayi mA value store karo aur circular pointer gol ghumao (0 -> 1 -> 2 -> 3 -> 4 -> 0)
            currentSamples[sampleIndex] = ma
            sampleSum += ma
            sampleIndex = (sampleIndex + 1) % currentSamples.size

            // 1 decimal place tak clean moving average return karo (e.g., 342.6 mA)
            return round((sampleSum / sampleCount) * 10.0) / 10.0
        }
    }

    // OS ke Intent packet se battery %, charging, temperature aur live mA nikal kar UI/Engine ko bhejta hai
    private fun parseBatteryIntent(intent: Intent) {
        // Battery level aur max scale nikal kar exact 0..100% calculate karo (fallback ke sath)
        val level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
        val percent = if (level >= 0 && scale > 0) {
            ((level * 100) / scale).coerceIn(0, 100)
        } else {
            latestPower.batteryPercent
        }

        // Charging check: status CHARGING/FULL ho ya koi USB/AC/Wireless charger laga ho (plugged > 0)
        val status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, BatteryManager.BATTERY_STATUS_UNKNOWN)
        val plugged = intent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0)
        val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            status == BatteryManager.BATTERY_STATUS_FULL ||
            plugged > 0

        // Android temperature ko tenths of °C me deta hai (e.g., 345 -> 34.5 °C)
        val rawTempTenths = intent.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
        val tempC = if (rawTempTenths != Int.MIN_VALUE) {
            rawTempTenths / 10.0
        } else {
            latestPower.temperatureC
        }

        // Moving-average live current (mA) sample karo aur naya immutable snapshot save + emit karo
        val snapshot = PowerSnapshot(
            batteryPercent = percent,
            isCharging = charging,
            currentMa = sampleCurrentMa(),
            temperatureC = tempC,
            timestampMs = System.currentTimeMillis(),
        )
        latestPower = snapshot
        onUpdate(snapshot)
    }

    // Latest battery snapshot return karta hai; active hone par fresh live mA bhi refresh karta hai
    fun latestSnapshot(refreshCurrent: Boolean = true): PowerSnapshot {
        // Pehle volatile reference ek local variable me lo taaki immutable data consistent rahe
        val current = latestPower

        // Agar refresh off hai ya monitor band hai toh hardware jagaye bina cached data return karo
        if (!refreshCurrent || !isStarted) return current

        // Slow broadcast ke beech Benchmark Lab ke liye sirf live mA aur timestamp update karo
        val refreshed = current.copy(
            currentMa = sampleCurrentMa(),
            timestampMs = System.currentTimeMillis(),
        )
        latestPower = refreshed
        return refreshed
    }
}
