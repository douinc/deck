package com.dou.deck.connection

/**
 * The Deck USB receivers this phone has used: nickname by receiver name,
 * empty for one that wasn't given any, and the icon if the user picked one
 * (an emoji, or [PHOTO] and a small picture in Base64). The name ("Deck USB 3F2A") is fixed in
 * the hardware and stays the identity; both are only for
 * display. A port of `SavedReceivers.swift`.
 */
data class SavedReceivers(
    val nicknames: Map<String, String> = emptyMap(),
    val icons: Map<String, String> = emptyMap()
) {
    /** What to call the receiver on screen. */
    fun title(name: String): String = nicknames[name]?.takeIf { it.isNotEmpty() } ?: name

    /** Keeps a receiver in the list, once it was connected. */
    fun remembering(name: String) = if (name in nicknames) this else copy(nicknames = nicknames + (name to ""))

    /** An empty nickname brings the receiver's own name back. */
    fun naming(name: String, nickname: String) =
        copy(nicknames = nicknames + (name to nickname.replace('\n', ' ').trim().take(MAX_NAME_LENGTH)))

    /** Null brings the Deck logo back. */
    fun withIcon(name: String, icon: String?) =
        if (icon == null) copy(icons = icons - name) else remembering(name).let { it.copy(icons = it.icons + (name to icon)) }

    fun forgetting(name: String) = SavedReceivers(nicknames - name, icons - name)

    fun encodeNicknames(): Set<String> = encode(nicknames)
    fun encodeIcons(): Set<String> = encode(icons)

    companion object {
        const val MAX_NAME_LENGTH = 40

        /** What a photo's icon starts with. */
        const val PHOTO = "photo:"

        fun decode(nicknames: Set<String>, icons: Set<String>) = SavedReceivers(decode(nicknames), decode(icons))

        /** One "name\nvalue" entry per receiver. */
        private fun encode(values: Map<String, String>) = values.map { (name, value) -> "$name\n$value" }.toSet()

        private fun decode(stored: Set<String>) =
            stored.filter { '\n' in it }.associate { it.substringBefore('\n') to it.substringAfter('\n') }
    }
}
