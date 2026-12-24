package com.dou.deck.timer

import com.dou.deck.ui.remote.snapMinutes
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TimerAlertTest {
    @Test
    fun `a 90 minute session buzzes at halfway, the end and every 30 s after`() {
        val total = 90 * 60L
        val alerts = (1..total + 65).mapNotNull { now -> alertBetween(now - 1, now, total)?.let { now to it } }
        assertEquals(
            listOf(
                2700L to TimerAlert.HALFWAY, 5400L to TimerAlert.END,
                5430L to TimerAlert.OVERTIME, 5460L to TimerAlert.OVERTIME
            ),
            alerts
        )
    }

    @Test
    fun `marks passed while the phone slept still buzz once`() {
        assertEquals(TimerAlert.HALFWAY, alertBetween(100, 400, 600))
        assertEquals(TimerAlert.END, alertBetween(100, 610, 600))
        assertNull(alertBetween(100, 200, null))
    }

    @Test
    fun `the arc reaches 90 minutes and catches multiples of five`() {
        assertEquals(0, snapMinutes(0.0))
        assertEquals(90, snapMinutes(90.0))
        assertEquals(45, snapMinutes(44.3))
        assertEquals(1, snapMinutes(1.0))
        assertEquals(18, snapMinutes(18.1))
        assertEquals((0..90).toList(), (0..90).map { snapMinutes(it.toDouble()) })
    }
}
