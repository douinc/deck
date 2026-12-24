package com.dou.deck.ble

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.os.SystemClock
import androidx.core.content.ContextCompat
import com.dou.deck.protocol.BluetoothConfig
import com.dou.deck.protocol.PointerMessage
import com.dou.deck.protocol.Utf8
import com.dou.deck.protocol.ReceiverKind

/**
 * The remote's side of the Deck Bluetooth LE link: a GATT central that finds
 * receivers (Mac, Windows) advertising the Deck service, reads their full
 * names, and carries wire strings to the one the user picks.
 *
 * A port of `iPhoneApp/BluetoothCentralTransport.swift`, following
 * wiki/Protocol.md. Every callback is delivered on the main thread.
 *
 * Android allows one outstanding GATT operation per connection, so after the
 * link is up every write goes through a small queue: reliable writes (with
 * response) in order, and pointer motion summed while the link is busy and
 * sent without response as soon as it frees up.
 */
@SuppressLint("MissingPermission") // Every entry point checks BlePermissions first
class BleCentral(private val context: Context, private val deviceName: String) {

    // MARK: - Callbacks

    /** The receivers currently visible, by name. */
    var onReceiversChanged: ((Map<String, ReceiverKind>) -> Unit)? = null
    /** A requested connection is ready to carry commands. */
    var onConnected: ((name: String) -> Unit)? = null
    /**
     * A connection attempt failed (`wasConnected == false`) or an established
     * link dropped. Not called for `disconnect(notify = false)`.
     */
    var onConnectionEnded: ((name: String, wasConnected: Boolean) -> Unit)? = null
    var onSnap: (() -> Unit)? = null
    /** The receiver acknowledged something: the link works both ways. */
    var onAlive: (() -> Unit)? = null
    /** Human-readable adapter state for the diagnostics screen. */
    var onStateChanged: ((String) -> Unit)? = null
    /** Diagnostic log lines. */
    var onLog: ((String) -> Unit)? = null

    // MARK: - State

    private enum class Purpose {
        IDLE,       // Just seen in a scan
        RESOLVING,  // Briefly connected to read the receiver's full name
        SESSION     // The user's connection
    }

    private enum class Step { NONE, CONNECTING, MTU, DISCOVERING, READING_NAME, SUBSCRIBING, READY }

    private class Entry(val address: String, var device: BluetoothDevice) {
        var name: String? = null
        /** The advertisement carries a local name (it may arrive a packet late). */
        var advertisesName = false
        var lastSeen = now()
        var purpose = Purpose.IDLE
        var step = Step.NONE
        var gatt: BluetoothGatt? = null
        var command: BluetoothGattCharacteristic? = null
        var ack: BluetoothGattCharacteristic? = null
        var isReady = false
        var nextResolveAt = 0L
        var mtu = BluetoothConfig.DEFAULT_MTU
        var retried = false
        var attempt = 0
    }

    private sealed class Out {
        data class Reliable(val wire: String) : Out()
        /** Send the motion summed so far before what follows. */
        data object Motion : Out()
    }

    private val main = Handler(Looper.getMainLooper())
    private val adapter: BluetoothAdapter?
        get() = context.getSystemService(BluetoothManager::class.java)?.adapter

    private val entries = LinkedHashMap<String, Entry>()
    /** Names already read, so a receiver that comes back isn't re-read. */
    private val knownNames = HashMap<String, String>()
    private var published: Map<String, ReceiverKind> = emptyMap()
    private var wantsScan = false
    private var isScanning = false
    private var sessionAddress: String? = null
    private var lastState = ""

    // Write queue (session only)
    private val outbox = ArrayDeque<Out>()
    private var writeInFlight = false
    private var inFlightReliable = false
    private var retryPosted = false
    private var writeSerial = 0

    // Pointer deltas waiting for room on the link
    private var pendingDX = 0.0
    private var pendingDY = 0.0
    private var pendingScrollDX = 0.0
    private var pendingScrollDY = 0.0

    /** True while a connection is up and able to carry commands. */
    val isSessionReady: Boolean get() = session()?.isReady == true

