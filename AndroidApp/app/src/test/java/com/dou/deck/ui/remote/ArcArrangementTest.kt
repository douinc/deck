package com.dou.deck.ui.remote

import androidx.compose.ui.geometry.Offset
import com.dou.deck.Handedness
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.hypot

class ArcArrangementTest {
    private val layout = ArcLayout(1080f, 2000f, Handedness.RIGHT, 66f)

    private fun assertSame(expected: Offset, actual: Offset) {
        assertEquals(expected.x, actual.x, 0.001f)
        assertEquals(expected.y, actual.y, 0.001f)
    }

    @Test
    fun `pointer is the largest button by default, between previous and next`() {
        val arrangement = ArcArrangement()
        assertEquals(ArcControl.POINTER, arrangement.main)
        val largest = ArcControl.entries.maxBy { arrangement.diameter(it, layout) }
        assertEquals(ArcControl.POINTER, largest)
        val across = { control: ArcControl -> arrangement.normalizedPosition(control).x }
        assertTrue(across(ArcControl.PREVIOUS) > across(ArcControl.POINTER))
        assertTrue(across(ArcControl.POINTER) > across(ArcControl.NEXT))
    }

    @Test
    fun `no default layout overlaps, whichever button is main`() {
        for (main in ArcControl.entries) {
            val arrangement = ArcArrangement().withMain(main)
            for (a in ArcControl.entries) for (b in ArcControl.entries) {
                if (a >= b) continue
                val p = layout.point(arrangement.normalizedPosition(a))
                val q = layout.point(arrangement.normalizedPosition(b))
                val gap = hypot(p.x - q.x, p.y - q.y) - (arrangement.diameter(a, layout) + arrangement.diameter(b, layout)) / 2
                assertTrue("$a and $b overlap by ${-gap} with main $main", gap > 0)
            }
        }
    }

    @Test
    fun `changing the main button of a hand-made layout only swaps two buttons`() {
        val before = ArcArrangement().withPosition(ArcControl.SCROLL, Offset(0.5f, 1.4f))
        val after = before.withMain(ArcControl.SCROLL)
        assertSame(before.normalizedPosition(ArcControl.POINTER), after.normalizedPosition(ArcControl.SCROLL))
        assertSame(before.normalizedPosition(ArcControl.SCROLL), after.normalizedPosition(ArcControl.POINTER))
        for (control in ArcControl.entries - ArcControl.SCROLL - ArcControl.POINTER) {
            assertSame(before.normalizedPosition(control), after.normalizedPosition(control))
        }
    }

    @Test
    fun `a hidden button is shown again when it becomes the main one`() {
        val arrangement = ArcArrangement(hidden = setOf(ArcControl.NEXT, ArcControl.KEYBOARD)).withMain(ArcControl.NEXT)
        assertEquals(setOf(ArcControl.KEYBOARD), arrangement.hidden)
    }

    @Test
    fun `sizes are clamped, and normal size is not stored`() {
        val big = ArcArrangement().withSize(ArcControl.NEXT, 9f)
        assertEquals(1.6f, big.sizeOf(ArcControl.NEXT), 0.001f)
        assertFalse(big.withSize(ArcControl.NEXT, 1f).isCustomized)
    }

    @Test
    fun `a layout from before the main button choice keeps Next as main`() {
        val old = ArcArrangement.decode(main = "", positions = "next=0.5000,0.5000", sizes = "", hidden = setOf("scroll"), added = emptySet())
        assertEquals(ArcControl.NEXT, old.main)
        assertEquals(setOf(ArcControl.SCROLL, ArcControl.KEEP_AWAKE) + ArcControl.OPTIONAL, old.hidden)
        // Someone who never arranged anything gets the new default
        assertEquals(ArcControl.POINTER, ArcArrangement.decode("", "", "", emptySet(), emptySet()).main)
    }

    @Test
    fun `an optional button stays hidden until the user adds it, also in a saved layout`() {
        val fresh = ArcArrangement.decode("", "", "", emptySet(), emptySet())
        assertEquals(ArcArrangement(), fresh)
        assertFalse(fresh.isCustomized)
        assertTrue(ArcControl.RIGHT_CLICK in fresh.hidden)

        val saved = ArcArrangement.decode("next", "next=0.5,0.5", "", setOf("scroll"), emptySet())
        assertEquals(setOf(ArcControl.SCROLL) + ArcControl.OPTIONAL, saved.hidden)

        val shown = saved.copy(hidden = saved.hidden - ArcControl.RIGHT_CLICK)
        val reloaded = ArcArrangement.decode(
            "next", "next=0.5,0.5", "", ArcControl.encodeHidden(shown.hidden), ArcControl.encodeAdded(shown.hidden)
        )
        assertEquals(shown, reloaded)
    }

    @Test
    fun `sizes survive storage and bad entries are ignored`() {
        val sizes = mapOf(ArcControl.NEXT to 1.25f, ArcControl.SCROLL to 0.8f)
        assertEquals(sizes, ArcControl.decodeSizes(ArcControl.encodeSizes(sizes)))
        assertEquals(mapOf(ArcControl.NEXT to 1.6f), ArcControl.decodeSizes("next=50;bogus=1;scroll=NaN;pointer=;;"))
    }
}
