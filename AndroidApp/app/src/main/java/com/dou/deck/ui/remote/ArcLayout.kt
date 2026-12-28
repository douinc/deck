package com.dou.deck.ui.remote

import androidx.annotation.StringRes
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.CancelPresentation
import androidx.compose.material.icons.filled.Keyboard
import androidx.compose.material.icons.filled.LightMode
import androidx.compose.material.icons.filled.Mouse
import androidx.compose.material.icons.filled.NearMe
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Replay
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Slideshow
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.vector.ImageVector
import com.dou.deck.Handedness
import com.dou.deck.Prefs
import com.dou.deck.R
import java.util.Locale
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Geometry for controls laid out on arcs swept by the holding hand's thumb.
 * A port of `ArcLayout` in `ArcRemoteView.swift`, in pixels.
 *
 * The pivot sits just outside the bottom corner on the holding side, roughly
 * where the base of the thumb rests. Angles are measured at the pivot from
 * the bottom edge: 0° reaches straight across the screen, 90° straight up.
 */
class ArcLayout(val width: Float, val height: Float, val hand: Handedness, val margin: Float) {

    /** Scale reference: screen width, capped so the arcs fit short screens. */
    val unit: Float = min(width, height * 0.55f)

    val pivot = Offset(if (hand == Handedness.RIGHT) width + unit * 0.05f else -unit * 0.05f, height)

    val innerRadius = unit * ArcControl.Ring.INNER.radius   // Primary row: thumb at rest
    val outerRadius = unit * ArcControl.Ring.OUTER.radius   // Secondary row: thumb extended

    val timerRadius = outerRadius + (outerRadius - innerRadius) / PHI
    val readoutRadius = timerRadius + (timerRadius - outerRadius) / PHI

    /** The timer arc runs edge to edge: the angles where it meets the margins. */
    val timerStartDegrees: Double = max(25.0, degrees(acos(min(1.0, ((width + unit * 0.05f - margin) / timerRadius).toDouble()))))
    val timerEndDegrees: Double = degrees(acos(min(1.0, ((unit * 0.05f + margin) / timerRadius).toDouble())))

    val primaryDiameter = unit * 0.235f
    val secondaryDiameter = unit * 0.175f

    /** Top-left origin for a readout of the given size, its inner corner resting on the readout radius. */
    fun readoutOrigin(readoutWidth: Float, readoutHeight: Float, minTop: Float): Offset {
        val across = width + unit * 0.05f - margin - readoutWidth
        val reach = readoutRadius
        val up = if (across < reach) sqrt(reach * reach - across * across) else 0f
        val top = max(minTop, pivot.y - up - readoutHeight)
        return Offset(if (hand == Handedness.RIGHT) margin else width - margin - readoutWidth, top)
    }

    fun point(radius: Float, degrees: Double): Offset {
        val angle = Math.toRadians(degrees)
        val across = radius * cos(angle).toFloat()
        return Offset(
            if (hand == Handedness.RIGHT) pivot.x - across else pivot.x + across,
            pivot.y - radius * sin(angle).toFloat()
        )
    }

    /** Hand- and device-independent position: distance from the pivot in units, x across, y up. */
    fun normalized(point: Offset): Offset {
        val across = if (hand == Handedness.RIGHT) pivot.x - point.x else point.x - pivot.x
        return Offset(across / unit, (pivot.y - point.y) / unit)
    }

    fun point(normalized: Offset): Offset {
        val across = normalized.x * unit
        return Offset(
            if (hand == Handedness.RIGHT) pivot.x - across else pivot.x + across,
            pivot.y - normalized.y * unit
        )
    }

    /** Arc centered on the pivot, starting at the far (low-angle) end. */
    fun arc(radius: Float, from: Double, to: Double, steps: Int = 48): Path {
        val path = Path()
        for (step in 0..steps) {
            val p = point(radius, from + (to - from) * step / steps)
            if (step == 0) path.moveTo(p.x, p.y) else path.lineTo(p.x, p.y)
        }
        return path
    }

    /** Angle of `location` seen from the pivot, in this layout's convention. */
    fun degreesAt(location: Offset): Double {
        val across = if (hand == Handedness.RIGHT) pivot.x - location.x else location.x - pivot.x
        return degrees(kotlin.math.atan2((pivot.y - location.y).toDouble(), across.toDouble()))
    }

    fun distanceFromPivot(location: Offset): Float = (location - pivot).getDistance()

    companion object {
        /** Golden spacing: each step outward is the previous one divided by φ. */
        const val PHI = 1.618034f

        private fun degrees(radians: Double) = Math.toDegrees(radians)
    }
}

