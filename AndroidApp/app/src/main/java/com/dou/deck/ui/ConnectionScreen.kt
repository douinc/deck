package com.dou.deck.ui

import android.bluetooth.BluetoothAdapter
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Bluetooth
import androidx.compose.material.icons.filled.BluetoothDisabled
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Laptop
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.MedicalServices
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material.icons.filled.VpnLock
import androidx.compose.material.icons.automirrored.filled.HelpOutline
import androidx.compose.material.icons.filled.PanTool
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dou.deck.R
import com.dou.deck.ble.BlePermissions
import com.dou.deck.connection.ConnectionManager
import com.dou.deck.ui.theme.DeckColors
import com.dou.deck.ui.theme.glass
import kotlinx.coroutines.delay
import java.text.DateFormat
import java.util.Date

private sealed class Phase {
    data class Blocked(val reason: BlockReason) : Phase()
    data object Searching : Phase()
    data object Found : Phase()
    data class Connecting(val name: String) : Phase()
    data class Failed(val name: String) : Phase()
}

private enum class BlockReason { PERMISSION, BLUETOOTH_OFF, LOCATION_OFF, UNSUPPORTED }

/**
 * The "get connected" screen: a picture of where things stand, one headline,
 * and exactly the next thing to do. A port of `ConnectionView`.
 */
@Composable
fun ConnectionScreen(connection: ConnectionManager, onHelp: () -> Unit) {
    val context = LocalContext.current
    val btState = connection.bluetoothState
    val blocked: BlockReason? = when {
        btState.startsWith("Not supported") -> BlockReason.UNSUPPORTED
        btState.startsWith("Not allowed") -> BlockReason.PERMISSION
        btState.startsWith("Bluetooth is off") -> BlockReason.BLUETOOTH_OFF
        btState.startsWith("Location is off") -> BlockReason.LOCATION_OFF
        else -> null
    }
    val phase: Phase = when {
        connection.connectingName != null -> Phase.Connecting(connection.connectingName!!)
        connection.failedName != null -> Phase.Failed(connection.failedName!!)
        connection.availableReceivers.isNotEmpty() -> Phase.Found
        blocked != null -> Phase.Blocked(blocked)
        else -> Phase.Searching
    }

    var isConnectingSlow by remember { mutableStateOf(false) }
    LaunchedEffect(connection.connectingName) {
        isConnectingSlow = false
        if (connection.connectingName == null) return@LaunchedEffect
        delay(6_000)
        isConnectingSlow = true
    }

    Column(Modifier.fillMaxSize().navigationBarsPadding()) {
        // Top bar
        Row(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(R.drawable.deck_logo), null, tint = Color.Unspecified, modifier = Modifier.size(28.dp))
            Spacer(Modifier.width(8.dp))
            Text("Deck", color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            GlassCapsuleButton("Help", icon = Icons.AutoMirrored.Filled.HelpOutline, onClick = onHelp)
        }

        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp)
                .padding(bottom = 32.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(28.dp)
        ) {
            Spacer(Modifier.size(4.dp))
            DevicePairIllustration(
                when (phase) {
                    is Phase.Blocked, is Phase.Failed -> LinkState.FAILED
                    Phase.Searching, Phase.Found -> LinkState.SEARCHING
                    is Phase.Connecting -> LinkState.CONNECTING
                }
            )

            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(headline(phase), color = Color.White, fontSize = 26.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                Text(subheadline(phase, connection.isSearchTakingLong), color = DeckColors.Secondary, fontSize = 17.sp, textAlign = TextAlign.Center)
            }

            when (phase) {
                is Phase.Blocked -> BlockedCard(phase.reason, onGranted = { connection.beginDiscovery() })
                Phase.Searching -> if (connection.isSearchTakingLong) {
                    ChecklistCard(searchChecklist)
                } else {
                    CircularProgressIndicator(color = Color.White, strokeWidth = 2.dp, modifier = Modifier.size(28.dp))
                    Row(
                        Modifier.pressable({ shareDownloadLink(context) }).padding(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(Icons.Filled.Download, null, tint = DeckColors.Blue, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(6.dp))
                        Text("Don't have Deck on your computer yet?", color = DeckColors.Blue, fontSize = 15.sp, fontWeight = FontWeight.Medium)
                    }
                }
                Phase.Found -> Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    connection.availableReceivers.forEachIndexed { index, name ->
                        ReceiverRow(name, isSuggested = index == 0) { connection.connectTo(name) }
                    }
                }
                is Phase.Connecting -> Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    CircularProgressIndicator(color = Color.White, strokeWidth = 2.dp, modifier = Modifier.size(28.dp))
                    if (isConnectingSlow) ChecklistCard(connectingChecklist)
                    Text(
                        "Cancel", color = DeckColors.Secondary, fontSize = 15.sp, fontWeight = FontWeight.Medium,
                        modifier = Modifier.pressable({ connection.cancelConnecting() }).padding(8.dp)
                    )
                }
                is Phase.Failed -> Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    ChecklistCard(connectingChecklist)
                    PrimaryButton("Try Again", icon = Icons.Filled.Refresh) { connection.retryFailedConnection() }
                }
            }
        }
    }
}

