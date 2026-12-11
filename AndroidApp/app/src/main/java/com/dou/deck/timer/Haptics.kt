package com.dou.deck.timer

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

/**
 * Small vocabulary of vibrations, standing in for UIKit's feedback generators
 * and Core Haptics patterns on iOS.
 */
class Haptics(context: Context) {
    private val vibrator: Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            context.getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Vibrator::class.java)
        }

    private val canVibrate: Boolean get() = vibrator?.hasVibrator() == true

    private fun amplitude(intensity: Float): Int =
        if (vibrator?.hasAmplitudeControl() == true) (intensity.coerceIn(0.05f, 1f) * 255).toInt() else VibrationEffect.DEFAULT_AMPLITUDE

    private fun predefined(effect: Int, fallbackMs: Long, intensity: Float) {
        if (!canVibrate) return
        val vibration = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            VibrationEffect.createPredefined(effect)
        } else {
            VibrationEffect.createOneShot(fallbackMs, amplitude(intensity))
        }
        vibrator?.vibrate(vibration)
    }

    /** A slide command or a click went out (UIImpactFeedbackGenerator .medium). */
    fun impact() = predefined(EFFECT_CLICK, 20, 0.6f)

    /** A light key tap. */
    fun light() = predefined(EFFECT_TICK, 10, 0.35f)

    /** A firm tap (pointer click, .rigid). */
    fun rigid() = predefined(EFFECT_HEAVY_CLICK, 25, 0.9f)

    /** A soft tap (pointer engaged, .soft). */
    fun soft() = predefined(EFFECT_TICK, 12, 0.4f)

    /** A selection tick (timer arc minutes). */
    fun selection() = predefined(EFFECT_TICK, 8, 0.3f)

    /** `count` short pulses, like a Core Haptics transient pattern. */
    fun pulses(count: Int, intensity: Float, intervalMs: Long = 200, pulseMs: Long = 40) {
        if (!canVibrate || count <= 0) return
        val timings = LongArray(count * 2)
        val amplitudes = IntArray(count * 2)
        for (i in 0 until count) {
            timings[i * 2] = if (i == 0) 0 else (intervalMs - pulseMs).coerceAtLeast(10)
            amplitudes[i * 2] = 0
            timings[i * 2 + 1] = pulseMs
            amplitudes[i * 2 + 1] = amplitude(intensity)
        }
        vibrator?.vibrate(VibrationEffect.createWaveform(timings, amplitudes, -1))
    }

    /** One continuous buzz. */
    fun long(durationMs: Long) {
        if (!canVibrate) return
        vibrator?.vibrate(VibrationEffect.createOneShot(durationMs, amplitude(1f)))
    }

    private companion object {
        // VibrationEffect.EFFECT_* (API 29). Compile-time constants, only
        // handed to createPredefined on API 29+.
        @android.annotation.SuppressLint("InlinedApi") const val EFFECT_CLICK = VibrationEffect.EFFECT_CLICK
        @android.annotation.SuppressLint("InlinedApi") const val EFFECT_TICK = VibrationEffect.EFFECT_TICK
        @android.annotation.SuppressLint("InlinedApi") const val EFFECT_HEAVY_CLICK = VibrationEffect.EFFECT_HEAVY_CLICK
    }
}
