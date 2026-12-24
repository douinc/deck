package com.dou.deck.protocol

import org.junit.Assert.assertEquals
import org.junit.Test

class ReceiverKindTest {
    @Test
    fun tellsReceiversApart() {
        assertEquals(ReceiverKind.USB, ReceiverKind.of("Deck USB E67B", advertisesName = true))
        assertEquals(ReceiverKind.USB, ReceiverKind.of("Deck USB E67B", advertisesName = false))
        assertEquals(ReceiverKind.MAC, ReceiverKind.of("Donny's MacBook Pro", advertisesName = true))
        assertEquals(ReceiverKind.WINDOWS, ReceiverKind.of("DESKTOP-1234", advertisesName = false))
    }
}