/** The buttons on the arcs. A port of `ArcControl`. */
enum class ArcControl(val raw: String, @param:StringRes val label: Int, val ring: Ring, val defaultDegrees: Double) {
    PREVIOUS("previous", R.string.previous, Ring.INNER, 23.0),
    NEXT("next", R.string.next, Ring.INNER, 49.0),
    POINTER("pointer", R.string.pointer, Ring.INNER, 75.0),
    RESET_TIMER("resetTimer", R.string.reset_timer, Ring.OUTER, 29.0),
    TOGGLE_TIMER("toggleTimer", R.string.start_timer, Ring.OUTER, 41.0),
    KEEP_AWAKE("keepAwake", R.string.keep_screen_on, Ring.OUTER, 53.0),
    SETTINGS("settings", R.string.settings, Ring.OUTER, 65.0),
    KEYBOARD("keyboard", R.string.keyboard, Ring.OUTER, 77.0),
    SCROLL("scroll", R.string.scroll, Ring.POCKET, 36.0),
    RIGHT_CLICK("rightClick", R.string.right_click, Ring.POCKET, 66.0),
    BLACK_SCREEN("blackScreen", R.string.black_screen, Ring.BASE, 20.0),
    START_SLIDESHOW("startSlideshow", R.string.start_slideshow, Ring.OUTER, 17.0),
    END_SLIDESHOW("endSlideshow", R.string.end_slideshow, Ring.OUTER, 6.0);

    /** `radius`: distance from the pivot, in units of [ArcLayout.unit]. */
    enum class Ring(val radius: Float) {
        /** One golden step inside the pocket. */
        BASE(0.70f / ArcLayout.PHI / ArcLayout.PHI),
        /** Inside the inner row, one golden step toward the thumb's base. */
        POCKET(0.70f / ArcLayout.PHI),
        INNER(0.70f),
        OUTER(1.08f)
    }

    /** Settings stays: it is always a way back into arranging. */
    val isRemovable: Boolean get() = this != SETTINGS

    /** Held rather than tapped, so a long press on them can't mean "arrange". */
    val isHeld: Boolean get() = this == POINTER || this == SCROLL

    /**
     * Acts the moment it is touched, so a slide changes without waiting for
     * the finger to lift. A long press would change it too: no arranging here.
     */
    val actsOnPress: Boolean get() = this == PREVIOUS || this == NEXT

    /** How the button appears in the list of hidden buttons. */
    val icon: ImageVector
        get() = when (this) {
            PREVIOUS -> Icons.AutoMirrored.Filled.KeyboardArrowLeft
            NEXT -> Icons.AutoMirrored.Filled.KeyboardArrowRight
            POINTER -> Icons.Filled.NearMe
            RESET_TIMER -> Icons.Filled.Replay
            TOGGLE_TIMER -> Icons.Filled.PlayArrow
            KEEP_AWAKE -> Icons.Filled.LightMode
            SETTINGS -> Icons.Filled.Settings
            KEYBOARD -> Icons.Filled.Keyboard
            SCROLL -> Icons.Filled.SwapVert
            RIGHT_CLICK -> Icons.Filled.Mouse
            BLACK_SCREEN -> Icons.Filled.VisibilityOff
            START_SLIDESHOW -> Icons.Filled.Slideshow
            END_SLIDESHOW -> Icons.Filled.CancelPresentation
        }

    companion object {
        /** Hidden until the user adds them from the Hidden row in arrange mode. */
        val OPTIONAL: Set<ArcControl> = setOf(RIGHT_CLICK, BLACK_SCREEN, START_SLIDESHOW, END_SLIDESHOW)

        fun from(raw: String) = entries.firstOrNull { it.raw == raw }

        fun decodeHidden(stored: Set<String>): Set<ArcControl> =
            stored.mapNotNull { from(it) }.filter { it.isRemovable }.toSet()

        fun encodeHidden(hidden: Set<ArcControl>): Set<String> = hidden.map { it.raw }.toSet()

        /**
         * The optional buttons that are shown. Stored apart from the hidden
         * ones, so an optional button that is new in an update stays out of a
         * saved layout.
         */
        fun encodeAdded(hidden: Set<ArcControl>): Set<String> = (OPTIONAL - hidden).map { it.raw }.toSet()

        /** "id=x,y;id=x,y", normalized positions (see ArcLayout.normalized). */
        fun decodePositions(stored: String): Map<ArcControl, Offset> {
            val result = HashMap<ArcControl, Offset>()
            stored.split(';').forEach { item ->
                val (key, value) = item.split('=').takeIf { it.size == 2 } ?: return@forEach
                val control = from(key) ?: return@forEach
                val numbers = value.split(',').mapNotNull { it.toFloatOrNull() }
                if (numbers.size == 2) result[control] = Offset(numbers[0], numbers[1])
            }
            return result
        }

        fun encodePositions(positions: Map<ArcControl, Offset>): String =
            positions.entries.joinToString(";") { (control, p) ->
                "${control.raw}=${String.format(Locale.ROOT, "%.4f", p.x)},${String.format(Locale.ROOT, "%.4f", p.y)}"
            }

        /** "id=1.25;id=0.8", relative to the button's normal size. */
        fun decodeSizes(stored: String): Map<ArcControl, Float> =
            stored.split(';').mapNotNull { item ->
                val (key, value) = item.split('=').takeIf { it.size == 2 } ?: return@mapNotNull null
                val size = value.toFloatOrNull()?.takeIf { it.isFinite() } ?: return@mapNotNull null
                from(key)?.let { it to size.coerceIn(ArcArrangement.SIZE_RANGE) }
            }.toMap()

        fun encodeSizes(sizes: Map<ArcControl, Float>): String =
            sizes.entries.joinToString(";") { (control, size) -> "${control.raw}=${String.format(Locale.ROOT, "%.3f", size)}" }
    }
}

