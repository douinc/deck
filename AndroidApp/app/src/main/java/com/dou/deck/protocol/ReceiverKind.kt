package com.dou.deck.protocol

/**
 * What a receiver runs on, for its icon in the connection screens. A guess
 * from what every released receiver already shows (wiki/Protocol.md, "Telling
 * receivers apart"), so it must never decide how to talk to one.
 */
enum class ReceiverKind {
    MAC, WINDOWS, USB;

    companion object {
        /** Windows can't put a local name in its advertisement; the Mac always does. */
        fun of(name: String, advertisesName: Boolean): ReceiverKind = when {
            name.startsWith("Deck USB ") -> USB
            advertisesName -> MAC
            else -> WINDOWS
        }
    }
}
