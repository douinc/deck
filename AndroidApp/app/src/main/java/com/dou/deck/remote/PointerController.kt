package com.dou.deck.remote

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.dou.deck.PointerMode
import com.dou.deck.Prefs
import com.dou.deck.protocol.PointerMessage
import com.dou.deck.protocol.SnapStrength
import com.dou.deck.timer.Haptics
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Moves the receiver's cursor while the pointer button is held. A port of
 * `PointerController.swift` with the same tuning.
 *
 * - Aim: the phone's rotation (gyroscope + gravity) drives the cursor.
 * - Trackpad: the thumb slides from the button across the screen.
 * - Quick tap: left click, in either mode.
 */
class PointerController(context: Context, private val prefs: Prefs, private val haptics: Haptics) : SensorEventListener {

    /** True while the pointer button is pressed. */
    var isActive by mutableStateOf(false); private set

    /** Where pointer messages go. */
    var send: ((PointerMessage) -> Unit)? = null

    private val sensors = context.getSystemService(SensorManager::class.java)
    private val gyroscope: Sensor? = sensors?.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
    private val gravitySensor: Sensor? = sensors?.getDefaultSensor(Sensor.TYPE_GRAVITY)
        ?: sensors?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)

    val hasGyroscope: Boolean get() = gyroscope != null

    private val main = Handler(Looper.getMainLooper())

    // MARK: - State
    private var pressStart = 0L
    private var tracking = false
    private var spotlight = false
    private var snap = false
    private var snapStrength = SnapStrength.MEDIUM
    private var lastSpotlightPing = 0L
    private var gain = BASE_GAIN
    private var mode = PointerMode.AIM
    private var sensitivity = 1.0
    private var lastTx = 0f
    private var lastTy = 0f
    private var lastDragTime = -1L
    private var smoothedYaw = 0.0
    private var smoothedPitch = 0.0
    private var turnedYaw = 0.0     // Since the press began
    private var turnedPitch = 0.0
    private var pendingDx = 0.0     // Travel too small to send yet
    private var pendingDy = 0.0
    private var lastGyroTimestamp = 0L

    // Unit vector pointing down, device frame (iOS CMDeviceMotion.gravity convention)
    private var gx = 0.0
    private var gy = 0.0
    private var gz = -1.0

    // MARK: - Button events

    fun pressBegan() {
        if (isActive) return
        isActive = true
        pressStart = SystemClock.uptimeMillis()
        tracking = false
        smoothedYaw = 0.0
        smoothedPitch = 0.0
        turnedYaw = 0.0
        turnedPitch = 0.0
        pendingDx = 0.0
        pendingDy = 0.0
        sensitivity = prefs.pointerSensitivity.takeIf { it > 0 } ?: 1.0
        gain = BASE_GAIN * sensitivity
        spotlight = prefs.pointerSpotlight
        snap = prefs.pointerSnap
        snapStrength = prefs.snapStrength
        mode = prefs.pointerMode
        lastTx = 0f
        lastTy = 0f
        lastDragTime = -1L

        when (mode) {
            PointerMode.AIM -> startMotion()
            PointerMode.TRACKPAD -> startHoldTimer()
        }
    }

    fun pressEnded() {
        if (!isActive) return
        isActive = false
        val held = SystemClock.uptimeMillis() - pressStart
        val isTap = when (mode) {
            PointerMode.AIM -> !tracking && held < TAP_THRESHOLD
            PointerMode.TRACKPAD -> !tracking && held < TRACKPAD_TAP_THRESHOLD
        }
        stopTracking()
        if (isTap) {
            send?.invoke(PointerMessage.Click)
            haptics.rigid()
        }
    }

    /** Stops tracking without clicking (screen left, app backgrounded). */
    fun cancel() {
        isActive = false
        stopTracking()
    }

    fun didSnap() {
        if (isActive && tracking && snap) haptics.snap()
    }

    private fun beginTracking() {
        tracking = true
        lastSpotlightPing = SystemClock.uptimeMillis()
        haptics.soft()
        // Every hold says which it wants, so turning the setting off reaches
        // the receiver too, and one that just reconnected learns it. The
        // strength goes first; older receivers ignore it and keep Medium.
        if (snap) send?.invoke(PointerMessage.Strength(snapStrength))
        send?.invoke(PointerMessage.Snap(snap))
        if (spotlight) send?.invoke(PointerMessage.Spotlight(true))
    }

    private fun stopTracking() {
        sensors?.unregisterListener(this)
        main.removeCallbacks(holdTick)
        if (tracking && spotlight) send?.invoke(PointerMessage.Spotlight(false))
        tracking = false
    }

    // MARK: - Trackpad

    /**
     * The thumb moved while holding the pointer button. `tx`/`ty` are its
     * total travel since the press began, in dp; ignored outside trackpad mode.
     */
    fun dragChanged(tx: Float, ty: Float, timeMillis: Long) {
        if (!isActive || mode != PointerMode.TRACKPAD) return
        val dx = (tx - lastTx).toDouble()
        val dy = (ty - lastTy).toDouble()
        val elapsed = if (lastDragTime >= 0) (timeMillis - lastDragTime) / 1000.0 else UPDATE_INTERVAL
        lastTx = tx
        lastTy = ty
        lastDragTime = timeMillis

        if (!tracking) {
            // A tap wobbles a little: wait for real travel, then start from
            // here so the cursor doesn't jump by the distance already covered.
            if (hypot(tx, ty) < TRACKPAD_SLOP) return
            beginTracking()
            return
        }

        val distance = sqrt(dx * dx + dy * dy)
        if (distance <= 0) return
        // Slow travel is precise; a quick swipe carries the cursor further
        val speed = distance / max(elapsed, 1.0 / 240.0)
        val boost = 1 + min(speed / TRACKPAD_BOOST_SPEED, TRACKPAD_MAX_BOOST)
        val scale = TRACKPAD_GAIN * sensitivity * boost
        send?.invoke(PointerMessage.Move(dx * scale, dy * scale))
    }

    /**
     * A resting thumb sends nothing, so in trackpad mode a timer turns a still
     * hold into tracking and keeps the spotlight alive between moves.
     */
    private val holdTick = object : Runnable {
        override fun run() {
            if (!isActive) return
            if (!tracking) beginTracking() else if (spotlight) send?.invoke(PointerMessage.Spotlight(true))
            main.postDelayed(this, 500)
        }
    }

    private fun startHoldTimer() {
        main.removeCallbacks(holdTick)
        main.postDelayed(holdTick, 500)
    }

    // MARK: - Motion

    private fun startMotion() {
        val sensors = sensors ?: return
        val gyroscope = gyroscope ?: return
        lastGyroTimestamp = 0L
        gravitySensor?.let { sensors.registerListener(this, it, SAMPLING_US) }
        sensors.registerListener(this, gyroscope, SAMPLING_US)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    override fun onSensorChanged(event: SensorEvent) {
        when (event.sensor.type) {
            Sensor.TYPE_GRAVITY, Sensor.TYPE_ACCELEROMETER -> {
                // Android reports the reaction to gravity (up); iOS's gravity points down.
                val x = -event.values[0].toDouble()
                val y = -event.values[1].toDouble()
                val z = -event.values[2].toDouble()
                val norm = sqrt(x * x + y * y + z * z)
                if (norm < 0.1) return
                val k = if (event.sensor.type == Sensor.TYPE_ACCELEROMETER) 0.1 else 1.0   // Low-pass raw acceleration
                gx += (x / norm - gx) * k
                gy += (y / norm - gy) * k
                gz += (z / norm - gz) * k
            }
            Sensor.TYPE_GYROSCOPE -> {
                val dt = if (lastGyroTimestamp == 0L) UPDATE_INTERVAL
                else ((event.timestamp - lastGyroTimestamp) / 1e9).coerceIn(0.001, 0.05)
                lastGyroTimestamp = event.timestamp
                handleRotation(event.values[0].toDouble(), event.values[1].toDouble(), event.values[2].toDouble(), dt)
            }
        }
    }

    private fun handleRotation(wx: Double, wy: Double, wz: Double, dt: Double) {
        if (!isActive) return
        // Horizontal: rotation about the world's vertical axis, so it works
        // whether the phone is held flat like a remote or upright.
        val yawRate = wx * gx + wy * gy + wz * gz

        // Vertical: rotation about the horizontal axis perpendicular to the
        // phone's long edge. Falls back to the device x-axis when the phone
        // points straight up/down and that axis is undefined.
        val lateral = sqrt(gx * gx + gz * gz)
        val pitchRate = if (lateral > 0.2) (-gz * wx + gx * wz) / lateral else wx

        smoothedYaw = smoothedYaw * SMOOTHING + yawRate * (1 - SMOOTHING)
        smoothedPitch = smoothedPitch * SMOOTHING + pitchRate * (1 - SMOOTHING)

        val now = SystemClock.uptimeMillis()
        if (!tracking) {
            // Ignore motion until the press is clearly a hold, so a tap-to-click
            // doesn't nudge the cursor off its target. A real turn says so
            // before the time is up; the cursor starts from there.
            turnedYaw += yawRate * dt
            turnedPitch += pitchRate * dt
            if (hypot(turnedYaw, turnedPitch) < AIM_SLOP && now - pressStart < TAP_THRESHOLD) return
            beginTracking()
        }

        // Heartbeat twice a second: the receiver lifts the spotlight on its own
        // if these stop, so a dropped connection can't leave the screen dimmed.
        if (spotlight && now - lastSpotlightPing >= 500) {
            lastSpotlightPing = now
            send?.invoke(PointerMessage.Spotlight(true))
        }

        val yaw = if (abs(smoothedYaw) > DEADZONE) smoothedYaw else 0.0
        val pitch = if (abs(smoothedPitch) > DEADZONE) smoothedPitch else 0.0

        // Turning right moves the cursor right; tilting up moves it up.
        pendingDx += yaw * dt * gain
        pendingDy -= pitch * dt * gain
        if (abs(pendingDx) < 0.1 && abs(pendingDy) < 0.1) return
        send?.invoke(PointerMessage.Move(pendingDx, pendingDy))
        pendingDx = 0.0
        pendingDy = 0.0
    }

    private companion object {
        const val UPDATE_INTERVAL = 1.0 / 100.0
        const val SAMPLING_US = 10_000
        const val TAP_THRESHOLD = 180L           // Shorter presses are clicks (ms)
        const val AIM_SLOP = 0.035               // Radians (2°) of turning that make a press a hold sooner
        const val BASE_GAIN = 1800.0             // Points of cursor travel per radian
        const val DEADZONE = 0.015               // rad/s, hides hand tremor
        const val SMOOTHING = 0.5                // 0 = raw, 1 = frozen

        const val TRACKPAD_TAP_THRESHOLD = 300L  // A still press this short is a click (ms)
        const val TRACKPAD_SLOP = 3f             // dp of travel before the cursor follows
        const val TRACKPAD_GAIN = 1.5            // Cursor points per dp of slow thumb travel
        const val TRACKPAD_BOOST_SPEED = 500.0   // Thumb speed (dp/s) that doubles the gain
        const val TRACKPAD_MAX_BOOST = 2.5       // A fast swipe crosses the receiver's screen
    }
}

