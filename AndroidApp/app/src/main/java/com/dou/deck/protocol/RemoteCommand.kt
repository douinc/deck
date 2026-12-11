package com.dou.deck.protocol

/** Slide commands and the keepalive pair. Mirrors `RemoteCommand` in Swift. */
enum class RemoteCommand(val wire: String) {
    NEXT_SLIDE("next"),
    PREVIOUS_SLIDE("previous"),
    START_PRESENTATION("start"),
    END_PRESENTATION("end"),
    BLACK_SCREEN("black"),
    /** Remote → receiver liveness probe. */
    KEEPALIVE("keepalive"),
    /** Receiver → remote reply on the ack characteristic. */
    KEEPALIVE_ACK("keepalive_ack");

    companion object {
        fun fromWire(wire: String): RemoteCommand? = entries.firstOrNull { it.wire == wire }
    }
}