/**
 * The user's own layout: which button is the main one, where each button
 * sits, how big it is and which are hidden. Edited in arrange mode and in
 * Settings → Buttons. A port of `ArcArrangement.swift`.
 */
data class ArcArrangement(
    /** The largest, white button, under the resting thumb. */
    val main: ArcControl = ArcControl.POINTER,
    /** Normalized positions of the buttons that were moved, see [ArcLayout.normalized]. */
    val positions: Map<ArcControl, Offset> = emptyMap(),
    /** Size relative to the button's normal size; absent means 1. */
    val sizes: Map<ArcControl, Float> = emptyMap(),
    /** Optional buttons start here, until the user adds them. */
    val hidden: Set<ArcControl> = ArcControl.OPTIONAL
) {
    val isCustomized: Boolean get() = this != ArcArrangement()

    /**
     * The main button takes Next's place in the middle of the inner row, and
     * Next moves to where the main button would have been.
     */
    private fun slotOf(control: ArcControl): ArcControl = when (control) {
        main -> ArcControl.NEXT
        ArcControl.NEXT -> main
        else -> control
    }

    fun normalizedPosition(control: ArcControl): Offset {
        positions[control]?.let { return it }
        val slot = slotOf(control)
        val angle = Math.toRadians(slot.defaultDegrees)
        return Offset(slot.ring.radius * cos(angle).toFloat(), slot.ring.radius * sin(angle).toFloat())
    }

    fun sizeOf(control: ArcControl): Float = sizes[control] ?: 1f

    /** In pixels, like the layout. */
    fun diameter(control: ArcControl, layout: ArcLayout): Float =
        (if (control == main) layout.primaryDiameter else layout.secondaryDiameter) * sizeOf(control)

    fun withPosition(control: ArcControl, position: Offset) = copy(positions = positions + (control to position))

    fun withSize(control: ArcControl, size: Float): ArcArrangement {
        val clamped = size.coerceIn(SIZE_RANGE)
        return copy(sizes = if (abs(clamped - 1f) < 0.01f) sizes - control else sizes + (control to clamped))
    }

    /** The new main button trades places with the old one. */
    fun withMain(control: ArcControl): ArcArrangement {
        val shown = hidden - control
        if (control == main) return copy(hidden = shown)
        // Arranged by hand: pin everything, so only the two buttons move
        val moved = if (positions.isEmpty()) positions else
            ArcControl.entries.associateWith { normalizedPosition(it) } +
                (control to normalizedPosition(main)) + (main to normalizedPosition(control))
        return copy(main = control, positions = moved, hidden = shown)
    }

    fun save(prefs: Prefs) {
        prefs.arcMainButton = main.raw
        prefs.arcPositions = ArcControl.encodePositions(positions)
        prefs.arcSizes = ArcControl.encodeSizes(sizes)
        prefs.hiddenControls = ArcControl.encodeHidden(hidden)
        prefs.addedControls = ArcControl.encodeAdded(hidden)
    }

    companion object {
        /** From easy to tuck away but still a comfortable target, up to one that fills the thumb's reach. */
        val SIZE_RANGE = 0.7f..1.6f

        fun load(prefs: Prefs) =
            decode(prefs.arcMainButton, prefs.arcPositions, prefs.arcSizes, prefs.hiddenControls, prefs.addedControls)

        fun decode(main: String, positions: String, sizes: String, hidden: Set<String>, added: Set<String>): ArcArrangement {
            val stored = ArcArrangement(
                ArcControl.from(main) ?: ArcControl.POINTER,
                ArcControl.decodePositions(positions),
                ArcControl.decodeSizes(sizes),
                ArcControl.decodeHidden(hidden) + ArcControl.OPTIONAL.filter { it.raw !in added }
            )
            // Arranged before there was a choice of main button: keep that
            // layout as it was, with the newer button waiting under Hidden.
            return if (main.isEmpty() && stored.positions.isNotEmpty())
                stored.copy(main = ArcControl.NEXT, hidden = stored.hidden + ArcControl.KEEP_AWAKE)
            else stored
        }
    }
}