/**
 * Scrolls the receiver while the scroll button is held and the thumb slides
 * away from it. Content follows the thumb. A port of `ScrollController`.
 *
 * A double tap locks scrolling on: the whole screen then feeds the same press
 * and drag events, until another double tap or a still long press unlocks it.
 */
class ScrollController(private val haptics: Haptics) {
    /** True while the scroll button (or the locked screen) is pressed. */
    var isActive by mutableStateOf(false); private set
    /** True while the whole screen scrolls. */
    var isLocked by mutableStateOf(false); private set
    /** True while a still press on the locked screen counts toward unlocking. */
    var isUnlocking by mutableStateOf(false); private set
    var send: ((PointerMessage) -> Unit)? = null

    private var engaged = false
    private var lastTx = 0f
    private var lastTy = 0f
    private var lastDragTime = -1L
    private var pressStart = 0L
    private var lastTap: Long? = null
    private val main = Handler(Looper.getMainLooper())
    private val unlockTick = Runnable { if (isActive && !engaged) unlock() }

    fun pressBegan() {
        if (isActive) return
        isActive = true
        engaged = false
        lastTx = 0f
        lastTy = 0f
        lastDragTime = -1L
        pressStart = SystemClock.uptimeMillis()
        if (isLocked) {
            isUnlocking = true
            main.postDelayed(unlockTick, UNLOCK_HOLD_MS)
        }
    }

