package com.example.context_os

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Process
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.round
import kotlin.math.sqrt

// Ambient noise reader ka saara live status aur dB level ek immutable packet me store karta hai
data class NoiseSnapshot(
    val decibels: Double = 42.0,               // Current room/ambient loudness (dB); neutral 42.0 default taaki fake quiet na dikhe
    val peakDecibels: Double = 42.0,           // Recent peak dB (scream spike >85 dB pakadne ke liye)
    val hasPermission: Boolean = false,        // User ne runtime RECORD_AUDIO permission di hai ya nahi
    val isActive: Boolean = false,             // Mic abhi live dB measure kar raha hai ya nahi
    val status: String = "idle",               // "listening", "permission_required", "unavailable", ya "idle"
    val timestampMs: Long = System.currentTimeMillis(),
)

class NoiseMonitor(
    context: Context,
    private val onUpdate: (NoiseSnapshot) -> Unit,
) {
    companion object {
        // 8000 Hz lowest standard voice rate hai: high frequency noise/scream pakadta hai aur CPU kam use karta hai
        private const val SAMPLE_RATE_HZ = 8000
        private const val CHUNK_SAMPLES = 640 // 80ms window at 8000 Hz (1280 bytes in RAM)
    }

    // Activity leak se bachne ke liye poore app ka applicationContext cache karte hain
    private val appContext: Context = context.applicationContext

    // Thread-safe state flags: monitor active status, eco mode, capture thread aur latest dB snapshot
    @Volatile
    private var isStarted: Boolean = false

    @Volatile
    private var lowPowerMode: Boolean = false

    @Volatile
    private var latestNoise: NoiseSnapshot = NoiseSnapshot()

    @Volatile
    private var captureThread: Thread? = null

    // Runtime check karta hai ki user ne RECORD_AUDIO mic permission grant ki hai ya nahi
    fun hasAudioPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            appContext.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            // Android 5 se pehle install time par hi manifest permission grant ho jati thi
            true
        }
    }

    // Permission verify karke mic noise monitor aur background in-memory AudioRecord thread start karta hai
    @Synchronized
    fun start(useLowPower: Boolean = false) {
        lowPowerMode = useLowPower

        // Pehle runtime permission check karo taaki Android OS SecurityException crash na kare
        if (!hasAudioPermission()) {
            isStarted = false
            latestNoise = NoiseSnapshot(
                hasPermission = false,
                isActive = false,
                status = "permission_required",
                timestampMs = System.currentTimeMillis(),
            )
            onUpdate(latestNoise)
            return
        }

        if (isStarted) return
        isStarted = true

        latestNoise = latestNoise.copy(
            hasPermission = true,
            isActive = true,
            status = "listening",
            timestampMs = System.currentTimeMillis(),
        )
        onUpdate(latestNoise)

        // Single-owner background thread launch karo (AudioRecord lifecycle isi thread ke andar safe rahega)
        val thread = Thread(::captureLoop, "ContextOS-NoiseThread").apply {
            isDaemon = true
        }
        captureThread = thread
        thread.start()
    }

    // Mic capture loop ko safely band karta hai taaki hardware mic aur Android 17 green dot turant off ho jaye
    @Synchronized
    fun stop() {
        if (!isStarted) return

        isStarted = false
        val thread = captureThread
        captureThread = null
        thread?.interrupt()

        val stopped = latestNoise.copy(
            isActive = false,
            status = if (hasAudioPermission()) "idle" else "permission_required",
            timestampMs = System.currentTimeMillis(),
        )
        latestNoise = stopped
        onUpdate(stopped)
    }

    // Eco mode me dB processing/emission interval adjust karta hai bina AudioRecord restart kiye
    fun setLowPowerMode(useLowPower: Boolean) {
        lowPowerMode = useLowPower
    }

    // Latest dB snapshot return karta hai aur permission status ko hamesha fresh rakhta hai
    fun latestSnapshot(): NoiseSnapshot {
        val current = latestNoise
        if (!isStarted) {
            val permitted = hasAudioPermission()
            if (current.hasPermission != permitted) {
                val updated = current.copy(
                    hasPermission = permitted,
                    status = if (permitted) "idle" else "permission_required",
                )
                latestNoise = updated
                return updated
            }
        }
        return current
    }

    // In-memory 8000 Hz PCM capture loop: kabhi disk par audio write nahi karta (100% privacy-safe)
    @SuppressLint("MissingPermission")
    private fun captureLoop() {
        Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)

        val minBufferBytes = AudioRecord.getMinBufferSize(
            SAMPLE_RATE_HZ,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBufferBytes <= 0) {
            failCapture("unavailable")
            return
        }

        val chunkSize = max(CHUNK_SAMPLES, minBufferBytes / 2)
        val bufferBytes = max(minBufferBytes, chunkSize * 2)
        val pcmBuffer = ShortArray(chunkSize) // Ek hi reusable RAM array: zero disk I/O & zero GC

        var recorder: AudioRecord? = null
        try {
            recorder = AudioRecord(
                MediaRecorder.AudioSource.MIC,
                SAMPLE_RATE_HZ,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                bufferBytes,
            )

            if (recorder.state != AudioRecord.STATE_INITIALIZED) {
                failCapture("unavailable")
                return
            }

            recorder.startRecording()

            var smoothedDb = 42.0
            var seeded = false
            var bucketStartMs = System.currentTimeMillis()
            var currentPeakDb = 42.0
            var prevPeakDb = 42.0
            var lastEmitMs = 0L

            while (isStarted && !Thread.currentThread().isInterrupted) {
                // Blocking hardware read (~80ms): AudioFlinger buffer overrun nahi hone deta
                val readCount = recorder.read(pcmBuffer, 0, pcmBuffer.size)
                if (readCount < 0) {
                    failCapture("unavailable")
                    break
                }
                if (readCount == 0 || !isStarted) continue

                val now = System.currentTimeMillis()
                val instantDb = calculateDb(pcmBuffer, readCount)
                smoothedDb = if (!seeded) {
                    seeded = true
                    instantDb
                } else {
                    0.65 * smoothedDb + 0.35 * instantDb
                }

                // Two-bucket 1s-2s peak tracker (har 80ms chunk me update hota hai taaki koi scream miss na ho)
                val elapsed = now - bucketStartMs
                if (elapsed >= 2000L) {
                    prevPeakDb = instantDb
                    currentPeakDb = instantDb
                    bucketStartMs = now
                } else if (elapsed >= 1000L) {
                    prevPeakDb = currentPeakDb
                    currentPeakDb = instantDb
                    bucketStartMs = now
                } else {
                    currentPeakDb = max(currentPeakDb, instantDb)
                }

                val peak = round(max(prevPeakDb, currentPeakDb) * 10.0) / 10.0
                val roundedDb = round(smoothedDb * 10.0) / 10.0

                val snapshot = NoiseSnapshot(
                    decibels = roundedDb,
                    peakDecibels = peak,
                    hasPermission = true,
                    isActive = true,
                    status = "listening",
                    timestampMs = now,
                )
                latestNoise = snapshot

                // Eco mode me bridge traffic bachao (480ms), par scream (>=85 dB) par turant emit karo
                val emitIntervalMs = if (lowPowerMode) 480L else 180L
                val isScreamSpike = instantDb >= 85.0 && (now - lastEmitMs) >= 120L
                if (isScreamSpike || (now - lastEmitMs) >= emitIntervalMs) {
                    lastEmitMs = now
                    onUpdate(snapshot)
                }
            }
        } catch (_: SecurityException) {
            failCapture("permission_required")
        } catch (_: IllegalStateException) {
            failCapture("unavailable")
        } catch (_: IllegalArgumentException) {
            failCapture("unavailable")
        } finally {
            try {
                if (recorder?.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
                    recorder.stop()
                }
            } catch (_: IllegalStateException) {
                // Recorder pehle hi stop ho chuka tha; safely ignore
            }
            recorder?.release()
        }
    }

    // 16-bit PCM array se RMS aur approximate dB SPL nikalta hai (zero disk allocation)
    private fun calculateDb(samples: ShortArray, count: Int): Double {
        var sumSquares = 0.0
        for (i in 0 until count) {
            val s = samples[i].toDouble()
            sumSquares += s * s
        }
        val rms = sqrt(sumSquares / count)
        val db = 20.0 * log10(max(rms, 1.0))
        return db.coerceIn(25.0, 105.0)
    }

    // Hardware ya permission error par safely loop status clean karta hai
    private fun failCapture(reasonStatus: String) {
        if (!isStarted && reasonStatus == "idle") return
        isStarted = false
        captureThread = null
        val snapshot = latestNoise.copy(
            hasPermission = hasAudioPermission(),
            isActive = false,
            status = reasonStatus,
            timestampMs = System.currentTimeMillis(),
        )
        latestNoise = snapshot
        onUpdate(snapshot)
    }
}