package com.example.context_os

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkRequest
import android.os.Build
// NetworkCapabilities aur Wi-Fi RSSI (signal strength) padhne ke liye imports
import android.net.NetworkCapabilities
import android.net.wifi.WifiInfo
import kotlin.math.abs

// Network ki saari live details ko ek immutable packet me pack karta hai
data class NetworkSnapshot(
    val transport: String = "offline",   // "wifi", "cellular", "other", ya "offline"
    val isConnected: Boolean = false,    // Active network link maujood hai ya nahi
    val isValidated: Boolean = false,    // Sach me real internet chal raha hai ya nahi
    val isMetered: Boolean = false,      // Limited mobile data/hotspot hai ya unmetered Wi-Fi
    val downstreamKbps: Int = 0,         // Download speed capacity (Kbps me)
    val isWeakSignal: Boolean = false,   // Slow speed, congested link, ya weak Wi-Fi signal
    val rssiDbm: Int? = null,            // Wi-Fi signal strength (dBm), agar available ho
    val timestampMs: Long = System.currentTimeMillis(),
)

class ConnectivityMonitor(
    context: Context,
    private val onUpdate: (NetworkSnapshot) -> Unit,
) {
    // Activity leak rokne ke liye poore app ka applicationContext cache karte hain
    private val appContext: Context = context.applicationContext

    // ConnectivityManager service ko sirf pehli zaroorat par lazily load karte hain
    private val connectivityManager: ConnectivityManager by lazy {
        appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    }

    // Thread-safe flags jo monitor status aur latest network snapshot hold karte hain
    @Volatile
    private var isStarted: Boolean = false

    @Volatile
    private var latestNetwork: NetworkSnapshot = NetworkSnapshot()
        // Emit check ko thread-safe rakhne ke liye dedicated chhota lock
    private val emitLock = Any()

    // Event-driven OS callback: Wi-Fi/5G switch ya signal drop par OS khud call karega
       // Event-driven OS callback: Wi-Fi/5G switch ya signal drop par OS khud call karega
    private val networkCallback = object : ConnectivityManager.NetworkCallback() {
        // Naya network connect hote hi uski capabilities check karke update bhejo
        override fun onAvailable(network: Network) {
            val caps = connectivityManager.getNetworkCapabilities(network)
            emitIfChanged(parseCapabilities(caps))
        }

        // Speed, real internet validation, metered ya Wi-Fi RSSI badalte hi OS seedha caps bhejta hai
        override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
            emitIfChanged(parseCapabilities(networkCapabilities))
        }

        // Network disconnect hone par check karo ki koi fallback (e.g. 5G) active hai ya sach me offline hai
        override fun onLost(network: Network) {
            val fallbackNet = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                connectivityManager.activeNetwork
            } else {
                null
            }
            val nextSnapshot = if (fallbackNet != null && fallbackNet != network) {
                parseCapabilities(connectivityManager.getNetworkCapabilities(fallbackNet))
            } else {
                NetworkSnapshot(timestampMs = System.currentTimeMillis())
            }
            emitIfChanged(nextSnapshot)
        }

        // Jab network request fail/unavailable ho jaye toh offline snapshot emit karo
        override fun onUnavailable() {
            emitIfChanged(NetworkSnapshot(timestampMs = System.currentTimeMillis()))
        }
    }

    // Network listener start karta hai aur launch ke waqt ki initial network state check karta hai
    @Synchronized
    fun start() {
        if (isStarted) return

        // Android 7+ par registerDefaultNetworkCallback sirf current primary network track karta hai
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            connectivityManager.registerDefaultNetworkCallback(networkCallback)
        } else {
            connectivityManager.registerNetworkCallback(
                NetworkRequest.Builder().build(),
                networkCallback,
            )
        }
        isStarted = true

        // Launch par check karo ki koi active network hai ya phone bilkul offline hai
        val activeNet: Network? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            connectivityManager.activeNetwork
        } else {
            null
        }

        if (activeNet == null) {
            latestNetwork = NetworkSnapshot(timestampMs = System.currentTimeMillis())
            onUpdate(latestNetwork)
        } else {
            // App launch ke waqt pehle se connected network ki capabilities padh kar emit karo
            val initialCaps = connectivityManager.getNetworkCapabilities(activeNet)
            val initialSnapshot = parseCapabilities(initialCaps)
            latestNetwork = initialSnapshot
            onUpdate(initialSnapshot)
        }
    }
    // Network callback ko safely band karta hai taaki memory/OS binder leak na ho
    @Synchronized
    fun stop() {
        // Agar monitor pehle se band hai toh faltu OS system call kiye bina wahin se return karo
        if (!isStarted) return

        // OS se registered NetworkCallback hatao; agar already hat chuka ho toh crash mat karo
        try {
            connectivityManager.unregisterNetworkCallback(networkCallback)
        } catch (_: IllegalArgumentException) {
            // Callback pehle hi OS ne unregister kar diya tha; safely ignore karo
        } finally {
            // Chahe unregister normal chale ya error aaye, state hamesha false reset hogi
            isStarted = false
        }
    }

    // OS ke NetworkCapabilities object ko padh kar clean NetworkSnapshot banata hai
    private fun parseCapabilities(caps: NetworkCapabilities?): NetworkSnapshot {
        // Agar network ya capabilities null hain toh turant offline snapshot return karo
        if (caps == null) {
            return NetworkSnapshot(timestampMs = System.currentTimeMillis())
        }

        // Transport type pehchano: Wi-Fi (priority), Cellular (4G/5G), ya koi aur interface
        val transport = when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            else -> "other"
        }

        // Check karo ki internet capability hai aur OS validation (captive/real net test) pass hua ya nahi
        val hasInternet = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        val isValidated = hasInternet && caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)

        // Metered check: NOT_METERED ya Android 11+ TEMPORARILY_NOT_METERED (unlimited 5G) na ho toh metered hai
        val isUnmetered = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) ||
            (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_TEMPORARILY_NOT_METERED))
        val isMetered = !isUnmetered

        // Estimated download bandwidth (Kbps me); unknown negative value ko 0 par clamp karo
        val downstreamKbps = caps.linkDownstreamBandwidthKbps.coerceAtLeast(0)

        // Android 10+ (Q) par agar Wi-Fi hai toh public transportInfo se RSSI (dBm) nikalo
        val rssiDbm: Int? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && transport == "wifi") {
            val wifiInfo = caps.transportInfo as? WifiInfo
            val rssi = wifiInfo?.rssi
            // -127 Android ka INVALID_RSSI hota hai; sirf valid dBm (-126..0) accept karo
            if (rssi != null && rssi > -127 && rssi <= 0) rssi else null
        } else {
            null
        }

        // Weak signal detection: no real internet, network congested, Wi-Fi <-78 dBm, ya speed <= 1500 Kbps
        val isCongested = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
            !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_CONGESTED)
        val isWeakRssi = rssiDbm != null && rssiDbm < -78
        val isLowBandwidth = downstreamKbps in 1..1500
        val isWeakSignal = !isValidated || isCongested || isWeakRssi || isLowBandwidth

        return NetworkSnapshot(
            transport = transport,
            isConnected = true,
            isValidated = isValidated,
            isMetered = isMetered,
            downstreamKbps = downstreamKbps,
            isWeakSignal = isWeakSignal,
            rssiDbm = rssiDbm,
            timestampMs = System.currentTimeMillis(),
        )
    }

        // Faltu UI rebuilds rokne ke liye sirf meaningful network change hone par hi onUpdate emit karta hai
    private fun emitIfChanged(next: NetworkSnapshot) {
        if (!isStarted) return

        var shouldEmit = false
        synchronized(emitLock) {
            val prev = latestNetwork
            // RSSI tabhi changed maano jab null/non-null badle ya >= 4 dBm ka real difference ho
            val rssiUnchanged = (prev.rssiDbm == null && next.rssiDbm == null) ||
                (prev.rssiDbm != null && next.rssiDbm != null && abs(prev.rssiDbm - next.rssiDbm) < 4)

            // Check karo ki core network state same hai ya koi bada bandwidth (>=500 Kbps) shift hua hai
            val isMeaningfullySame = prev.transport == next.transport &&
                prev.isConnected == next.isConnected &&
                prev.isValidated == next.isValidated &&
                prev.isMetered == next.isMetered &&
                prev.isWeakSignal == next.isWeakSignal &&
                abs(prev.downstreamKbps - next.downstreamKbps) < 500 &&
                rssiUnchanged

            if (!isMeaningfullySame) {
                latestNetwork = next
                shouldEmit = true
            }
        }

        // Deadlock se bachne ke liye external onUpdate callback lock ke BAHAR call karte hain
        if (shouldEmit) {
            onUpdate(next)
        }
    }


        // Current network snapshot return karta hai (default O(1) cached read; refresh=true par live OS re-check)
    fun latestSnapshot(refresh: Boolean = false): NetworkSnapshot {
        // Default me fast O(1) cache return karo (kyunki NetworkCallback khud latestNetwork update rakhta hai)
        if (!refresh || !isStarted) return latestNetwork

        // Android 6 (M) se neeche activeNetwork API nahi hoti, isliye safely cached snapshot do
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return latestNetwork

        // Manual refresh manga ho toh OS se active network ki capabilities dubara padh kar cache update karo
        val activeNet = connectivityManager.activeNetwork
        val fresh = if (activeNet == null) {
            NetworkSnapshot(timestampMs = System.currentTimeMillis())
        } else {
            parseCapabilities(connectivityManager.getNetworkCapabilities(activeNet))
        }

        synchronized(emitLock) {
            latestNetwork = fresh
        }
        return fresh
    }
}
