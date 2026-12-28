package com.dou.deck.connection

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.dou.deck.ble.BleCentral
import com.dou.deck.protocol.KeyboardMessage
import com.dou.deck.protocol.PointerMessage
import com.dou.deck.protocol.RemoteCommand
import com.dou.deck.timer.Haptics
import kotlin.math.min
import kotlin.math.pow
import kotlin.random.Random
import com.dou.deck.protocol.ReceiverKind

/**
 * Finds Deck receivers over Bluetooth LE, keeps one connection healthy, and
 * sends it commands. A port of `iPhoneApp/iPhoneConnectionManager.swift`
 * without the Wi-Fi (MultipeerConnectivity) transport.
 *
 * - Keepalive every 3 s; a link with no write response or ack for 15 s is
 *   treated as dead and reconnected.
 * - After a link drops, reconnects to the same receiver with exponential
 *   backoff (1, 2, 4, 8 s + jitter), and as soon as it shows up again.
 *
 * State is Compose state, read directly by the UI. Call everything on the
 * main thread.
 */
class ConnectionManager(context: Context, private val haptics: Haptics) {

    enum class Level(val tag: String) { INFO("INFO"), SUCCESS("OK"), WARNING("WARN"), ERROR("ERR"), NETWORK("BLE") }

    data class LogEntry(val id: Long, val timeMillis: Long, val message: String, val level: Level)

    // MARK: - UI state

    var isConnected by mutableStateOf(false); private set
    var isSearching by mutableStateOf(false); private set
    /** Receivers visible right now, by display name. */
    var availableReceivers by mutableStateOf<List<String>>(emptyList()); private set
    /** What each receiver seen since launch runs on. */
    var receiverKinds by mutableStateOf<Map<String, ReceiverKind>>(emptyMap()); private set
    var connectedName by mutableStateOf<String?>(null); private set
    /** The receiver a connection attempt is in flight to. */
    var connectingName by mutableStateOf<String?>(null); private set
    /** The receiver whose first connection attempt failed, so the UI can explain. */
    var failedName by mutableStateOf<String?>(null); private set
    var statusMessage by mutableStateOf("Not connected"); private set
    var bluetoothState by mutableStateOf("Not started"); private set
    var lastError by mutableStateOf<String?>(null); private set
    /** True once we've searched for a while without finding anything. */
    var isSearchTakingLong by mutableStateOf(false); private set
    val logs = mutableStateListOf<LogEntry>()

    var onSnap: (() -> Unit)? = null
    /** Called with (connected, receiver name) whenever the link comes up or goes away. */
    var onLinkChanged: ((Boolean, String?) -> Unit)? = null

    // MARK: - Internals

