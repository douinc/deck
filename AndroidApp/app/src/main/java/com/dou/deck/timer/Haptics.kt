package com.dou.deck.timer

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import com.dou.deck.HapticStrength
import com.dou.deck.Prefs

/**
 * Small vocabulary of vibrations, standing in for UIKit's feedback generators
 * and Core Haptics patterns on iOS.
 *
 * The control taps follow the strength settings in [Prefs] (Settings →
 * Haptics). Medium is the predefined effect Deck always played; Light and
 * Strong step to a weaker or stronger one. How far apart they feel depends on
 * the phone's vibration motor. Timer pulses ignore the settings.
 */
class Haptics(context: Context, private val prefs: Prefs) {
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

    /** A tap too faint for a predefined effect, where the motor can do it. */
    private fun faint(ms: Long, intensity: Float) {
        if (!canVibrate) return
        if (vibrator?.hasAmplitudeControl() == true) {
            vibrator?.vibrate(VibrationEffect.createOneShot(ms, amplitude(intensity)))
        } else {
            predefined(EFFECT_TICK, ms, intensity)
        }
    }

    /** A thump past the heaviest predefined effect. */
    private fun thump() {
        if (!canVibrate) return
        vibrator?.vibrate(VibrationEffect.createOneShot(40, amplitude(1f)))
    }

    /** A slide command or a click went out (UIImpactFeedbackGenerator .medium). */
    fun impact(strength: HapticStrength = prefs.hapticStrength) = when (strength) {
        HapticStrength.OFF -> Unit
        HapticStrength.LIGHT -> predefined(EFFECT_TICK, 12, 0.4f)
        HapticStrength.MEDIUM -> predefined(EFFECT_CLICK, 20, 0.6f)
        HapticStrength.STRONG -> predefined(EFFECT_HEAVY_CLICK, 25, 0.9f)
    }

    /** A light key tap. */
    fun light() = when (prefs.hapticStrength) {
        HapticStrength.OFF -> Unit
        HapticStrength.LIGHT -> faint(6, 0.2f)
        HapticStrength.MEDIUM -> predefined(EFFECT_TICK, 10, 0.35f)
        HapticStrength.STRONG -> predefined(EFFECT_CLICK, 20, 0.6f)
    }

    /** A firm tap (pointer click, .rigid). */
    fun rigid() = when (prefs.hapticStrength) {
        HapticStrength.OFF -> Unit
        HapticStrength.LIGHT -> predefined(EFFECT_CLICK, 20, 0.6f)
        HapticStrength.MEDIUM -> predefined(EFFECT_HEAVY_CLICK, 25, 0.9f)
        HapticStrength.STRONG -> thump()
    }

    /** A soft tap (pointer engaged, .soft). */
    fun soft() = when (prefs.hapticStrength) {
        HapticStrength.OFF -> Unit
        HapticStrength.LIGHT -> faint(6, 0.2f)
        HapticStrength.MEDIUM -> predefined(EFFECT_TICK, 12, 0.4f)
        HapticStrength.STRONG -> predefined(EFFECT_CLICK, 20, 0.6f)
    }

    /** A selection tick (timer arc minutes). */
    fun selection() = when (prefs.hapticStrength) {
        HapticStrength.OFF -> Unit
        HapticStrength.LIGHT -> faint(5, 0.15f)
        HapticStrength.MEDIUM -> predefined(EFFECT_TICK, 8, 0.3f)
        HapticStrength.STRONG -> predefined(EFFECT_CLICK, 20, 0.6f)
    }

    /**
     * The receiver's cursor snapped onto a button (Snap to Buttons). The old
     * Medium tick was too faint to notice mid-gesture, so it is now Light and
     * each level above it is firmer.
     */
    fun snap(strength: HapticStrength = prefs.snapHapticStrength) = when (strength) {
        HapticStrength.OFF -> Unit
        HapticStrength.LIGHT -> predefined(EFFECT_TICK, 8, 0.3f)
        HapticStrength.MEDIUM -> predefined(EFFECT_CLICK, 20, 0.6f)
        HapticStrength.STRONG -> predefined(EFFECT_HEAVY_CLICK, 25, 0.9f)
    }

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
