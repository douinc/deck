package com.dou.deck.protocol

import java.util.UUID

/**
 * Bluetooth LE GATT layout shared with every Deck receiver (Mac, Windows).
 * Mirrors `Shared/BluetoothConfig.swift`; see wiki/Protocol.md.
 *
 * The receiver is the peripheral (GATT server). The remote is the central.
 */
object BluetoothConfig {
    /** The Deck service. Remotes scan for this UUID. */
    val SERVICE: UUID = UUID.fromString("5B855ADD-EC3F-4473-B0C1-1F0FB7C6777A")

    /** Remote → receiver. Write with response for commands, without for pointer motion. */
    val COMMAND: UUID = UUID.fromString("232B5B42-120F-4649-AF36-3137E01105B2")

    /** Receiver → remote notifications (keepalive acks). */
    val ACK: UUID = UUID.fromString("5AF8FB1C-DD88-4886-8C51-5A2805DCB3F3")

    /** Read-only. The receiver's full display name. */
    val NAME: UUID = UUID.fromString("FB618688-1A02-413C-84E1-696CAA06FC69")

    /** Client Characteristic Configuration descriptor, written to subscribe to `ACK`. */
    val CCCD: UUID = UUID.fromString("00002902-0000-1000-8000-00805F9B34FB")

    /** First write after connecting: tells the receiver the remote's name. */
    const val HELLO_PREFIX = "hello:"

    /** ATT header bytes subtracted from the MTU to get one packet's payload. */
    const val ATT_HEADER = 3

    /** Default ATT MTU before negotiation. */
    const val DEFAULT_MTU = 23

    /** What the remote asks for. The link settles on the smaller of both sides. */
    const val REQUESTED_MTU = 517

    /**
     * `hello:<name>`, cut (between characters) so its UTF-8 fits `maxBytes`.
     * The receiver doesn't reassemble long writes.
     */
    fun hello(deviceName: String, maxBytes: Int): String {
        var hello = HELLO_PREFIX + deviceName
        while (Utf8.length(hello) > maxBytes && hello.length > HELLO_PREFIX.length) {
            hello = Graphemes.dropLast(hello)
        }
        return hello
    }
}
