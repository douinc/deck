package com.dou.deck.protocol

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.util.Locale

class PointerMessageTest {
    private val savedLocale = Locale.getDefault()

    @After fun restoreLocale() = Locale.setDefault(savedLocale)

    @Test fun moveUsesOneDecimal() {
        assertEquals("ptr:m:3.5,-1.0", PointerMessage.Move(3.5, -1.0).wireString)
        assertEquals("ptr:m:0.1,12.3", PointerMessage.Move(0.12, 12.34).wireString)
    }

    @Test fun moveIgnoresCommaDecimalLocales() {
        Locale.setDefault(Locale.GERMANY)
        assertEquals("ptr:m:3.5,-1.0", PointerMessage.Move(3.5, -1.0).wireString)
        assertEquals("ptr:sc:-2.5,40.0", PointerMessage.Scroll(-2.5, 40.0).wireString)
    }

    @Test fun wholeNumbersFallback() {
        assertEquals("ptr:m:4,-1", PointerMessage.Move(3.6, -1.2).wholeWireString)
        assertEquals("ptr:sc:10,0", PointerMessage.Scroll(10.0, 0.2).wholeWireString)
    }

    @Test fun numbersAlwaysMatchTheWireGrammar() {
        val values = listOf(0.0, -0.04, 3.55, -1234.56, 1e20, -1e-9, Double.NaN, Double.POSITIVE_INFINITY)
        for (v in values) {
            for (wire in listOf(PointerMessage.Move(v, -v).wireString, PointerMessage.Scroll(v, v).wholeWireString)) {
                val numbers = wire.substringAfterLast(':').split(',')
                numbers.forEach { assert(PointerMessage.NUMBER.matches(it)) { "$it in $wire" } }
            }
        }
        assertEquals("ptr:m:0.0,0.0", PointerMessage.Move(Double.NaN, Double.NEGATIVE_INFINITY).wireString)
    }

    @Test fun otherMessages() {
        assertEquals("ptr:click", PointerMessage.Click.wireString)
        assertEquals("ptr:rclick", PointerMessage.RightClick.wireString)
        assertEquals("ptr:spot:1", PointerMessage.Spotlight(true).wireString)
        assertEquals("ptr:spot:0", PointerMessage.Spotlight(false).wireString)
        assertEquals("ptr:snap:1", PointerMessage.Snap(true).wireString)
        assertEquals("ptr:snap:0", PointerMessage.Snap(false).wireString)
        assertEquals("ptr:pull:light", PointerMessage.Strength(SnapStrength.LIGHT).wireString)
        assertEquals("ptr:pull:strong", PointerMessage.Strength(SnapStrength.STRONG).wireString)
        assertEquals(null, PointerMessage.parse("ptr:pull:max"))
    }

    @Test fun roundTrips() {
        val messages = listOf(
            PointerMessage.Move(3.5, -1.0), PointerMessage.Scroll(0.0, 12.5), PointerMessage.Click, PointerMessage.RightClick,
            PointerMessage.Press, PointerMessage.Hold, PointerMessage.Release,
            PointerMessage.Spotlight(true), PointerMessage.Snap(false),
            PointerMessage.Strength(SnapStrength.MEDIUM)
        )
        for (message in messages) assertEquals(message, PointerMessage.parse(message.wireString))
    }

    @Test fun rejectsGarbage() {
        assertNull(PointerMessage.parse("next"))
        assertNull(PointerMessage.parse("ptr:m:1"))
        assertNull(PointerMessage.parse("ptr:x:1,2"))
        assertNull(PointerMessage.parse("ptr:m:a,b"))
        assertNull(PointerMessage.parse("ptr:m:1e3,2"))
        assertNull(PointerMessage.parse("ptr:m:NaN,2"))
        assertNull(PointerMessage.parse("ptr:m:1,,2"))
        assertNull(PointerMessage.parse("ptr:m:+1,2"))
    }

    @Test fun commandsMatchSwiftRawValues() {
        assertEquals(
            listOf("next", "previous", "start", "end", "black", "keepalive", "keepalive_ack"),
            RemoteCommand.entries.map { it.wire }
        )
        assertEquals(RemoteCommand.KEEPALIVE_ACK, RemoteCommand.fromWire("keepalive_ack"))
    }
}