    /** The longest wire string one packet can carry (MTU - 3). */
    val maximumMessageLength: Int
        get() = session()?.takeIf { it.isReady }?.let { it.mtu - BluetoothConfig.ATT_HEADER }
            ?: (BluetoothConfig.DEFAULT_MTU - BluetoothConfig.ATT_HEADER)

    /** Negotiated ATT MTU of the session, for diagnostics. */
    val sessionMtu: Int? get() = session()?.mtu

    private val stateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != BluetoothAdapter.ACTION_STATE_CHANGED) return
            when (intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)) {
                BluetoothAdapter.STATE_ON -> {
                    reportState()
                    scanIfReady()
                }
                BluetoothAdapter.STATE_TURNING_OFF, BluetoothAdapter.STATE_OFF -> {
                    resetAfterPowerLoss()
                    reportState()
                }
            }
        }
    }

    init {
        ContextCompat.registerReceiver(
            context, stateReceiver,
            IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
    }

    // MARK: - Adapter state

    /** Re-checks permissions and the adapter, and reports a readable state. */
    fun reportState(): String {
        val state = when {
            !BlePermissions.bluetoothSupported(context) -> "Not supported on this device"
            !BlePermissions.granted(context) -> "Not allowed (Settings › Apps › Deck › Permissions)"
            !BlePermissions.bluetoothEnabled(context) -> "Bluetooth is off"
            BlePermissions.locationNeededAndOff(context) -> "Location is off (needed to scan on this Android version)"
            else -> "On"
        }
        if (state != lastState) {
            lastState = state
            onStateChanged?.invoke(state)
        }
        return state
    }

    private fun usable(): Boolean =
        BlePermissions.granted(context) && adapter?.isEnabled == true

    // MARK: - Scanning

    /** Starts looking for receivers. Safe to call repeatedly. */
    fun startScanning() {
        wantsScan = true
        reportState()
        scanIfReady()
    }

    fun stopScanning() {
        wantsScan = false
        main.removeCallbacks(pruneTick)
        stopScan()
    }

    /** Stops and starts the scan, for when it has quietly stopped reporting. */
    fun restartScan() {
        if (!wantsScan) return
        stopScan()
        scanIfReady()
    }

    private fun stopScan() {
        if (!isScanning) return
        isScanning = false
        try {
            if (usable()) adapter?.bluetoothLeScanner?.stopScan(scanCallback)
        } catch (e: Exception) {
            log("Stopping scan failed: ${e.message}")
        }
    }

    private fun scanIfReady() {
        if (!wantsScan || isScanning || !usable()) return
        val scanner = adapter?.bluetoothLeScanner ?: return
        // Entries weren't refreshed while the scan was off; don't let the
        // first prune pass throw them all away.
        val now = now()
        entries.values.forEach { it.lastSeen = now }
        val filters = listOf(ScanFilter.Builder().setServiceUuid(ParcelUuid(BluetoothConfig.SERVICE)).build())
        // Every advertisement, duplicates included: a receiver that stops
        // appearing for 10 s is gone.
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .setCallbackType(ScanSettings.CALLBACK_TYPE_ALL_MATCHES)
            .build()
        try {
            scanner.startScan(filters, settings, scanCallback)
            isScanning = true
            log("Scanning for Deck receivers")
        } catch (e: Exception) {
            log("Couldn't start scan: ${e.message}")
            return
        }
        main.removeCallbacks(pruneTick)
        main.postDelayed(pruneTick, PRUNE_INTERVAL)
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            main.post { discovered(result) }
        }

        override fun onBatchScanResults(results: MutableList<ScanResult>) {
            main.post { results.forEach { discovered(it) } }
        }

        override fun onScanFailed(errorCode: Int) {
            main.post {
                if (errorCode == SCAN_FAILED_ALREADY_STARTED) return@post
                log("Scan failed (error $errorCode), retrying")
                isScanning = false
                main.postDelayed({ scanIfReady() }, 5_000)
            }
        }
    }

    private val pruneTick = object : Runnable {
        override fun run() {
            pruneLost()
            if (wantsScan) main.postDelayed(this, PRUNE_INTERVAL)
        }
    }

    private fun pruneLost() {
        val cutoff = now() - LOST_AFTER
        val lost = entries.values.filter { it.purpose == Purpose.IDLE && it.gatt == null && it.lastSeen < cutoff }
        if (lost.isEmpty()) return
        lost.forEach { entries.remove(it.address) }
        publish()
    }

    private fun publish() {
        val receivers = sortedMapOf<String, ReceiverKind>()
        for (entry in entries.values) {
            val name = entry.name ?: continue
            val kind = ReceiverKind.of(name, entry.advertisesName)
            // Two entries with one name are one Mac whose address changed
            if (name !in receivers || kind == ReceiverKind.MAC) receivers[name] = kind
        }
        if (receivers == published) return
        published = receivers
        onReceiversChanged?.invoke(receivers)
    }

    private fun discovered(result: ScanResult) {
        val device = result.device
        if (!wantsScan && sessionAddress == null) return
        val entry = entries[device.address] ?: Entry(device.address, device).also {
            it.name = knownNames[device.address]
            entries[device.address] = it
            if (it.name != null) publish()
        }
        entry.device = device
        entry.lastSeen = now()
        if (!entry.advertisesName && !result.scanRecord?.deviceName.isNullOrEmpty()) {
            entry.advertisesName = true
            publish()
        }

        // The advertisement only fits a few characters of name, so connect
        // briefly to read the full one before listing this receiver. One at a
        // time, and not while the user's own connection is being set up:
        // Android copes badly with parallel connection attempts.
        if (entry.name != null || entry.purpose != Purpose.IDLE || now() < entry.nextResolveAt) return
        if (entries.values.any { it.purpose == Purpose.RESOLVING }) return
        if (session()?.isReady == false) return
        resolve(entry)
    }

    private fun resolve(entry: Entry) {
        entry.purpose = Purpose.RESOLVING
        entry.step = Step.CONNECTING
        entry.mtu = BluetoothConfig.DEFAULT_MTU
        val attempt = ++entry.attempt
        log("Reading the name of ${entry.address}")
        entry.gatt = connectGatt(entry.device)
        if (entry.gatt == null) {
            linkDown(entry)
            return
        }
        main.postDelayed({
            if (entry.attempt == attempt && entry.purpose == Purpose.RESOLVING && entry.name == null) {
                log("Timed out reading the name of ${entry.address}")
                fail(entry)
            }
        }, RESOLVE_TIMEOUT)
    }

    // MARK: - Connecting

    /**
     * Connects to a receiver previously reported through `onReceiversChanged`.
     * @return false if it isn't visible or Bluetooth is unavailable.
     */
    fun connect(name: String): Boolean {
        if (!usable() || sessionAddress != null) return false
        val entry = entries.values.firstOrNull { it.name == name && it.purpose != Purpose.RESOLVING } ?: return false
        closeGatt(entry)

        sessionAddress = entry.address
        entry.purpose = Purpose.SESSION
        entry.isReady = false
        entry.retried = false
        entry.mtu = BluetoothConfig.DEFAULT_MTU
        resetQueue()

        val attempt = ++entry.attempt
        // Connection attempts on Android take ~30 s to give up on their own.
        main.postDelayed({
            if (entry.attempt == attempt && entry.purpose == Purpose.SESSION && !entry.isReady) {
                log("Connection to ${entry.name} timed out")
                disconnect(notify = true)
            }
        }, CONNECT_TIMEOUT)

        openSession(entry)
        return true
    }

    private fun openSession(entry: Entry) {
        entry.step = Step.CONNECTING
        entry.gatt = connectGatt(entry.device)
        // Reported asynchronously, like every other failure
        if (entry.gatt == null) main.post { if (entry.purpose == Purpose.SESSION && entry.gatt == null) fail(entry) }
    }

    /**
     * Ends the current connection or connection attempt.
     * @param notify true to report it through `onConnectionEnded` (a failure
     *   the caller should react to), false for a deliberate hang-up.
     */
    fun disconnect(notify: Boolean) {
        val entry = session() ?: return
        val name = entry.name ?: "Computer"
        val wasConnected = entry.isReady
        // Reset first, so callbacks that follow are no-ops.
        endSession(entry)
        closeGatt(entry)
        if (notify) onConnectionEnded?.invoke(name, wasConnected)
    }

    private fun session(): Entry? = sessionAddress?.let { entries[it] }

    private fun endSession(entry: Entry) {
        entry.attempt++
        sessionAddress = null
        entry.purpose = Purpose.IDLE
        entry.step = Step.NONE
        entry.isReady = false
        entry.command = null
        entry.ack = null
        entry.lastSeen = now()
        resetQueue()
    }

    /** Any way a connection can end: failed to connect, dropped, or a GATT step failed. */
    private fun linkDown(entry: Entry) {
        when (entry.purpose) {
            Purpose.SESSION -> {
                val name = entry.name ?: "Computer"
                val wasConnected = entry.isReady
                endSession(entry)
                onConnectionEnded?.invoke(name, wasConnected)
            }
            Purpose.RESOLVING -> {
                entry.purpose = Purpose.IDLE
                entry.step = Step.NONE
                entry.command = null
                entry.ack = null
                entry.lastSeen = now()
                // Don't hammer a receiver that isn't answering.
                entry.nextResolveAt = now() + RESOLVE_BACKOFF
            }
            Purpose.IDLE -> {
                entry.command = null
                entry.ack = null
            }
        }
    }

    /** A GATT step failed while connected: hang up and report it. */
    private fun fail(entry: Entry) {
        closeGatt(entry)
        linkDown(entry)
    }

    private fun closeGatt(entry: Entry) {
        val gatt = entry.gatt ?: return
        entry.gatt = null
        try {
            gatt.disconnect()
        } catch (_: Exception) {
        }
        gatt.close()
    }

    private fun connectGatt(device: BluetoothDevice): BluetoothGatt? = try {
        device.connectGatt(context, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
    } catch (e: Exception) {
        log("connectGatt failed: ${e.message}")
        null
    }

    /** Every peripheral object is invalid once Bluetooth goes away. */
    private fun resetAfterPowerLoss() {
        isScanning = false
        session()?.let { linkDown(it) }
        entries.values.forEach { closeGatt(it) }
        entries.clear()
        publish()
    }

    // MARK: - GATT steps

    private fun entryFor(gatt: BluetoothGatt): Entry? =
        entries[gatt.device.address]?.takeIf { it.gatt === gatt }

    private fun connected(entry: Entry) {
        val gatt = entry.gatt ?: return
        if (entry.purpose == Purpose.IDLE) {
            closeGatt(entry)
            return
        }
        // Ask for room before anything else, so `hello:` and long edits fit.
        entry.step = Step.MTU
        if (!gatt.requestMtu(BluetoothConfig.REQUESTED_MTU)) return discover(entry)
        // Some phones accept the request but never call onMtuChanged.
        // Keep the default packet limit until a successful callback arrives.
        main.postDelayed({
            if (entryFor(gatt) === entry && entry.step == Step.MTU) {
                log("No MTU response, continuing service discovery")
                discover(entry)
            }
        }, MTU_TIMEOUT)
    }

    private fun discover(entry: Entry) {
        val gatt = entry.gatt ?: return
        entry.step = Step.DISCOVERING
        if (!gatt.discoverServices()) fail(entry)
    }

    private fun servicesDiscovered(entry: Entry, status: Int) {
        val gatt = entry.gatt ?: return
        val service = gatt.getService(BluetoothConfig.SERVICE)
        if (status != BluetoothGatt.GATT_SUCCESS || service == null) {
            log("Deck service not found on ${entry.name ?: entry.address}")
            fail(entry)
            return
        }
        entry.command = service.getCharacteristic(BluetoothConfig.COMMAND)
        entry.ack = service.getCharacteristic(BluetoothConfig.ACK)
        val name = service.getCharacteristic(BluetoothConfig.NAME)
        if (entry.command == null || entry.ack == null) {
            fail(entry)
            return
        }
        if (entry.name == null && name != null) {
            entry.step = Step.READING_NAME
            if (!gatt.readCharacteristic(name)) fail(entry)   // Continues in nameRead
        } else {
            continueAfterName(entry)
        }
    }

    private fun nameRead(entry: Entry, value: ByteArray?, status: Int) {
        if (entry.name == null) {
            val name = value?.toString(Charsets.UTF_8)?.trim()
            if (status != BluetoothGatt.GATT_SUCCESS || name.isNullOrEmpty()) {
                fail(entry)
                return
            }
            entry.name = name
            knownNames[entry.address] = name
            log("Found $name")
            publish()
        }
        continueAfterName(entry)
    }

    private fun continueAfterName(entry: Entry) {
        when (entry.purpose) {
            Purpose.SESSION -> subscribe(entry)
            Purpose.RESOLVING -> {
                // Got what we came for; free the link until the user picks this receiver.
                entry.purpose = Purpose.IDLE
                entry.step = Step.NONE
                entry.command = null
                entry.ack = null
                closeGatt(entry)
            }
            Purpose.IDLE -> Unit
        }
    }

    @Suppress("DEPRECATION")
    private fun subscribe(entry: Entry) {
        val gatt = entry.gatt ?: return
        val ack = entry.ack ?: return fail(entry)
        val cccd = ack.getDescriptor(BluetoothConfig.CCCD) ?: return fail(entry)
        entry.step = Step.SUBSCRIBING
        if (!gatt.setCharacteristicNotification(ack, true)) return fail(entry)
        val value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
        val started = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            gatt.writeDescriptor(cccd, value) == BluetoothStatusCodes.SUCCESS
        } else {
            cccd.value = value
            gatt.writeDescriptor(cccd)
        }
        if (!started) fail(entry)
    }

    private fun subscribed(entry: Entry, status: Int) {
        if (entry.purpose != Purpose.SESSION || entry.isReady || entry.step != Step.SUBSCRIBING) return
        if (status != BluetoothGatt.GATT_SUCCESS) {
            fail(entry)
            return
        }
        val gatt = entry.gatt ?: return
        entry.attempt++   // Cancels the connect timeout
        entry.step = Step.READY
        entry.isReady = true
        gatt.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH)
        log("Connected to ${entry.name} (MTU ${entry.mtu})")
        // A peripheral can't otherwise learn the central's name.
        send(BluetoothConfig.hello(deviceName, entry.mtu - BluetoothConfig.ATT_HEADER))
        onConnected?.invoke(entry.name ?: "Computer")
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            main.post {
                val entry = entryFor(gatt)
                if (entry == null) {
                    if (newState == BluetoothProfile.STATE_DISCONNECTED) gatt.close()
                    return@post
                }
                if (newState == BluetoothProfile.STATE_CONNECTED && status == BluetoothGatt.GATT_SUCCESS) {
                    connected(entry)
                    return@post
                }
                // Disconnected, or the connection attempt failed
                val settingUp = entry.purpose == Purpose.SESSION && !entry.isReady
                closeGatt(entry)
                if (settingUp && !entry.retried && status == GATT_ERROR_133) {
                    // Android's catch-all connection error is often transient: one more go
                    entry.retried = true
                    log("Connection error 133, retrying")
                    main.postDelayed({
                        if (entry.purpose == Purpose.SESSION && !entry.isReady && entry.gatt == null) openSession(entry)
                    }, 300)
                    return@post
                }
                if (entry.purpose == Purpose.SESSION) log("Link to ${entry.name} ended (status $status)")
                linkDown(entry)
            }
        }

        override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
            main.post {
                val entry = entryFor(gatt) ?: return@post
                if (status == BluetoothGatt.GATT_SUCCESS) entry.mtu = mtu
                if (entry.step == Step.MTU) discover(entry)
            }
        }

        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            main.post {
                val entry = entryFor(gatt) ?: return@post
                if (entry.step == Step.DISCOVERING) servicesDiscovered(entry, status)
            }
        }

        override fun onCharacteristicRead(
            gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic, value: ByteArray, status: Int
        ) {
            val uuid = characteristic.uuid
            main.post {
                val entry = entryFor(gatt) ?: return@post
                if (uuid == BluetoothConfig.NAME && entry.step == Step.READING_NAME) nameRead(entry, value, status)
            }
        }

        // Used before Android 13
        @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
        override fun onCharacteristicRead(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic, status: Int) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return
            onCharacteristicRead(gatt, characteristic, characteristic.value ?: ByteArray(0), status)
        }

        override fun onDescriptorWrite(gatt: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            main.post {
                val entry = entryFor(gatt) ?: return@post
                if (descriptor.uuid == BluetoothConfig.CCCD) subscribed(entry, status)
            }
        }

        override fun onCharacteristicWrite(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic, status: Int) {
            main.post {
                val entry = entryFor(gatt) ?: return@post
                if (entry.purpose != Purpose.SESSION) return@post
                writeFinished(status)
            }
        }

        override fun onCharacteristicChanged(
            gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic, value: ByteArray
        ) {
            val uuid = characteristic.uuid
            main.post {
                val entry = entryFor(gatt) ?: return@post
                if (uuid == BluetoothConfig.ACK && entry.purpose == Purpose.SESSION) {
                    onAlive?.invoke()
                    if (value.decodeToString() == PointerMessage.SNAPPED) onSnap?.invoke()
                }
            }
        }

        // Used before Android 13
        @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
        override fun onCharacteristicChanged(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return
            onCharacteristicChanged(gatt, characteristic, characteristic.value ?: ByteArray(0))
        }

        override fun onServiceChanged(gatt: BluetoothGatt) {
            // The receiver withdrew the Deck service ("Stop Listening" or quit).
            main.post {
                val entry = entryFor(gatt) ?: return@post
                if (entry.purpose != Purpose.SESSION) return@post
                log("${entry.name} withdrew the Deck service")
                fail(entry)
            }
        }
    }

    // MARK: - Sending

    /** Sends a wire string that must arrive (commands, clicks, keyboard, keepalives). */
    fun send(wire: String): Boolean {
        session()?.takeIf { it.isReady } ?: return false
        // Motion summed so far goes first, so a click lands where the cursor is.
        if (hasPendingMotion() && outbox.lastOrNull() != Out.Motion) outbox.addLast(Out.Motion)
        if (outbox.size >= MAX_QUEUE) outbox.removeFirst()
        outbox.addLast(Out.Reliable(wire))
        pump()
        return true
    }

    /** Queues relative pointer motion, summed until the link has room. */
    fun sendMove(dx: Double, dy: Double) {
        session()?.takeIf { it.isReady } ?: return
        pendingDX += dx
        pendingDY += dy
        pump()
    }

    /** Queues scrolling, summed the same way. */
    fun sendScroll(dx: Double, dy: Double) {
        session()?.takeIf { it.isReady } ?: return
        pendingScrollDX += dx
        pendingScrollDY += dy
        pump()
    }

    private fun hasPendingMotion() =
        pendingDX != 0.0 || pendingDY != 0.0 || pendingScrollDX != 0.0 || pendingScrollDY != 0.0

    private fun pump() {
        val entry = session()?.takeIf { it.isReady } ?: return
        val gatt = entry.gatt ?: return
        val command = entry.command ?: return
        if (writeInFlight) return
        val limit = entry.mtu - BluetoothConfig.ATT_HEADER

        while (true) {
            when (val next = outbox.firstOrNull()) {
                null -> {
                    sendMotion(gatt, command, limit)
                    return
                }
                is Out.Reliable -> {
                    val bytes = next.wire.toByteArray(Charsets.UTF_8)
                    if (bytes.size > limit) {
                        log("Dropped a message too long for one packet (${bytes.size} > $limit bytes)")
                        outbox.removeFirst()
                        continue
                    }
                    if (write(gatt, command, bytes, BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT)) {
                        outbox.removeFirst()
                        started(reliable = true)
                    } else {
                        retrySoon()
                    }
                    return
                }
                Out.Motion -> {
                    if (sendMotion(gatt, command, limit)) {
                        if (!hasPendingMotion()) outbox.removeFirst()
                        return
                    }
                    outbox.removeFirst()
                }
            }
        }
    }

    /** Sends one summed move or scroll. Returns true if a write is now in flight (or will be retried). */
    private fun sendMotion(gatt: BluetoothGatt, command: BluetoothGattCharacteristic, limit: Int): Boolean {
        val message: PointerMessage = when {
            pendingDX != 0.0 || pendingDY != 0.0 -> PointerMessage.Move(pendingDX, pendingDY)
            pendingScrollDX != 0.0 || pendingScrollDY != 0.0 -> PointerMessage.Scroll(pendingScrollDX, pendingScrollDY)
            else -> return false
        }
        var wire = message.wireString
        // Smallest possible MTU: whole points still fit.
        if (Utf8.length(wire) > limit) wire = message.wholeWireString
        val bytes = wire.toByteArray(Charsets.UTF_8)
        if (message is PointerMessage.Move) {
            pendingDX = 0.0; pendingDY = 0.0
        } else {
            pendingScrollDX = 0.0; pendingScrollDY = 0.0
        }
        if (bytes.size > limit) return false
        if (write(gatt, command, bytes, BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE)) {
            started(reliable = false)
        } else {
            // Busy: put the motion back and try again in a moment
            when (message) {
                is PointerMessage.Move -> { pendingDX += message.dx; pendingDY += message.dy }
                is PointerMessage.Scroll -> { pendingScrollDX += message.dx; pendingScrollDY += message.dy }
                else -> Unit
            }
            retrySoon()
        }
        return true
    }

    private fun started(reliable: Boolean) {
        writeInFlight = true
        inFlightReliable = reliable
        val serial = ++writeSerial
        // A write whose callback never comes must not stall the queue forever.
        main.postDelayed({
            if (writeInFlight && writeSerial == serial) {
                writeInFlight = false
                pump()
            }
        }, WRITE_TIMEOUT)
    }

    private fun writeFinished(status: Int) {
        if (!writeInFlight) return
        writeInFlight = false
        writeSerial++
        // A write response means the receiver got it.
        if (inFlightReliable && status == BluetoothGatt.GATT_SUCCESS) onAlive?.invoke()
        pump()
    }

    private fun retrySoon() {
        if (retryPosted) return
        retryPosted = true
        main.postDelayed({
            retryPosted = false
            pump()
        }, 15)
    }

    private fun resetQueue() {
        outbox.clear()
        writeInFlight = false
        writeSerial++
        pendingDX = 0.0
        pendingDY = 0.0
        pendingScrollDX = 0.0
        pendingScrollDY = 0.0
    }

    @Suppress("DEPRECATION")
    private fun write(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic, bytes: ByteArray, type: Int): Boolean =
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                gatt.writeCharacteristic(characteristic, bytes, type) == BluetoothStatusCodes.SUCCESS
            } else {
                characteristic.writeType = type
                characteristic.value = bytes
                gatt.writeCharacteristic(characteristic)
            }
        } catch (e: Exception) {
            log("Write failed: ${e.message}")
            false
        }

    private fun log(message: String) {
        onLog?.invoke(message)
    }

    companion object {
        private const val CONNECT_TIMEOUT = 10_000L
        private const val MTU_TIMEOUT = 1_500L
        private const val RESOLVE_TIMEOUT = 8_000L
        private const val RESOLVE_BACKOFF = 5_000L
        private const val LOST_AFTER = 10_000L
        private const val PRUNE_INTERVAL = 3_000L
        private const val WRITE_TIMEOUT = 3_000L
        private const val MAX_QUEUE = 256
        private const val GATT_ERROR_133 = 133

        private fun now() = SystemClock.elapsedRealtime()
    }
}