    val deviceName: String = Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)
        ?.takeIf { it.isNotBlank() } ?: Build.MODEL

    private val bluetooth = BleCentral(context.applicationContext, deviceName)
    private val main = Handler(Looper.getMainLooper())
    private var discoveryEnabled = false
    private var isInviting = false
    private var lastConnectedName: String? = null
    private var reconnectAttempts = 0
    private var lastReceivedTime = SystemClock.elapsedRealtime()
    private var searchStartedAt = SystemClock.elapsedRealtime()
    private var lastScanRestart = SystemClock.elapsedRealtime()
    private var logCounter = 0L

    private val keepaliveTick = object : Runnable {
        override fun run() {
            sendKeepalive()
            main.postDelayed(this, KEEPALIVE_INTERVAL)
        }
    }

    private val watchdogTick = object : Runnable {
        override fun run() {
            checkConnectionHealth()
            main.postDelayed(this, 3_000)
        }
    }

    private val discoveryTick = object : Runnable {
        override fun run() {
            checkDiscoveryProgress()
            main.postDelayed(this, 3_000)
        }
    }

    private val reconnectRunnable = Runnable { attemptReconnect() }

    init {
        log("Device name: $deviceName")
        bluetooth.onStateChanged = { state ->
            bluetoothState = state
            log("Bluetooth: $state", Level.NETWORK)
        }
        bluetooth.onLog = { log(it, Level.NETWORK) }
        bluetooth.onReceiversChanged = { receivers ->
            val names = receivers.keys.toList()
            receiverKinds = receiverKinds + receivers
            log("In range: ${if (names.isEmpty()) "none" else names.joinToString(", ")}", Level.NETWORK)
            availableReceivers = names
            reconnectIfVisible()
        }
        bluetooth.onConnected = { name -> handleLinkUp(name) }
        bluetooth.onConnectionEnded = { name, wasConnected ->
            log("${if (wasConnected) "Lost connection to" else "Couldn't connect to"} $name", Level.WARNING)
            val wasPending = isInviting
            isInviting = false
            if (wasPending && !isConnected) {
                connectingName = null
                // First-time connection failed: surface it with guidance.
                if (lastConnectedName == null) failedName = name
            }
            if (isConnected || lastConnectedName == name) handleLinkLost()
        }
        bluetooth.onSnap = { onSnap?.invoke() }
        bluetooth.onAlive = { lastReceivedTime = SystemClock.elapsedRealtime() }
        bluetoothState = bluetooth.reportState()
    }

    // MARK: - Discovery

    /** Starts looking for receivers. Called at launch, or when onboarding finishes. */
    fun beginDiscovery() {
        if (discoveryEnabled) {
            startScan()
            return
        }
        discoveryEnabled = true
        searchStartedAt = SystemClock.elapsedRealtime()
        startScan()
        main.removeCallbacks(discoveryTick)
        main.postDelayed(discoveryTick, 3_000)
    }

    private fun startScan() {
        if (!discoveryEnabled || isConnected) return
        bluetooth.startScanning()
        isSearching = true
        if (lastConnectedName == null && connectingName == null) statusMessage = "Searching for your computer…"
    }

    private fun checkDiscoveryProgress() {
        bluetoothState = bluetooth.reportState()
        val now = SystemClock.elapsedRealtime()
        if (isConnected || availableReceivers.isNotEmpty()) {
            searchStartedAt = now
            isSearchTakingLong = false
            return
        }
        startScan()   // Picks up a permission granted or Bluetooth turned on meanwhile
        if (!isSearchTakingLong && now - searchStartedAt > SEARCH_TAKING_LONG) {
            isSearchTakingLong = true
            log("Nothing found after ${SEARCH_TAKING_LONG / 1000}s of searching", Level.WARNING)
        }
        // Some phones quietly stop delivering results from a long scan.
        if (!isInviting && now - lastScanRestart > SCAN_REFRESH) {
            lastScanRestart = now
            log("Restarting scan (nothing found)", Level.NETWORK)
            bluetooth.restartScan()
        }
    }

    /** The app came back to the foreground. */
    fun handleAppBecameActive() {
        bluetoothState = bluetooth.reportState()
        // The link may have survived in the background without keepalives;
        // probe it rather than let the watchdog call it stale right away.
        if (isConnected) {
            lastReceivedTime = SystemClock.elapsedRealtime()
            sendKeepalive()
            return
        }
        if (discoveryEnabled && !isInviting) startScan()
    }

    /** Clears a failed attempt and tries the same receiver again. */
    fun retryFailedConnection() {
        val name = failedName
        failedName = null
        if (name != null && name in availableReceivers) {
            connectTo(name)
        } else {
            bluetooth.restartScan()
        }
    }

    /** Abandons an in-flight connection attempt and returns to the list. */
    fun cancelConnecting() {
        disconnect()
        connectingName = null
        failedName = null
    }

    /** Restarts the scan from the diagnostics screen. */
    fun restartScan() {
        log("Restarting scan (user)", Level.NETWORK)
        bluetooth.restartScan()
        startScan()
    }

    // MARK: - Connecting

    fun connectTo(name: String) {
        failedName = null
        connect(name)
    }

    private fun connect(name: String) {
        if (isConnected || isInviting) return
        if (!bluetooth.connect(name)) {
            log("Can't connect: '$name' is not in range", Level.ERROR)
            return
        }
        isInviting = true
        failedName = null
        connectingName = name
        statusMessage = "Connecting to $name…"
        log("Connecting to $name", Level.NETWORK)
    }

    /** The receiver we were connected to is visible again while we're disconnected. */
    private fun reconnectIfVisible() {
        val name = lastConnectedName ?: return
        if (isConnected || isInviting || name !in availableReceivers) return
        log("Found '$name' again, reconnecting", Level.NETWORK)
        connect(name)
    }

    private fun handleLinkUp(name: String) {
        connectedName = name
        isConnected = true
        lastConnectedName = name
        statusMessage = "Connected to $name"
        main.removeCallbacks(reconnectRunnable)
        reconnectAttempts = 0
        isInviting = false
        connectingName = null
        failedName = null
        lastError = null
        isSearching = false
        isSearchTakingLong = false
        bluetooth.stopScanning()
        startKeepalive()
        startWatchdog()
        log("Connected to $name", Level.SUCCESS)
        onLinkChanged?.invoke(true, name)
    }

    private fun handleLinkLost() {
        val wasConnected = isConnected
        connectedName = null
        isConnected = false
        stopKeepalive()
        stopWatchdog()
        if (wasConnected) onLinkChanged?.invoke(false, null)
        startScan()
        if (lastConnectedName != null) {
            statusMessage = "Connection lost, reconnecting…"
            scheduleReconnect()
        } else {
            statusMessage = "Disconnected"
        }
    }

    private fun scheduleReconnect() {
        main.removeCallbacks(reconnectRunnable)
        // Exponential backoff (1, 2, 4, 8 s capped) plus a little jitter.
        val backoff = min(RECONNECT_DELAY * 2.0.pow(reconnectAttempts), MAX_RECONNECT_DELAY)
        val delay = backoff + Random.nextDouble(0.0, 0.5)
        reconnectAttempts++
        log("Reconnecting in ${"%.1f".format(java.util.Locale.ROOT, delay)}s (attempt $reconnectAttempts)")
        main.postDelayed(reconnectRunnable, (delay * 1000).toLong())
    }

    private fun attemptReconnect() {
        if (isConnected) return
        startScan()
        val name = lastConnectedName ?: return
        if (name in availableReceivers) {
            statusMessage = "Reconnecting to $name…"
            connect(name)
        } else {
            // Picked up by reconnectIfVisible when it shows up again
            statusMessage = "Reconnecting…"
        }
    }

    /** Hangs up on purpose: no auto-reconnect. */
    fun disconnect() {
        val wasConnected = isConnected
        lastConnectedName = null
        main.removeCallbacks(reconnectRunnable)
        reconnectAttempts = 0
        isInviting = false
        connectingName = null
        stopKeepalive()
        stopWatchdog()
        bluetooth.disconnect(notify = false)
        connectedName = null
        isConnected = false
        statusMessage = "Disconnected"
        if (wasConnected) onLinkChanged?.invoke(false, null)
        startScan()
    }

    // MARK: - Keepalive & watchdog

    private fun startKeepalive() {
        stopKeepalive()
        main.postDelayed(keepaliveTick, KEEPALIVE_INTERVAL)
    }

    private fun stopKeepalive() = main.removeCallbacks(keepaliveTick)

    private fun startWatchdog() {
        stopWatchdog()
        lastReceivedTime = SystemClock.elapsedRealtime()
        main.postDelayed(watchdogTick, 3_000)
    }

    private fun stopWatchdog() = main.removeCallbacks(watchdogTick)

    private fun checkConnectionHealth() {
        if (!isConnected) return
        val elapsed = SystemClock.elapsedRealtime() - lastReceivedTime
        if (elapsed > STALE_TIMEOUT) {
            log("Watchdog: no reply for ${elapsed / 1000}s, reconnecting", Level.WARNING)
            // Reported through onConnectionEnded, which schedules a reconnect.
            bluetooth.disconnect(notify = true)
        }
    }

    private fun sendKeepalive() {
        // Liveness comes from the receiver's write response or ack (onAlive).
        bluetooth.send(RemoteCommand.KEEPALIVE.wire)
    }

    // MARK: - Sending

    fun sendCommand(command: RemoteCommand) {
        if (bluetooth.send(command.wire)) haptics.impact()
    }

    /** Moves and scrolls are summed and sent as fast as the link accepts them. */
    fun sendPointer(message: PointerMessage) {
        when (message) {
            is PointerMessage.Move -> bluetooth.sendMove(message.dx, message.dy)
            is PointerMessage.Scroll -> bluetooth.sendScroll(message.dx, message.dy)
            else -> bluetooth.send(message.wireString)
        }
    }

    /** Typed text or a key press, split so every piece fits one packet. */
    fun sendKeyboard(message: KeyboardMessage) {
        for (part in message.split(bluetooth.maximumMessageLength)) bluetooth.send(part.wireString)
    }

    /** Left click at the receiver's cursor, with the slide-command haptic. */
    fun click() {
        if (bluetooth.send(PointerMessage.Click.wireString)) haptics.impact()
    }

    /** Right click at the receiver's cursor. */
    fun rightClick() {
        if (bluetooth.send(PointerMessage.RightClick.wireString)) haptics.impact()
    }

    fun nextSlide() = sendCommand(RemoteCommand.NEXT_SLIDE)
    fun previousSlide() = sendCommand(RemoteCommand.PREVIOUS_SLIDE)

    // MARK: - Diagnostics

    private fun log(message: String, level: Level = Level.INFO) {
        logs.add(0, LogEntry(logCounter++, System.currentTimeMillis(), message, level))
        if (logs.size > 100) logs.removeRange(100, logs.size)
        if (level == Level.ERROR) lastError = message
    }

    fun clearLogs() = logs.clear()

    val debugInfo: String
        get() = """
            === Deck for Android: Connection Debug ===
            Device name: $deviceName
            Android: ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT}), ${Build.MANUFACTURER} ${Build.MODEL}

            Bluetooth: $bluetoothState
            Connected: $isConnected
            Searching: $isSearching
            Connected to: ${connectedName ?: "None"}
            MTU: ${bluetooth.sessionMtu ?: "-"} (max message ${bluetooth.maximumMessageLength} bytes)
            Last connected: ${lastConnectedName ?: "None"}
            In range: ${availableReceivers.joinToString(", ").ifEmpty { "None" }}

            Last error: ${lastError ?: "None"}
        """.trimIndent()

    private companion object {
        const val KEEPALIVE_INTERVAL = 3_000L
        const val STALE_TIMEOUT = 15_000L
        const val RECONNECT_DELAY = 1.0
        const val MAX_RECONNECT_DELAY = 8.0
        const val SEARCH_TAKING_LONG = 10_000L
        const val SCAN_REFRESH = 30_000L
    }
}
