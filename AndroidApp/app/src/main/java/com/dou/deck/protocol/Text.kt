package com.dou.deck.protocol

import java.text.BreakIterator
import java.util.Locale

/** UTF-8 sizes, without allocating a byte array for every check. */
object Utf8 {
    fun length(text: CharSequence): Int {
        var bytes = 0
        var i = 0
        while (i < text.length) {
            val c = text[i]
            when {
                c.code < 0x80 -> bytes += 1
                c.code < 0x800 -> bytes += 2
                Character.isHighSurrogate(c) && i + 1 < text.length && Character.isLowSurrogate(text[i + 1]) -> {
                    bytes += 4
                    i++
                }
                else -> bytes += 3
            }
            i++
        }
        return bytes
    }
}

/**
 * User-perceived characters (extended grapheme clusters), the unit Swift's
 * `Character` counts in. One Backspace on the receiver removes one of these.
 */
object Graphemes {
    fun split(text: String): List<String> {
        if (text.isEmpty()) return emptyList()
        val iterator = BreakIterator.getCharacterInstance(Locale.ROOT)
        iterator.setText(text)
        val result = ArrayList<String>(text.length)
        var start = iterator.first()
        var end = iterator.next()
        while (end != BreakIterator.DONE) {
            result.add(text.substring(start, end))
            start = end
            end = iterator.next()
        }
        return result
    }

    fun count(text: String): Int = split(text).size

    fun dropLast(text: String): String {
        val parts = split(text)
        return if (parts.isEmpty()) text else text.substring(0, text.length - parts.last().length)
    }

    /** The Unicode scalars (code points) of one character, each as a string. */
    fun scalars(text: String): List<String> {
        val result = ArrayList<String>()
        var i = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            val n = Character.charCount(cp)
            result.add(text.substring(i, i + n))
            i += n
        }
        return result
    }
}
