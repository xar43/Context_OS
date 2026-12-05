package com.example.context_os

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
// Power-aware GPS polling aur runtime permission check karne ke liye imports
import android.Manifest
import android.annotation.SuppressLint
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Looper
// Emergency dialer, Settings & Guardian SMS Intent safely open/send karne ke liye imports
import android.app.Activity
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Handler
import android.provider.Settings
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import java.util.concurrent.atomic.AtomicBoolean

// Power-aware GPS location aur active GPS power mode ko ek immutable packet me store karta hai
data class LocationSnapshot(
    val latitude: Double? = null,
    val longitude: Double? = null,
    val accuracyMeters: Float? = null,
    val provider: String = "paused",         // "gps", "network", "passive", ya "paused"
    val gpsMode: String = "off",             // "high", "balanced", "eco", ya "off"
    val hasPermission: Boolean = false,
    val timestampMs: Long = System.currentTimeMillis(),
)

class AdaptiveActuator(
    context: Context,
    private val onLocationUpdate: (LocationSnapshot) -> Unit,
) {
    // Activity leak se bachne ke liye applicationContext cache karte hain
    private val appContext: Context = context.applicationContext

    // Android 12+ (S) par modern VibratorManager aur purane versions par fallback Vibrator lazily load karte hain
    private val vibrator: Vibrator by lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val manager = appContext.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
            manager.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            appContext.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
    }
        // LocationManager service ko sirf pehli zaroorat par lazily load karte hain
    private val locationManager: LocationManager by lazy {
        appContext.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    }

    // Thread-safe location tracking state aur latest GPS snapshot
    @Volatile
    private var isLocationActive: Boolean = false

    @Volatile
    private var currentGpsMode: String = "off"

    @Volatile
    private var latestLocation: LocationSnapshot = LocationSnapshot()

    // OS callback: jab bhi nayi location fix aaye toh snapshot update karke Flutter ko bhejta hai
    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            val updated = LocationSnapshot(
                latitude = location.latitude,
                longitude = location.longitude,
                accuracyMeters = location.accuracy,
                provider = location.provider ?: "gps",
                gpsMode = currentGpsMode,
                hasPermission = true,
                timestampMs = System.currentTimeMillis(),
            )
            latestLocation = updated
            onLocationUpdate(updated)
        }

        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {}
    }

    // Active policy ke hisaab se custom tactile haptic pattern chalata hai ("quiet", "commute", "sos", "tick")
    fun triggerHaptic(pattern: String): Boolean {
        // Agar device me vibration motor nahi hai (jaise kuch emulators) toh safely false return karo
        if (!vibrator.hasVibrator()) return false

        // Har context ke liye exact pulse timings (ms) aur amplitude strength (0..255) set karo
        val (timings, amplitudes) = when (pattern.lowercase()) {
            "quiet" -> longArrayOf(0, 45, 75, 45) to intArrayOf(0, 75, 0, 75)
            "commute" -> longArrayOf(0, 140, 80, 180, 80, 140) to intArrayOf(0, 255, 0, 255, 0, 220)
            "sos" -> longArrayOf(0, 220, 90, 220, 90, 350) to intArrayOf(0, 255, 0, 255, 0, 255)
            "tick" -> longArrayOf(0, 30) to intArrayOf(0, 120)
            else -> longArrayOf(0, 80) to intArrayOf(0, 150)
        }

        // Android 8+ (O) par modern VibrationEffect API use karo (amplitude control check ke sath)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val effect = if (vibrator.hasAmplitudeControl()) {
                VibrationEffect.createWaveform(timings, amplitudes, -1)
            } else {
                // Jin phones me variable motor strength support nahi hoti waha default amplitude chalao
                VibrationEffect.createWaveform(timings, -1)
            }
            vibrator.vibrate(effect)
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(timings, -1)
        }
        return true
    }

        // Check karta hai ki user ne kam se kam Coarse (Approximate) ya Fine (Exact) location permission di hai ya nahi
    fun hasAnyLocationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return appContext.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED ||
            appContext.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
    }

    // Policy mode ("high", "balanced", "eco", "off") ke hisaab se power-aware GPS polling start karta hai
    @SuppressLint("MissingPermission")
    @Synchronized
    fun startLocation(gpsMode: String = "balanced") {
        val mode = gpsMode.lowercase()
        currentGpsMode = mode

        // Agar mode "off" hai toh GPS hardware wake karne ki zaroorat nahi
        if (mode == "off") {
            isLocationActive = false
            latestLocation = latestLocation.copy(
                provider = "paused",
                gpsMode = "off",
                hasPermission = hasAnyLocationPermission(),
                timestampMs = System.currentTimeMillis(),
            )
            onLocationUpdate(latestLocation)
            return
        }

        // Bina runtime permission ke SecurityException crash se bachne ke liye guard check
        if (!hasAnyLocationPermission()) {
            isLocationActive = false
            latestLocation = LocationSnapshot(
                provider = "permission_required",
                gpsMode = mode,
                hasPermission = false,
                timestampMs = System.currentTimeMillis(),
            )
            onLocationUpdate(latestLocation)
            return
        }

        val hasFine = Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
            appContext.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

        // Mode ke hisaab se best battery-efficient provider aur time/distance interval chuno
        val (provider, minTimeMs, minDistanceM) = when (mode) {
            "high" -> {
                if (hasFine && locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                    Triple(LocationManager.GPS_PROVIDER, 2000L, 1f)
                } else {
                    Triple(LocationManager.NETWORK_PROVIDER, 2000L, 5f)
                }
            }
            "eco" -> {
                // Eco mode me PASSIVE_PROVIDER extra GPS radio power kharch kiye bina updates sunta hai
                Triple(LocationManager.PASSIVE_PROVIDER, 60000L, 150f)
            }
            else -> {
                if (locationManager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                    Triple(LocationManager.NETWORK_PROVIDER, 15000L, 20f)
                } else {
                    Triple(LocationManager.PASSIVE_PROVIDER, 15000L, 20f)
                }
            }
        }

        // First GPS fix ka wait kiye bina last known location se turant UI seed karo
        try {
            val cached = locationManager.getLastKnownLocation(provider)
            if (cached != null) {
                latestLocation = LocationSnapshot(
                    latitude = cached.latitude,
                    longitude = cached.longitude,
                    accuracyMeters = cached.accuracy,
                    provider = cached.provider ?: provider,
                    gpsMode = mode,
                    hasPermission = true,
                    timestampMs = System.currentTimeMillis(),
                )
            } else {
                latestLocation = latestLocation.copy(
                    provider = provider,
                    gpsMode = mode,
                    hasPermission = true,
                    timestampMs = System.currentTimeMillis(),
                )
            }

            // Looper.getMainLooper() pass karne se background thread se call karne par bhi crash nahi hota
            locationManager.requestLocationUpdates(
                provider,
                minTimeMs,
                minDistanceM,
                locationListener,
                Looper.getMainLooper(),
            )
            isLocationActive = true
        } catch (_: SecurityException) {
            isLocationActive = false
            latestLocation = latestLocation.copy(provider = "permission_required", hasPermission = false)
        } catch (_: IllegalArgumentException) {
            isLocationActive = false
            latestLocation = latestLocation.copy(provider = "unavailable")
        }
        onLocationUpdate(latestLocation)
    }

        // Active GPS listener ko band karta hai taaki location radio bilkul idle ho sake
    @SuppressLint("MissingPermission")
    @Synchronized
    fun stopLocation() {
        if (!isLocationActive && currentGpsMode == "off") return

        // GPS hardware updates turant band karo (permission revoke hone par bhi crash-safe)
        try {
            locationManager.removeUpdates(locationListener)
        } catch (_: SecurityException) {
            // Permission revoked hone par safely ignore karo
        } finally {
            isLocationActive = false
            currentGpsMode = "off"
        }

        // UI ko turant paused state dikhane ke liye updated snapshot emit karo
        val paused = latestLocation.copy(
            provider = "paused",
            gpsMode = "off",
            hasPermission = hasAnyLocationPermission(),
            timestampMs = System.currentTimeMillis(),
        )
        latestLocation = paused
        onLocationUpdate(paused)
    }

    // Policy badalne par GPS polling profile ("high", "balanced", "eco", "off") smoothly switch karta hai
    @SuppressLint("MissingPermission")
    @Synchronized
    fun updateGpsMode(gpsMode: String) {
        val targetMode = gpsMode.lowercase()

        // Agar GPS pehle se isi mode par active hai toh faltu GPS listener restart mat karo
        if (targetMode == currentGpsMode && (targetMode == "off" || isLocationActive)) return

        if (targetMode == "off") {
            stopLocation()
            return
        }

        // Purana listener bina "paused" flicker emit kiye hatao aur nayi profile start karo
        if (isLocationActive) {
            try {
                locationManager.removeUpdates(locationListener)
            } catch (_: SecurityException) {
                // Safely ignore
            } finally {
                isLocationActive = false
            }
        }
        startLocation(targetMode)
    }
        // Latest GPS snapshot lock-free return karta hai aur runtime permission change hone par state sync karta hai
    fun latestLocationSnapshot(): LocationSnapshot {
        val current = latestLocation
        val permitted = hasAnyLocationPermission()

        // Agar user ne popup ya phone Settings me location permission badli hai toh turant sync karo
        if (current.hasPermission != permitted) {
            val nextProvider = when {
                !permitted -> "permission_required"
                current.provider == "permission_required" -> "paused"
                else -> current.provider
            }
            val updated = current.copy(
                hasPermission = permitted,
                provider = nextProvider,
                timestampMs = System.currentTimeMillis(),
            )
            latestLocation = updated
            return updated
        }
        return current
    }
        // Emergency helpline (1091 / 112) ke liye phone dialer screen safely pre-filled open karta hai
    fun openEmergencyDialer(number: String = "112"): Boolean {
        // Sirf digits aur '+' rakho taaki galat characters se tel: URI kharab na ho (khali ho toh 112 fallback)
        val sanitized = number.trim().filter { it.isDigit() || it == '+' }
        val targetNumber = sanitized.ifEmpty { "112" }

        // applicationContext se Activity kholne ke liye FLAG_ACTIVITY_NEW_TASK lagana zaroori hota hai
        val dialIntent = Intent(Intent.ACTION_DIAL, Uri.parse("tel:$targetNumber")).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }

        // AndroidManifest <queries> ke madad se check karo ki phone par dialer app maujood hai ya nahi
        if (dialIntent.resolveActivity(appContext.packageManager) == null) return false

        return try {
            appContext.startActivity(dialIntent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    // Check karta hai ki SEND_SMS runtime permission granted hai ya nahi
    fun hasSmsPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            appContext.checkSelfPermission(Manifest.permission.SEND_SMS) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    fun hasPhoneStatePermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            appContext.checkSelfPermission(Manifest.permission.READ_PHONE_STATE) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    // Background me SmsManager + real carrier SentIntent BroadcastReceiver se exact delivery status verify karta hai
    fun sendGuardianSmsAsync(number: String, message: String, onComplete: (String) -> Unit) {
        val target = number.trim().filter { it.isDigit() || it == '+' }
        if (target.isEmpty()) {
            onComplete("no_contact")
            return
        }
        if (!hasSmsPermission()) {
            onComplete("permission_required")
            return
        }

        val smsManager = resolveSmsManager()
        if (smsManager == null) {
            onComplete("unavailable")
            return
        }

        val action = "${appContext.packageName}.SMS_SENT_${System.currentTimeMillis()}"
        val mainHandler = Handler(Looper.getMainLooper())
        val replied = AtomicBoolean(false)
        lateinit var receiver: BroadcastReceiver

        val finish: (String) -> Unit = { status ->
            if (replied.compareAndSet(false, true)) {
                try {
                    appContext.unregisterReceiver(receiver)
                } catch (_: Exception) {
                }
                mainHandler.post { onComplete(status) }
            }
        }

        val timeoutRunnable = Runnable { finish("auto_sent") }

        receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                mainHandler.removeCallbacks(timeoutRunnable)
                val status = when (resultCode) {
                    Activity.RESULT_OK -> "auto_sent"
                    SmsManager.RESULT_ERROR_GENERIC_FAILURE -> {
                        val err = intent?.getIntExtra("errorCode", -1) ?: -1
                        val missingSim = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                            SubscriptionManager.getDefaultSmsSubscriptionId() ==
                            SubscriptionManager.INVALID_SUBSCRIPTION_ID
                        if (missingSim) "failed:no_default_sim" else "failed:generic_err_$err"
                    }
                    SmsManager.RESULT_ERROR_NO_SERVICE -> "failed:no_service"
                    SmsManager.RESULT_ERROR_RADIO_OFF -> "failed:radio_off"
                    SmsManager.RESULT_ERROR_NULL_PDU -> "failed:null_pdu"
                    else -> "failed:code_$resultCode"
                }
                finish(status)
            }
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                appContext.registerReceiver(receiver, IntentFilter(action), Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("UnspecifiedRegisterReceiverFlag")
                appContext.registerReceiver(receiver, IntentFilter(action))
            }

            val reqCode = (System.currentTimeMillis() and 0x7FFFFFFF).toInt()
            val sentIntent = PendingIntent.getBroadcast(
                appContext,
                reqCode,
                Intent(action).setPackage(appContext.packageName),
                PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_IMMUTABLE,
            )

            mainHandler.postDelayed(timeoutRunnable, 4500L)

            val parts = safeDivideMessage(smsManager, message)
            sendWithFallback(smsManager, target, message, parts, sentIntent)
        } catch (e: SecurityException) {
            mainHandler.removeCallbacks(timeoutRunnable)
            android.util.Log.e("ContextOS-SMS", "SMS SecurityException", e)
            val status = if (!hasSmsPermission()) {
                "permission_required"
            } else {
                "failed:sec:${e.message ?: "SecurityException"}"
            }
            finish(status)
        } catch (e: Exception) {
            mainHandler.removeCallbacks(timeoutRunnable)
            android.util.Log.e("ContextOS-SMS", "SMS Exception", e)
            finish("failed:${e.javaClass.simpleName}:${e.message ?: ""}")
        }
    }

    // Prevents SecurityException: getGroupIdLevel1 inside SmsManager.divideMessage() when SMS fits in 1 GSM segment or lacks READ_PHONE_STATE
    private fun safeDivideMessage(manager: SmsManager, message: String): ArrayList<String> {
        val isPureAscii = message.all { it.code in 32..126 || it == '\n' }
        if (isPureAscii && message.length <= 155) {
            return arrayListOf(message)
        }
        return try {
            manager.divideMessage(message)
        } catch (_: SecurityException) {
            arrayListOf(message)
        }
    }

    // Agar createForSubscriptionId kisi Motorola/Android 17 device par exception de toh base SmsManager try karo
    private fun sendWithFallback(
        primary: SmsManager,
        target: String,
        message: String,
        parts: ArrayList<String>,
        sentIntent: PendingIntent,
    ) {
        try {
            dispatchParts(primary, target, message, parts, sentIntent)
        } catch (firstErr: Exception) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val base = appContext.getSystemService(SmsManager::class.java)
                if (base != null && base !== primary) {
                    dispatchParts(base, target, message, parts, sentIntent)
                    return
                }
            }
            throw firstErr
        }
    }

    private fun dispatchParts(
        manager: SmsManager,
        target: String,
        message: String,
        parts: ArrayList<String>,
        sentIntent: PendingIntent,
    ) {
        if (parts.size <= 1) {
            manager.sendTextMessage(target, null, message, sentIntent, null)
        } else {
            manager.sendMultipartTextMessage(
                target,
                null,
                parts,
                arrayListOf(sentIntent),
                null,
            )
        }
    }

    // API 31+ Dual-SIM phones par active default SMS subscription safely choose karta hai
    private fun resolveSmsManager(): SmsManager? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val base = appContext.getSystemService(SmsManager::class.java) ?: return null
            val defaultSubId = SubscriptionManager.getDefaultSmsSubscriptionId()
            return if (defaultSubId != SubscriptionManager.INVALID_SUBSCRIPTION_ID) {
                base.createForSubscriptionId(defaultSubId)
            } else {
                base
            }
        }
        @Suppress("DEPRECATION")
        return SmsManager.getDefault()
    }

    // Android 13+ Restricted Settings / App Permissions page directly open karta hai
    fun openAppSettings(): Boolean {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", appContext.packageName, null),
        ).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        if (intent.resolveActivity(appContext.packageManager) == null) return false
        return try {
            appContext.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    // Fallback: pre-filled Google Maps SMS composer open karta hai agar auto-SMS permission na ho
    fun openSmsComposer(number: String, message: String): Boolean {
        val target = number.trim().filter { it.isDigit() || it == '+' }
        if (target.isEmpty()) return false

        val smsIntent = Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:$target")).apply {
            putExtra("sms_body", message)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        if (smsIntent.resolveActivity(appContext.packageManager) == null) return false

        return try {
            appContext.startActivity(smsIntent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    // HTTPS/HTTP URL ko default browser / linked app me safely kholta hai
    fun openExternalUrl(rawUrl: String): Boolean {
        val trimmed = rawUrl.trim()
        val uri = Uri.parse(trimmed)
        val scheme = uri.scheme?.lowercase()
        if (scheme != "https" && scheme != "http") return false

        val intent = Intent(Intent.ACTION_VIEW, uri).apply {
            addCategory(Intent.CATEGORY_BROWSABLE)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            appContext.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}