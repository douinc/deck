package com.dou.deck.protocol

import com.dou.deck.connection.SavedReceivers
import org.junit.Assert.assertEquals
import org.junit.Test

class SavedReceiversTest {
    private val hall = "Deck USB 3F2A"
    private val lab = "Deck USB 91C0"

    @Test
    fun `a nickname replaces the name on screen and can be cleared`() {
        val saved = SavedReceivers().naming(hall, "  Main hall ")
        assertEquals("Main hall", saved.title(hall))
        assertEquals(lab, saved.title(lab))
        assertEquals(hall, saved.naming(hall, " ").title(hall))
    }

    @Test
    fun `connecting again keeps the nickname`() {
        val saved = SavedReceivers().naming(hall, "Main hall").remembering(hall).remembering(lab)
        assertEquals(mapOf(hall to "Main hall", lab to ""), saved.nicknames)
        assertEquals(setOf(lab), saved.forgetting(hall).nicknames.keys)
    }

    @Test
    fun `names survive storage`() {
        val saved = SavedReceivers().naming(hall, "대강당 = A; B").withIcon(lab, "🎤")
        assertEquals(saved, SavedReceivers.decode(saved.encodeNicknames(), saved.encodeIcons()))
        assertEquals(SavedReceivers(), SavedReceivers.decode(setOf("broken"), setOf("broken")))
    }

    @Test
    fun `an icon keeps the receiver and leaves with it`() {
        val saved = SavedReceivers().withIcon(hall, "🎤")
        assertEquals(mapOf(hall to ""), saved.nicknames)
        assertEquals(emptyMap<String, String>(), saved.withIcon(hall, null).icons)
        assertEquals(SavedReceivers(), saved.forgetting(hall))
    }
}
