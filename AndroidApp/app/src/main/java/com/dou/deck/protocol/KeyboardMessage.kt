package com.dou.deck.protocol

/**
 * `kbd:` messages. Mirrors `KeyboardMessage` in Swift.
 */
sealed class KeyboardMessage {

    /** Keys a phone keyboard lacks, or that mean "act" rather than "insert". */
    enum class Key(val wire: String) {
        RETURN("return"), TAB("tab"), ESCAPE("escape"), DELETE("delete"),
        LEFT("left"), RIGHT("right"), UP("up"), DOWN("down"),
        // Added after 2.2.0: an older Mac drops these
        FORWARD_DELETE("fwddelete"), HOME("home"), END("end"), PAGE_UP("pageup"), PAGE_DOWN("pagedown");

        companion object {
            fun fromWire(wire: String): Key? = entries.firstOrNull { it.wire == wire }
        }
    }

    /** Modifier keys, declared in the order their marks are written. */
    enum class Modifier(val mark: String, val symbol: String) {
        CONTROL("ctrl+", "⌃"),
        OPTION("opt+", "⌥"),
        SHIFT("shift+", "⇧"),
        COMMAND("cmd+", "⌘");
    }

    /** The remote's keyboard opened or closed. */
    data class Session(val on: Boolean) : KeyboardMessage()

    /** Backspace `delete` times, then type `insert`. */
    data class Edit(val delete: Int, val insert: String) : KeyboardMessage()

    /** One key press, e.g. ⇧⇥ or ⌘←. */
    data class KeyPress(val key: Key, val modifiers: Set<Modifier> = emptySet()) : KeyboardMessage()

    /** Modifiers + one character (a single grapheme), e.g. ⌘A or ⌃C. */
    data class Shortcut(val character: String, val modifiers: Set<Modifier>) : KeyboardMessage()

    val wireString: String
        get() = when (this) {
            is Session -> "${PREFIX}s:${if (on) 1 else 0}"
            is Edit -> "${PREFIX}e:$delete:$insert"
            is KeyPress -> "${PREFIX}k:${wirePrefix(modifiers)}${key.wire}"
            // A bare character means ⌘, as it did in 2.2.0
            is Shortcut -> "${PREFIX}c:${if (modifiers == setOf(Modifier.COMMAND)) "" else wirePrefix(modifiers)}$character"
        }

    /**
     * Splits an edit so every wire string fits in `maxBytes` of UTF-8.
     * Bluetooth writes must fit one packet; other messages are returned as is.
     * Text is cut between characters, or between code points when a single
     * character (a long emoji sequence) is itself too big for a packet.
     */
    fun split(maxBytes: Int): List<KeyboardMessage> {
        if (this !is Edit || Utf8.length(wireString) <= maxBytes) return listOf(this)

        val parts = ArrayList<KeyboardMessage>()
        var pendingDelete = delete
        val chunk = StringBuilder()
        var chunkBytes = 0

        fun room(): Int = maxBytes - Utf8.length(Edit(pendingDelete, "").wireString)
        fun flush() {
            if (pendingDelete <= 0 && chunk.isEmpty()) return
            parts.add(Edit(pendingDelete, chunk.toString()))
            pendingDelete = 0
            chunk.setLength(0)
            chunkBytes = 0
        }

        for (character in Graphemes.split(insert)) {
            val pieces = if (Utf8.length(character) <= room()) listOf(character) else Graphemes.scalars(character)
            for (piece in pieces) {
                val size = Utf8.length(piece)
                if (chunkBytes + size > room()) flush()
                if (size > room()) continue   // Can't fit even alone
                chunk.append(piece)
                chunkBytes += size
            }
        }
        flush()
        return parts
    }

    companion object {
        const val PREFIX = "kbd:"

        /** Wire marks for `modifiers`, always in ctrl, opt, shift, cmd order. */
        fun wirePrefix(modifiers: Set<Modifier>): String =
            Modifier.entries.filter { it in modifiers }.joinToString("") { it.mark }

        /** Modifiers in the order a Mac menu writes them, e.g. "⌃⇧". */
        fun symbols(modifiers: Set<Modifier>): String =
            Modifier.entries.filter { it in modifiers }.joinToString("") { it.symbol }

        /**
         * Reads marks off the front of `text`, in any order, always leaving at
         * least one character: the key name, or the shortcut's character.
         */
        fun parseModifiers(text: String): Pair<Set<Modifier>, String> {
            val modifiers = LinkedHashSet<Modifier>()
            var rest = text
            var found = true
            while (found) {
                found = false
                for (modifier in Modifier.entries) {
                    if (modifier !in modifiers && rest.startsWith(modifier.mark) && rest.length > modifier.mark.length) {
                        modifiers.add(modifier)
                        rest = rest.substring(modifier.mark.length)
                        found = true
                    }
                }
            }
            return modifiers to rest
        }

        fun parse(wire: String): KeyboardMessage? {
            if (!wire.startsWith(PREFIX)) return null
            val body = wire.substring(PREFIX.length)
            if (body.length < 2 || body[1] != ':') return null
            val payload = body.substring(2)

            return when (body[0]) {
                's' -> when (payload) {
                    "1" -> Session(true)
                    "0" -> Session(false)
                    else -> null
                }
                'e' -> {
                    // The text may itself contain colons: split on the first one only
                    val colon = payload.indexOf(':')
                    if (colon < 0) return null
                    val delete = payload.substring(0, colon).toIntOrNull() ?: return null
                    if (delete < 0) return null
                    Edit(delete, payload.substring(colon + 1))
                }
                'k' -> {
                    val (modifiers, name) = parseModifiers(payload)
                    val key = Key.fromWire(name) ?: return null
                    KeyPress(key, modifiers)
                }
                'c' -> {
                    val (modifiers, rest) = parseModifiers(payload)
                    if (Graphemes.count(rest) != 1) return null
                    Shortcut(rest, modifiers.ifEmpty { setOf(Modifier.COMMAND) })
                }
                else -> null
            }
        }
    }
}

/** Turns successive values of a text field into `kbd:e:` edits. */
object TextDiff {
    /**
     * What to send so a receiver showing `old` shows `new`: Backspace the
     * characters after the shared prefix, then type the rest of `new`.
     * Returns null when nothing changed.
     */
    fun edit(old: String, new: String): KeyboardMessage.Edit? {
        if (old == new) return null
        val before = Graphemes.split(old)
        val after = Graphemes.split(new)
        var shared = 0
        while (shared < before.size && shared < after.size && before[shared] == after[shared]) shared++
        return KeyboardMessage.Edit(
            delete = before.size - shared,
            insert = after.subList(shared, after.size).joinToString("")
        )
    }
}