    fun pressEnded() {
        if (!isActive) return
        val now = SystemClock.uptimeMillis()
        val isTap = !engaged && now - pressStart < TAP_MS
        val previousTap = lastTap
        cancel()

        if (!isTap) return
        if (previousTap != null && now - previousTap < DOUBLE_TAP_MS) {
            if (isLocked) unlock() else lock()
        } else {
            lastTap = now
        }
    }

    /** Ends the press without counting it as a tap (gesture torn down, app paused). */
    fun cancel() {
        isActive = false
        lastTap = null
        endUnlocking()
    }

    // MARK: - Lock

    fun lock() {
        if (isLocked) return
        cancel()
        isLocked = true
        haptics.impact()
    }

    /** `quietly` skips the haptic, for when the remote is going away. */
    fun unlock(quietly: Boolean = false) {
        cancel()
        if (!isLocked) return
        isLocked = false
        if (!quietly) haptics.rigid()
    }

    private fun endUnlocking() {
        main.removeCallbacks(unlockTick)
        isUnlocking = false
    }

    /** `tx`/`ty`: the thumb's total travel since the press began, in dp. */
    fun dragChanged(tx: Float, ty: Float, timeMillis: Long) {
        if (!isActive) return
        var dx = (tx - lastTx).toDouble()
        var dy = (ty - lastTy).toDouble()
        val elapsed = if (lastDragTime >= 0) (timeMillis - lastDragTime) / 1000.0 else 1.0 / 60.0
        lastTx = tx
        lastTy = ty
        lastDragTime = timeMillis

        if (!engaged) {
            if (hypot(tx, ty) < SLOP) return
            engaged = true
            endUnlocking()
            haptics.soft()
            return
        }

        // A thumb never travels dead straight: keep a vertical scroll vertical
        if (abs(dx) < abs(dy) * AXIS_LOCK) dx = 0.0
        if (abs(dy) < abs(dx) * AXIS_LOCK) dy = 0.0

        val distance = sqrt(dx * dx + dy * dy)
        if (distance <= 0) return
        val speed = distance / max(elapsed, 1.0 / 240.0)
        val scale = GAIN * (1 + min(speed / BOOST_SPEED, MAX_BOOST))
        send?.invoke(PointerMessage.Scroll(dx * scale, dy * scale))
    }

    companion object {
        /** How long a still press takes to unlock. */
        const val UNLOCK_HOLD_MS = 700L

        private const val TAP_MS = 250L          // A still press this short is a tap
        private const val DOUBLE_TAP_MS = 400L   // From the end of one tap to the end of the next
        private const val SLOP = 5f
        private const val GAIN = 2.0
        private const val BOOST_SPEED = 500.0
        private const val MAX_BOOST = 3.0
        private const val AXIS_LOCK = 0.5
    }
}
