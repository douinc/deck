package com.dou.deck.connection

/**
 * The Deck USB receivers this phone has used: nickname by receiver name,
 * empty for one that wasn't given any. The name ("Deck USB 3F2A") is fixed in
 * the hardware and stays the identity; a nickname is only for display. A port
 * of `SavedReceivers.swift`.
 */
data class SavedReceivers(val nicknames: Map<String, String> = emptyMap()) {
    /** What to call the receiver on screen. */
    fun title(name: String): String = nicknames[name]?.takeIf { it.isNotEmpty() } ?: name

    /** Keeps a receiver in the list, once it was connected. */
    fun remembering(name: String) = if (name in nicknames) this else SavedReceivers(nicknames + (name to ""))

    /** An empty nickname brings the receiver's own name back. */
    fun naming(name: String, nickname: String) =
        SavedReceivers(nicknames + (name to nickname.replace('\n', ' ').trim().take(MAX_NAME_LENGTH)))

    fun forgetting(name: String) = SavedReceivers(nicknames - name)

    /** One "name\nnickname" entry per receiver. */
    fun encode(): Set<String> = nicknames.map { (name, nickname) -> "$name\n$nickname" }.toSet()

    companion object {
        const val MAX_NAME_LENGTH = 40

        fun decode(stored: Set<String>) = SavedReceivers(
            stored.filter { '\n' in it }.associate { it.substringBefore('\n') to it.substringAfter('\n') }
        )
    }
}
