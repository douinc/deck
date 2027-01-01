package com.dou.deck.protocol

import androidx.annotation.StringRes
import com.dou.deck.R
import java.util.Locale

/** How hard Snap to Buttons pulls. Mirrors `SnapStrength` in Swift. */
enum class SnapStrength(val raw: String, @param:StringRes val label: Int) {
    LIGHT("light", R.string.light), MEDIUM("medium", R.string.medium), STRONG("strong", R.string.strong);

    companion object {
        const val STORAGE_KEY = "pointerSnapStrength"
        fun from(raw: String?): SnapStrength = entries.firstOrNull { it.raw == raw } ?: MEDIUM
    }
}

/**
 * `ptr:` messages. Mirrors `PointerMessage` in Swift.
 * Numbers always use `.` as the decimal separator (Locale.ROOT).
 */
sealed class PointerMessage {
    /** Relative cursor motion in points, y grows downward. */
    data class Move(val dx: Double, val dy: Double) : PointerMessage()
    /** Left click at the cursor. */
    data object Click : PointerMessage()
    /** Right click at the cursor. Receivers up to 2.4.0 ignore it. */
    data object RightClick : PointerMessage()
    /** Left button down, for a drag. Receivers up to 2.5.0 ignore this and the next two. */
    data object Press : PointerMessage()
    /** Still down: re-sent as a heartbeat, or the receiver lets go. */
    data object Hold : PointerMessage()
    /** Left button up. */
    data object Release : PointerMessage()
    /** Move the content under the cursor by this many points, y grows downward. */
    data class Scroll(val dx: Double, val dy: Double) : PointerMessage()
    /** Dim the receiver's screens around the cursor; re-sent as a heartbeat while on. */
    data class Spotlight(val on: Boolean) : PointerMessage()
    /** Pull the cursor toward nearby clickable elements; sent as each hold begins. */
    data class Snap(val on: Boolean) : PointerMessage()
    /** How hard the snap pulls; sent just before `Snap(true)`. Older receivers ignore it. */
    data class Strength(val strength: SnapStrength) : PointerMessage()

    val wireString: String
        get() = when (this) {
            is Move -> "${PREFIX}m:${format1(dx)},${format1(dy)}"
            Click -> "${PREFIX}click"
            RightClick -> "${PREFIX}rclick"
            Press -> "${PREFIX}down"
            Hold -> "${PREFIX}hold"
            Release -> "${PREFIX}up"
            is Scroll -> "${PREFIX}sc:${format1(dx)},${format1(dy)}"
            is Spotlight -> "${PREFIX}spot:${if (on) 1 else 0}"
            is Snap -> "${PREFIX}snap:${if (on) 1 else 0}"
            is Strength -> "${PREFIX}pull:${strength.raw}"
        }

    /**
     * The same message in whole points, for the smallest packets: what a
     * sender falls back to when one decimal place doesn't fit.
     */
    val wholeWireString: String
        get() = when (this) {
            is Move -> "${PREFIX}m:${format0(dx)},${format0(dy)}"
            is Scroll -> "${PREFIX}sc:${format0(dx)},${format0(dy)}"
            else -> wireString
        }

    companion object {
        // Receiver → remote notification, never sent as a pointer command.
        const val SNAPPED = "ptr:snapped"
        const val PREFIX = "ptr:"

        /** Wire numbers must match this (wiki/Protocol.md): no exponent, no NaN or infinity. */
        val NUMBER = Regex("-?\\d+(\\.\\d+)?")

        /** NaN and infinities have no wire form: send them as 0. */
        private fun finite(value: Double): Double = if (value.isFinite()) value else 0.0

        fun format1(value: Double): String = String.format(Locale.ROOT, "%.1f", finite(value))
        fun format0(value: Double): String = String.format(Locale.ROOT, "%.0f", finite(value))

        fun parse(wire: String): PointerMessage? {
            if (!wire.startsWith(PREFIX)) return null
            val body = wire.substring(PREFIX.length)
            when (body) {
                "click" -> return Click
                "rclick" -> return RightClick
                "down" -> return Press
                "hold" -> return Hold
                "up" -> return Release
                "spot:1" -> return Spotlight(true)
                "spot:0" -> return Spotlight(false)
                "snap:1" -> return Snap(true)
                "snap:0" -> return Snap(false)
            }
            if (body.startsWith("pull:")) {
                return SnapStrength.entries.firstOrNull { it.raw == body.substring(5) }?.let(::Strength)
            }
            val isScroll = body.startsWith("sc:")
            if (!isScroll && !body.startsWith("m:")) return null
            val parts = body.substring(if (isScroll) 3 else 2).split(',')
            if (parts.size != 2) return null
            if (!parts.all { NUMBER.matches(it) }) return null
            val dx = parts[0].toDoubleOrNull() ?: return null
            val dy = parts[1].toDoubleOrNull() ?: return null
            return if (isScroll) Scroll(dx, dy) else Move(dx, dy)
        }
    }
}
