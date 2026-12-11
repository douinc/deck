package com.dou.deck.timer

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.util.Locale
import kotlin.math.abs

/** Timer settings. Mirrors `TimerConfig` in Swift. */
data class TimerConfig(
    /** Seconds between interval vibrations. */
    val vibrationInterval: Long = 60,
    /** Total talk length in seconds, or null for no limit. */
    val totalDuration: Long? = null,
    val isEnabled: Boolean = true
) {
    companion object {
        val presets: List<Pair<String, Long>> = listOf(
            "30 sec" to 30L, "1 min" to 60L, "2 min" to 120L, "5 min" to 300L, "10 min" to 600L
        )
        val durationPresets: List<Pair<String, Long?>> = listOf(
            "No limit" to null, "5 min" to 300L, "10 min" to 600L, "15 min" to 900L, "20 min" to 1200L, "30 min" to 1800L
        )
    }
}

/**
 * Presentation timer with haptic cues. A port of `PresentationTimer.swift`:
 * an interval buzz, a triple pulse at halfway, a long buzz at time's up, and
 * a double pulse every 30 s of overtime.
 */
class PresentationTimer(private val haptics: Haptics) {

    /** Whole seconds elapsed. */
    var elapsedTime by mutableLongStateOf(0L); private set
    var isRunning by mutableStateOf(false); private set
    var config by mutableStateOf(TimerConfig())

    /** Called whenever running state, elapsed baseline or config changes (not every tick). */
    var onStateChanged: (() -> Unit)? = null

    /** Wall-clock (elapsedRealtime) moment the current run started, for the notification chronometer. */
    var runStartedAt: Long? = null; private set

    private var lastVibratedAt = 0L
    private val main = Handler(Looper.getMainLooper())
    private val tickRunnable = object : Runnable {
        override fun run() {
            tick()
            main.postDelayed(this, 1_000)
        }
    }

    val formattedTime: String get() = format(elapsedTime)

    val remainingTime: Long? get() = config.totalDuration?.let { maxOf(0, it - elapsedTime) }

    val progress: Double?
        get() = config.totalDuration?.takeIf { it > 0 }?.let { minOf(1.0, elapsedTime.toDouble() / it) }

    fun start() {
        if (isRunning) return
        isRunning = true
        lastVibratedAt = elapsedTime
        runStartedAt = SystemClock.elapsedRealtime() - elapsedTime * 1000
        main.postDelayed(tickRunnable, 1_000)
        onStateChanged?.invoke()
    }

    fun pause() {
        isRunning = false
        runStartedAt = null
        main.removeCallbacks(tickRunnable)
        onStateChanged?.invoke()
    }

    fun reset() {
        pause()
        elapsedTime = 0
        lastVibratedAt = 0
        onStateChanged?.invoke()
    }

    fun toggle() = if (isRunning) pause() else start()

    fun updateConfig(transform: (TimerConfig) -> TimerConfig) {
        config = transform(config)
        onStateChanged?.invoke()
    }

    private fun tick() {
        elapsedTime += 1
        if (!config.isEnabled) return

        if (elapsedTime - lastVibratedAt >= config.vibrationInterval) {
            triggerIntervalVibration()
            lastVibratedAt = elapsedTime
        }

        val total = config.totalDuration ?: return
        // Halfway (within a second)
        if (abs(elapsedTime - total / 2.0) < 1) haptics.pulses(3, 0.8f, intervalMs = 150)
        // Time's up
        if (elapsedTime == total) haptics.long(1_000)
        // Overtime: every 30 s past the limit
        if (elapsedTime > total && (elapsedTime - total) % 30 == 0L) haptics.pulses(2, 1f, intervalMs = 100)
    }

    /** Single pulse for the regular interval. */
    fun triggerIntervalVibration() = haptics.pulses(1, 0.7f)

    fun testVibration() = triggerIntervalVibration()

    companion object {
        fun format(seconds: Long): String {
            val s = abs(seconds)
            return String.format(Locale.ROOT, "%02d:%02d", s / 60, s % 60)
        }
    }
}
