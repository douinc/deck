package com.dou.deck.protocol

/**
 * A key the presenter can put in the scrolling strip above the keyboard.
 * Saved as a comma-separated list of raw values, like `keyboardStripKeys` on iOS.
 */
enum class StripKey(val raw: String, val label: String, val face: String) {
    ESCAPE("escape", "Escape", "esc"),
    TAB("tab", "Tab", "⇥"),
    CONTROL("control", "Control", "⌃"),
    OPTION("option", "Option", "⌥"),
    SHIFT("shift", "Shift", "⇧"),
    FORWARD_DELETE("forwardDelete", "Forward Delete", "⌦"),
    HOME("home", "Home", "home"),
    END("end", "End", "end"),
    PAGE_UP("pageUp", "Page Up", "pgup"),
    PAGE_DOWN("pageDown", "Page Down", "pgdn");

    /** Held for the next key rather than sent on its own. */
    val modifier: KeyboardMessage.Modifier?
        get() = when (this) {
            CONTROL -> KeyboardMessage.Modifier.CONTROL
            OPTION -> KeyboardMessage.Modifier.OPTION
            SHIFT -> KeyboardMessage.Modifier.SHIFT
            else -> null
        }

    val key: KeyboardMessage.Key?
        get() = when (this) {
            ESCAPE -> KeyboardMessage.Key.ESCAPE
            TAB -> KeyboardMessage.Key.TAB
            FORWARD_DELETE -> KeyboardMessage.Key.FORWARD_DELETE
            HOME -> KeyboardMessage.Key.HOME
            END -> KeyboardMessage.Key.END
            PAGE_UP -> KeyboardMessage.Key.PAGE_UP
            PAGE_DOWN -> KeyboardMessage.Key.PAGE_DOWN
            CONTROL, OPTION, SHIFT -> null
        }

    companion object {
        const val STORAGE_KEY = "keyboardStripKeys"
        val DEFAULT_STORED: String = encode(entries)

        fun decode(stored: String): List<StripKey> {
            val seen = HashSet<StripKey>()
            return stored.split(',')
                .mapNotNull { raw -> entries.firstOrNull { it.raw == raw } }
                .filter { seen.add(it) }
        }

        fun encode(keys: List<StripKey>): String = keys.joinToString(",") { it.raw }
    }
}

/**
 * Shortcuts are named by Latin letters. With a Korean 2-Set keyboard up, the
 * key at C's position types ㅊ, so jamo map back to their keys.
 */
object ShortcutKeys {
    private val jamoKeys: Map<String, String> = mapOf(
        "ㅂ" to "q", "ㅈ" to "w", "ㄷ" to "e", "ㄱ" to "r", "ㅅ" to "t", "ㅛ" to "y", "ㅕ" to "u", "ㅑ" to "i", "ㅐ" to "o", "ㅔ" to "p",
        "ㅃ" to "q", "ㅉ" to "w", "ㄸ" to "e", "ㄲ" to "r", "ㅆ" to "t", "ㅒ" to "o", "ㅖ" to "p",
        "ㅁ" to "a", "ㄴ" to "s", "ㅇ" to "d", "ㄹ" to "f", "ㅎ" to "g", "ㅗ" to "h", "ㅓ" to "j", "ㅏ" to "k", "ㅣ" to "l",
        "ㅋ" to "z", "ㅌ" to "x", "ㅊ" to "c", "ㅍ" to "v", "ㅠ" to "b", "ㅜ" to "n", "ㅡ" to "m"
    )

    fun latinKey(character: String): String = jamoKeys[character] ?: character.lowercase(java.util.Locale.ROOT)
}
