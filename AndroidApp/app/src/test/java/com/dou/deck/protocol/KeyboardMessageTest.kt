package com.dou.deck.protocol

import com.dou.deck.protocol.KeyboardMessage.Edit
import com.dou.deck.protocol.KeyboardMessage.Key
import com.dou.deck.protocol.KeyboardMessage.KeyPress
import com.dou.deck.protocol.KeyboardMessage.Modifier
import com.dou.deck.protocol.KeyboardMessage.Session
import com.dou.deck.protocol.KeyboardMessage.Shortcut
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyboardMessageTest {

    @Test fun sessionAndEdit() {
        assertEquals("kbd:s:1", Session(true).wireString)
        assertEquals("kbd:s:0", Session(false).wireString)
        assertEquals("kbd:e:2:hi", Edit(2, "hi").wireString)
        assertEquals("kbd:e:0:", Edit(0, "").wireString)
    }

    @Test fun commandOnlyShortcutKeepsTheBareForm() {
        assertEquals("kbd:c:a", Shortcut("a", setOf(Modifier.COMMAND)).wireString)
    }

    @Test fun modifiersAreWrittenInOrder() {
        assertEquals("kbd:c:ctrl+shift+a", Shortcut("a", setOf(Modifier.SHIFT, Modifier.CONTROL)).wireString)
        assertEquals(
            "kbd:c:ctrl+opt+shift+cmd+z",
            Shortcut("z", setOf(Modifier.COMMAND, Modifier.SHIFT, Modifier.OPTION, Modifier.CONTROL)).wireString
        )
        assertEquals("kbd:k:shift+cmd+left", KeyPress(Key.LEFT, setOf(Modifier.COMMAND, Modifier.SHIFT)).wireString)
        assertEquals("kbd:k:return", KeyPress(Key.RETURN).wireString)
        assertEquals("kbd:k:fwddelete", KeyPress(Key.FORWARD_DELETE).wireString)
        assertEquals("kbd:k:pageup", KeyPress(Key.PAGE_UP).wireString)
    }

    @Test fun editTextMayContainColons() {
        assertEquals(Edit(2, "a:b"), KeyboardMessage.parse("kbd:e:2:a:b"))
        assertEquals(Edit(0, ""), KeyboardMessage.parse("kbd:e:0:"))
        assertNull(KeyboardMessage.parse("kbd:e:-1:a"))
        assertNull(KeyboardMessage.parse("kbd:e:x:a"))
        assertNull(KeyboardMessage.parse("kbd:e:3"))
    }

    @Test fun parsesModifiersInAnyOrder() {
        assertEquals(Shortcut("a", setOf(Modifier.CONTROL, Modifier.SHIFT)), KeyboardMessage.parse("kbd:c:shift+ctrl+a"))
        assertEquals(KeyPress(Key.LEFT, setOf(Modifier.OPTION)), KeyboardMessage.parse("kbd:k:opt+left"))
        // A bare character means ⌘ (2.2.0)
        assertEquals(Shortcut("a", setOf(Modifier.COMMAND)), KeyboardMessage.parse("kbd:c:a"))
        // At least one character is always left after the marks
        assertEquals(Shortcut("+", setOf(Modifier.COMMAND)), KeyboardMessage.parse("kbd:c:cmd++"))
        assertNull(KeyboardMessage.parse("kbd:c:ab"))
        assertNull(KeyboardMessage.parse("kbd:k:cmd+bogus"))
        assertNull(KeyboardMessage.parse("kbd:x:1"))
        assertNull(KeyboardMessage.parse("kbd:s:2"))
    }

    @Test fun roundTrips() {
        val messages = listOf(
            Session(true), Edit(3, "héllo: 한글 👍🏽"),
            KeyPress(Key.TAB, setOf(Modifier.SHIFT)), KeyPress(Key.PAGE_DOWN),
            Shortcut("c", setOf(Modifier.CONTROL)), Shortcut("v", setOf(Modifier.COMMAND)),
            Shortcut("é", setOf(Modifier.OPTION, Modifier.COMMAND))
        )
        for (message in messages) assertEquals(message, KeyboardMessage.parse(message.wireString))
    }

    @Test fun shortEditIsNotSplit() {
        val edit = Edit(1, "hello")
        assertEquals(listOf(edit), edit.split(20))
        assertEquals(listOf(Session(true)), Session(true).split(4))
    }

    @Test fun firstPieceCarriesTheBackspaces() {
        val text = "the quick brown fox jumps over the lazy dog"
        val parts = Edit(5, text).split(20)
        assertTrue(parts.size > 1)
        parts.forEach { assertTrue(Utf8.length(it.wireString) <= 20) }
        assertEquals(5, (parts.first() as Edit).delete)
        parts.drop(1).forEach { assertEquals(0, (it as Edit).delete) }
        assertEquals(text, parts.joinToString("") { (it as Edit).insert })
    }

    @Test fun splitNeverBreaksACharacter() {
        // 3-byte Hangul and a 4-byte emoji with a skin tone (8 bytes, one character)
        val text = "한글입니다👍🏽좋아요".repeat(4)
        val parts = Edit(0, text).split(20)
        parts.forEach { assertTrue(Utf8.length(it.wireString) <= 20) }
        val pieces = parts.map { (it as Edit).insert }
        assertEquals(text, pieces.joinToString(""))
        // Every piece is made of whole characters of the original
        val characters = Graphemes.split(text).toSet()
        pieces.forEach { piece -> Graphemes.split(piece).forEach { assertTrue(it in characters) } }
    }

    @Test fun oversizedCharacterFallsBackToCodePoints() {
        // Family emoji: 7 code points joined by ZWJ, 25 bytes, one character
        val family = "👨‍👩‍👧‍👦"
        assertEquals(1, Graphemes.count(family))
        val parts = Edit(0, family).split(16)   // room = 16 - "kbd:e:0:".length = 8 bytes
        parts.forEach { assertTrue(Utf8.length(it.wireString) <= 16) }
        assertEquals(family, parts.joinToString("") { (it as Edit).insert })
        assertTrue(parts.size > 1)
    }

    @Test fun deleteOnlyEditStaysWhole() {
        val parts = Edit(12, "").split(10)
        assertEquals(listOf(Edit(12, "")), parts)
    }

    @Test fun diffSendsBackspacesThenText() {
        assertEquals(Edit(0, "c"), TextDiff.edit("ab", "abc"))
        assertEquals(Edit(1, ""), TextDiff.edit("abc", "ab"))
        assertEquals(Edit(5, "world"), TextDiff.edit("hi there", "hi world"))
        // Hangul composing in place: ㅎ → 하 → 한
        assertEquals(Edit(1, "하"), TextDiff.edit("ㅎ", "하"))
        assertEquals(Edit(1, "한"), TextDiff.edit("하", "한"))
        // A skin tone joins the emoji before it: one Backspace, not two
        assertEquals(Edit(1, "👍🏽"), TextDiff.edit("👍", "👍🏽"))
        assertNull(TextDiff.edit("same", "same"))
    }

    @Test fun helloIsTruncatedToFit() {
        assertEquals("hello:Pixel 9", BluetoothConfig.hello("Pixel 9", 20))
        val hello = BluetoothConfig.hello("Donny's Very Long Pixel Name", 20)
        assertEquals("hello:Donny's Very L", hello)
        assertTrue(Utf8.length(BluetoothConfig.hello("한국어 기기 이름입니다", 20)) <= 20)
    }

    @Test fun stripKeysRoundTrip() {
        assertEquals(StripKey.entries, StripKey.decode(StripKey.DEFAULT_STORED))
        assertEquals(
            "escape,tab,control,option,shift,forwardDelete,home,end,pageUp,pageDown",
            StripKey.DEFAULT_STORED
        )
        assertEquals(listOf(StripKey.TAB, StripKey.HOME), StripKey.decode("tab,bogus,home,tab"))
        assertEquals(emptyList<StripKey>(), StripKey.decode(""))
    }

    @Test fun jamoMapToLatinKeys() {
        assertEquals("c", ShortcutKeys.latinKey("ㅊ"))
        assertEquals("a", ShortcutKeys.latinKey("A"))
    }
}