private fun headline(phase: Phase) = when (phase) {
    is Phase.Blocked -> when (phase.reason) {
        BlockReason.PERMISSION -> "Deck can't look for your computer"
        BlockReason.BLUETOOTH_OFF -> "Bluetooth is off"
        BlockReason.LOCATION_OFF -> "Location is off"
        BlockReason.UNSUPPORTED -> "Bluetooth LE isn't available"
    }
    Phase.Searching -> "Looking for your computer…"
    Phase.Found -> "Tap your computer to connect"
    is Phase.Connecting -> "Connecting to ${phase.name}…"
    is Phase.Failed -> "Couldn't connect"
}

private fun subheadline(phase: Phase, takingLong: Boolean) = when (phase) {
    is Phase.Blocked -> when (phase.reason) {
        BlockReason.PERMISSION -> "Deck needs the Nearby devices permission to find your computer over Bluetooth."
        BlockReason.BLUETOOTH_OFF -> "Deck connects to your computer over Bluetooth. Turn it on to continue."
        BlockReason.LOCATION_OFF -> "On this version of Android, Bluetooth scanning only works while Location is on."
        BlockReason.UNSUPPORTED -> "This phone doesn't support Bluetooth Low Energy, which Deck needs."
    }
    Phase.Searching -> if (takingLong) "This is taking longer than usual. Check these things:"
    else "Make sure Deck is open on your computer and Bluetooth is on for both."
    Phase.Found -> "We found your computer. Choose it below."
    is Phase.Connecting -> "This usually takes a few seconds."
    is Phase.Failed -> "${phase.name} didn't answer. This is usually easy to fix:"
}

private val searchChecklist = listOf(
    ChecklistItem(Icons.Filled.Laptop, "Deck is open on your computer",
        "Look for the Deck icon in the Mac menu bar or the Windows system tray. If it's not there, open Deck."),
    ChecklistItem(Icons.Filled.Bluetooth, "Bluetooth on for both",
        "Turn on Bluetooth on your phone and your computer, and keep them within a few meters."),
    ChecklistItem(Icons.Filled.Download, "Don't have Deck on your computer?",
        "Download it free from ${DeckLinks.DOWNLOAD_DISPLAY}.")
)

private val connectingChecklist = listOf(
    ChecklistItem(Icons.Filled.Laptop, "Look at your computer",
        "If it asks to allow Deck to use Bluetooth, click Allow."),
    ChecklistItem(Icons.Filled.Settings, "Allow Bluetooth on the Mac",
        "On a Mac: System Settings → Privacy & Security → Bluetooth → turn on Deck."),
    ChecklistItem(Icons.Filled.Refresh, "Restart Deck on your computer",
        "Quit Deck from its menu bar or tray icon, then open it again.")
)

