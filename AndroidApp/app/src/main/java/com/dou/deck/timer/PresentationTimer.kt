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
import kotlin.math.max

/** Timer settings. Mirrors `TimerConfig` in Swift. */
data class TimerConfig(
    /** Seconds between interval vibrations. */
    val vibrationInterval: Long = 60,
    /** Total talk length in seconds, or null for no limit. */
    val totalDuration: Long? = null,
    val isEnabled: Boolean = true
) {
    companion object {
        /** Choices for the interval, in seconds. */
        val presets: List<Long> = listOf(30, 60, 120, 300, 600)
        /** Choices for the limit, in seconds; null is no limit. */
        val durationPresets: List<Long?> = listOf(null, 300, 600, 900, 1200, 1800, 2700, 3600, 5400)
    }
}

/** The moments of a limited talk that buzz. */
internal enum class TimerAlert { HALFWAY, END, OVERTIME }

/**
 * The alert due after the clock went from `previous` to `now` (seconds). One
 * tick can cover more than a second after the phone slept, so this looks for
 * marks passed on the way, and only the latest one buzzes.
 */
internal fun alertBetween(previous: Long, now: Long, total: Long?): TimerAlert? {
    if (total == null) return null
    fun passed(mark: Long) = mark in (previous + 1)..now
    return when {
        passed(total) -> TimerAlert.END
        now > total && passed(total + (now - total) / 30 * 30) -> TimerAlert.OVERTIME
        passed(total / 2) -> TimerAlert.HALFWAY
        else -> null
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

    /**
     * The moment (elapsedRealtime) the clock would have read zero. Elapsed time
     * is measured from it rather than by counting ticks, so it stays right over
     * a long session and after the screen slept. Also drives the notification
     * chronometer.
     */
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
        elapsedTime = measuredTime()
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

    private fun measuredTime(): Long =
        runStartedAt?.let { max(elapsedTime, (SystemClock.elapsedRealtime() - it) / 1000) } ?: elapsedTime

    private fun tick() {
        val previous = elapsedTime
        val now = measuredTime()
        if (now <= previous) return
        elapsedTime = now
        if (!config.isEnabled) return

        val intervals = (now - lastVibratedAt) / config.vibrationInterval
        if (intervals >= 1) {
            triggerIntervalVibration()
            lastVibratedAt += intervals * config.vibrationInterval
        }
        // Last: a milestone's pattern replaces an interval buzz at the same second
        when (alertBetween(previous, now, config.totalDuration)) {
            TimerAlert.HALFWAY -> haptics.pulses(3, 0.8f, intervalMs = 150)
            TimerAlert.END -> haptics.long(1_000)
            TimerAlert.OVERTIME -> haptics.pulses(2, 1f, intervalMs = 100)
            null -> Unit
        }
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