/** One tappable receiver. The first gets a gentle pulse so it's obvious what to tap. */
@Composable
private fun ReceiverRow(name: String, isSuggested: Boolean, onClick: () -> Unit) {
    val pulse by rememberInfiniteTransition(label = "row").animateFloat(
        0.3f, 0.9f, infiniteRepeatable(tween(1100), RepeatMode.Reverse), label = "pulse"
    )
    val shape = RoundedCornerShape(18.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .glass(shape, fill = 0.08f, edge = 0f)
            .border(2.dp, DeckColors.Blue.copy(alpha = if (isSuggested) pulse else 0.1f), shape)
            .pressable(onClick)
            .padding(horizontal = 20.dp, vertical = 18.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(Icons.Filled.Laptop, null, tint = Color.White, modifier = Modifier.size(28.dp))
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(name, color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
            Text("Tap to connect over Bluetooth", color = DeckColors.Secondary, fontSize = 12.sp)
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = DeckColors.Secondary)
    }
}

/** What to do when Bluetooth can't be used yet. */
@Composable
private fun BlockedCard(reason: BlockReason, onGranted: () -> Unit) {
    val context = LocalContext.current
    val permissions = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { result ->
        if (result.values.all { it }) onGranted() else openAppSettings(context)
    }
    val enable = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { onGranted() }

    Column(
        Modifier
            .fillMaxWidth()
            .glass(RoundedCornerShape(18.dp), fill = 0.08f, edge = 0.4f, edgeColor = DeckColors.Orange)
            .padding(18.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        when (reason) {
            BlockReason.PERMISSION -> {
                HintRow(Icons.Filled.TouchApp, "Tap Allow Nearby Devices below, then Allow.", DeckColors.Orange)
                HintRow(Icons.Filled.Settings, "Said no before? Settings → Apps → Deck → Permissions → Nearby devices.", DeckColors.Orange)
                PrimaryButton("Allow Nearby Devices", icon = Icons.Filled.Bluetooth) { permissions.launch(BlePermissions.required) }
            }
            BlockReason.BLUETOOTH_OFF -> {
                HintRow(Icons.Filled.BluetoothDisabled, "Turn on Bluetooth. Deck finds your computer as soon as it's on.", DeckColors.Orange)
                PrimaryButton("Turn On Bluetooth", icon = Icons.Filled.Bluetooth) {
                    try {
                        enable.launch(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE))
                    } catch (_: Exception) {
                        context.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                    }
                }
            }
            BlockReason.LOCATION_OFF -> {
                HintRow(Icons.Filled.LocationOn, "Deck doesn't use your location; Android only requires the switch to be on for Bluetooth scanning.", DeckColors.Orange)
                PrimaryButton("Open Location Settings", icon = Icons.Filled.Settings) {
                    context.startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                }
            }
            BlockReason.UNSUPPORTED -> HintRow(Icons.Filled.BluetoothDisabled, "Deck can't run on this device.", DeckColors.Orange)
        }
    }
}

fun openAppSettings(context: Context) {
    context.startActivity(
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    )
}

// MARK: - Help

/** Plain-language setup help, with diagnostics at the bottom for support. */
@Composable
fun HelpScreen(onDone: () -> Unit, onDiagnostics: () -> Unit) {
    val context = LocalContext.current
    SheetScreen("Help", onDone) {
        SettingsSection("Setting up") {
            HelpStep(1, "Install Deck on your computer", "It's free for Mac and Windows. Download it from ${DeckLinks.DOWNLOAD_DISPLAY}.")
            HelpStep(2, "Open Deck on your computer", "A small Deck icon appears in the Mac menu bar or the Windows system tray. It waits for your phone.")
            HelpStep(3, "Allow Deck to change slides", "The first time, a Mac asks you to allow Deck in Accessibility settings. Turn on the switch next to Deck.")
            HelpStep(4, "Connect from your phone", "Turn on Bluetooth on both, open Deck on your phone, and tap your computer's name.")
        }
        SettingsSection {
            SettingsRow(onClick = { shareDownloadLink(context) }) {
                Icon(Icons.Filled.Share, null, tint = DeckColors.Blue)
                Spacer(Modifier.width(12.dp))
                Text("Send Download Link", color = DeckColors.Blue, fontSize = 17.sp)
            }
        }
        SettingsSection("Common problems") {
            HelpTip(Icons.Filled.Bluetooth, "Computer not showing up?", "Make sure Bluetooth is on for both devices and Deck is running on the computer. Stay within a few meters.")
            HelpTip(Icons.Filled.VpnLock, "Mac asks about Bluetooth?", "Allow it: System Settings → Privacy & Security → Bluetooth → Deck.")
            HelpTip(Icons.Filled.PanTool, "Slides don't change?", "Click the Deck icon on your computer. If it shows a warning, follow the steps. Then click your slideshow window once so it's in front.")
        }
        SettingsSection(footer = "Technical details to share if you contact support.") {
            SettingsRow(onClick = onDiagnostics) {
                Icon(Icons.Filled.MedicalServices, null, tint = DeckColors.Blue)
                Spacer(Modifier.width(12.dp))
                Text("Connection Diagnostics", color = DeckColors.Blue, fontSize = 17.sp)
            }
        }
    }
}

// MARK: - Diagnostics

@Composable
fun DiagnosticsScreen(connection: ConnectionManager, onDone: () -> Unit) {
    val context = LocalContext.current
    SheetScreen("Connection Debug", onDone) {
        SettingsSection("Connection status") {
            StatusRow("Connected", if (connection.isConnected) "Yes" else "No", if (connection.isConnected) DeckColors.Green else DeckColors.Red)
            SettingsDivider()
            StatusRow("Searching", if (connection.isSearching) "Yes" else "No", if (connection.isSearching) DeckColors.Blue else DeckColors.Secondary)
            SettingsDivider()
            StatusRow("Status", connection.statusMessage)
        }
        SettingsSection("Receivers") {
            StatusRow("Connected to", connection.connectedName ?: "None")
            SettingsDivider()
            StatusRow("In range", "${connection.availableReceivers.size}")
            connection.availableReceivers.forEach { name ->
                SettingsDivider()
                SettingsRow {
                    Text(name, color = Color.White, fontSize = 13.sp, modifier = Modifier.weight(1f))
                    GlassCapsuleButton("Connect") { connection.connectTo(name) }
                }
            }
        }
        SettingsSection("Internal state") {
            StatusRow("Bluetooth", connection.bluetoothState)
            connection.lastError?.let {
                SettingsDivider()
                StatusRow("Last error", it, DeckColors.Red)
            }
        }
        SettingsSection("Actions") {
            SettingsRow(onClick = { connection.restartScan() }) { Text("Restart Scan", color = DeckColors.Blue, fontSize = 17.sp) }
            SettingsDivider()
            SettingsRow(onClick = { connection.disconnect() }) { Text("Disconnect", color = DeckColors.Red, fontSize = 17.sp) }
            SettingsDivider()
            SettingsRow(onClick = {
                context.getSystemService(ClipboardManager::class.java)
                    ?.setPrimaryClip(ClipData.newPlainText("Deck debug info", connection.debugInfo))
                Toast.makeText(context, "Debug info copied", Toast.LENGTH_SHORT).show()
            }) { Text("Copy Debug Info", color = DeckColors.Blue, fontSize = 17.sp) }
            SettingsDivider()
            SettingsRow(onClick = { connection.clearLogs() }) { Text("Clear Logs", color = DeckColors.Blue, fontSize = 17.sp) }
        }
        SettingsSection("Debug logs (${connection.logs.size})") {
            if (connection.logs.isEmpty()) {
                SettingsRow { Text("No logs yet", color = DeckColors.Secondary, fontSize = 13.sp) }
            }
            val format = remember { DateFormat.getTimeInstance(DateFormat.MEDIUM) }
            connection.logs.forEach { entry ->
                Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp)) {
                    Row {
                        Text(entry.level.tag, color = levelColor(entry.level), fontSize = 11.sp, fontWeight = FontWeight.Bold)
                        Spacer(Modifier.width(8.dp))
                        Text(format.format(Date(entry.timeMillis)), color = DeckColors.Secondary, fontSize = 11.sp)
                    }
                    Text(entry.message, color = Color.White, fontSize = 13.sp)
                }
            }
        }
        SettingsSection("Full debug info") {
            Text(
                connection.debugInfo, color = DeckColors.Secondary, fontSize = 12.sp,
                fontFamily = androidx.compose.ui.text.font.FontFamily.Monospace,
                modifier = Modifier.padding(16.dp)
            )
        }
    }
}

private fun levelColor(level: ConnectionManager.Level) = when (level) {
    ConnectionManager.Level.SUCCESS -> DeckColors.Green
    ConnectionManager.Level.WARNING -> DeckColors.Orange
    ConnectionManager.Level.ERROR -> DeckColors.Red
    ConnectionManager.Level.NETWORK -> DeckColors.Blue
    ConnectionManager.Level.INFO -> DeckColors.Secondary
}
