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
import androidx.compose.material.icons.automirrored.filled.HelpOutline
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Bluetooth
import androidx.compose.material.icons.filled.BluetoothDisabled
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Laptop
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.MedicalServices
import androidx.compose.material.icons.filled.PanTool
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material.icons.filled.VpnLock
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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dou.deck.DeckApplication
import com.dou.deck.R
import com.dou.deck.ble.BlePermissions
import com.dou.deck.connection.ConnectionManager
import com.dou.deck.ui.theme.DeckColors
import com.dou.deck.ui.theme.glass
import java.text.DateFormat
import java.util.Date
import kotlinx.coroutines.delay
import com.dou.deck.protocol.ReceiverKind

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
fun ConnectionScreen(connection: ConnectionManager, onHelp: () -> Unit, onReceivers: () -> Unit) {
    val saved = DeckApplication.instance.prefs.savedReceivers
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
            GlassCapsuleButton(stringResource(R.string.help), icon = Icons.AutoMirrored.Filled.HelpOutline, onClick = onHelp)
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
            // The receiver in question, or a laptop while there is none or a choice
            val shownReceiver = when (phase) {
                is Phase.Connecting -> phase.name
                is Phase.Failed -> phase.name
                Phase.Found -> connection.availableReceivers.singleOrNull()
                else -> null
            }
            DevicePairIllustration(
                when (phase) {
                    is Phase.Blocked, is Phase.Failed -> LinkState.FAILED
                    Phase.Searching, Phase.Found -> LinkState.SEARCHING
                    is Phase.Connecting -> LinkState.CONNECTING
                },
                receiver = shownReceiver?.let { connection.receiverKinds[it] } ?: ReceiverKind.MAC,
                receiverName = shownReceiver
            )

            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(headline(phase, saved::title), color = Color.White, fontSize = 26.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                Text(subheadline(phase, connection.isSearchTakingLong, saved::title), color = DeckColors.Secondary, fontSize = 17.sp, textAlign = TextAlign.Center)
            }

            when (phase) {
                is Phase.Blocked -> BlockedCard(phase.reason, onGranted = { connection.beginDiscovery() })
                Phase.Searching -> if (connection.isSearchTakingLong) {
                    ChecklistCard(searchChecklist())
                } else {
                    CircularProgressIndicator(color = Color.White, strokeWidth = 2.dp, modifier = Modifier.size(28.dp))
                    Row(
                        Modifier.pressable({ shareDownloadLink(context) }).padding(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(Icons.Filled.Download, null, tint = DeckColors.Blue, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(6.dp))
                        Text(stringResource(R.string.dont_have_deck_on_your_computer), color = DeckColors.Blue, fontSize = 15.sp, fontWeight = FontWeight.Medium)
                    }
                }
                Phase.Found -> Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    connection.availableReceivers.forEachIndexed { index, name ->
                        ReceiverRow(saved.title(name), name, connection.receiverKinds[name] ?: ReceiverKind.MAC, isSuggested = index == 0) { connection.connectTo(name) }
                    }
                }
                is Phase.Connecting -> Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    CircularProgressIndicator(color = Color.White, strokeWidth = 2.dp, modifier = Modifier.size(28.dp))
                    if (isConnectingSlow) ChecklistCard(connectingChecklist())
                    Text(
                        stringResource(R.string.cancel), color = DeckColors.Secondary, fontSize = 15.sp, fontWeight = FontWeight.Medium,
                        modifier = Modifier.pressable({ connection.cancelConnecting() }).padding(8.dp)
                    )
                }
                is Phase.Failed -> Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    ChecklistCard(connectingChecklist())
                    PrimaryButton(stringResource(R.string.try_again), icon = Icons.Filled.Refresh) { connection.retryFailedConnection() }
                }
            }

            // Receivers used before can be changed while they're out of range too
            val usbInRange = connection.availableReceivers.any { connection.receiverKinds[it] == ReceiverKind.USB }
            if (phase !is Phase.Connecting && (saved.nicknames.isNotEmpty() || usbInRange)) {
                Text(
                    stringResource(R.string.usb_receivers), color = DeckColors.Blue, fontSize = 15.sp, fontWeight = FontWeight.Medium,
                    modifier = Modifier.pressable(onReceivers).padding(8.dp)
                )
            }
        }
    }
}

@Composable
private fun headline(phase: Phase, title: (String) -> String) = when (phase) {
    is Phase.Blocked -> when (phase.reason) {
        BlockReason.PERMISSION -> stringResource(R.string.deck_cant_look_for_your_computer)
        BlockReason.BLUETOOTH_OFF -> stringResource(R.string.bluetooth_is_off)
        BlockReason.LOCATION_OFF -> stringResource(R.string.location_is_off)
        BlockReason.UNSUPPORTED -> stringResource(R.string.bluetooth_le_isnt_available)
    }
    Phase.Searching -> stringResource(R.string.looking_for_devices)
    Phase.Found -> stringResource(R.string.tap_a_device_to_connect)
    is Phase.Connecting -> stringResource(R.string.connecting_to, title(phase.name))
    is Phase.Failed -> stringResource(R.string.couldnt_connect)
}

@Composable
private fun subheadline(phase: Phase, takingLong: Boolean, title: (String) -> String) = when (phase) {
    is Phase.Blocked -> when (phase.reason) {
        BlockReason.PERMISSION -> stringResource(R.string.deck_needs_the_nearby_devices_permission)
        BlockReason.BLUETOOTH_OFF -> stringResource(R.string.deck_connects_to_your_computer_over)
        BlockReason.LOCATION_OFF -> stringResource(R.string.on_this_version_of_android_bluetooth)
        BlockReason.UNSUPPORTED -> stringResource(R.string.this_phone_doesnt_support_bluetooth_low)
    }
    Phase.Searching -> if (takingLong) stringResource(R.string.this_is_taking_longer_than_usual)
    else stringResource(R.string.open_deck_or_plug_in_receiver)
    Phase.Found -> stringResource(R.string.we_found_these_devices_nearby)
    is Phase.Connecting -> stringResource(R.string.this_usually_takes_a_few_seconds)
    is Phase.Failed -> "${title(phase.name)} didn't answer. This is usually easy to fix:"
}

@Composable
private fun searchChecklist() = listOf(
    ChecklistItem(Icons.Filled.Laptop, stringResource(R.string.deck_is_open_on_your_computer),
        stringResource(R.string.look_for_the_deck_icon_in)),
    ChecklistItem(Icons.Filled.Bluetooth, stringResource(R.string.bluetooth_on_for_both),
        stringResource(R.string.turn_on_bluetooth_on_your_phone)),
    ChecklistItem(Icons.Filled.Download, stringResource(R.string.dont_have_deck_checklist),
        stringResource(R.string.download_it_free_from, DeckLinks.DOWNLOAD_DISPLAY))
)

@Composable
private fun connectingChecklist() = listOf(
    ChecklistItem(Icons.Filled.Laptop, stringResource(R.string.look_at_your_computer),
        stringResource(R.string.if_it_asks_to_allow_deck)),
    ChecklistItem(Icons.Filled.Settings, stringResource(R.string.allow_bluetooth_on_the_mac),
        stringResource(R.string.on_a_mac_system_settings_privacy)),
    ChecklistItem(Icons.Filled.Refresh, stringResource(R.string.restart_deck_on_your_computer),
        stringResource(R.string.quit_deck_from_its_menu_bar))
)

/** One tappable receiver. The first gets a gentle pulse so it's obvious what to tap. */
@Composable
private fun ReceiverRow(title: String, name: String, kind: ReceiverKind, isSuggested: Boolean, onClick: () -> Unit) {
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
        ReceiverIcon(kind, 32.dp, name)
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(title, color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
            Text(if (title == name) stringResource(R.string.tap_to_connect_over_bluetooth) else name, color = DeckColors.Secondary, fontSize = 12.sp)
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
                HintRow(Icons.Filled.TouchApp, stringResource(R.string.tap_allow_nearby_devices_below_then), DeckColors.Orange)
                HintRow(Icons.Filled.Settings, stringResource(R.string.said_no_before_settings_apps_deck), DeckColors.Orange)
                PrimaryButton(stringResource(R.string.allow_nearby_devices), icon = Icons.Filled.Bluetooth) { permissions.launch(BlePermissions.required) }
            }
            BlockReason.BLUETOOTH_OFF -> {
                HintRow(Icons.Filled.BluetoothDisabled, stringResource(R.string.turn_on_bluetooth_deck_finds_your), DeckColors.Orange)
                PrimaryButton(stringResource(R.string.turn_on_bluetooth), icon = Icons.Filled.Bluetooth) {
                    try {
                        enable.launch(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE))
                    } catch (_: Exception) {
                        context.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                    }
                }
            }
            BlockReason.LOCATION_OFF -> {
                HintRow(Icons.Filled.LocationOn, stringResource(R.string.deck_doesnt_use_your_location_android), DeckColors.Orange)
                PrimaryButton(stringResource(R.string.open_location_settings), icon = Icons.Filled.Settings) {
                    context.startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                }
            }
            BlockReason.UNSUPPORTED -> HintRow(Icons.Filled.BluetoothDisabled, stringResource(R.string.deck_cant_run_on_this_device), DeckColors.Orange)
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
    SheetScreen(stringResource(R.string.help), onDone) {
        SettingsSection(stringResource(R.string.setting_up)) {
            HelpStep(1, stringResource(R.string.install_deck_on_your_computer), stringResource(R.string.its_free_for_mac_and_windows, DeckLinks.DOWNLOAD_DISPLAY))
            HelpStep(2, stringResource(R.string.open_deck_on_your_computer), stringResource(R.string.a_small_deck_icon_appears_in))
            HelpStep(3, stringResource(R.string.allow_deck_to_change_slides), stringResource(R.string.the_first_time_a_mac_asks))
            HelpStep(4, stringResource(R.string.connect_from_your_phone), stringResource(R.string.turn_on_bluetooth_on_both_open))
        }
        SettingsSection {
            SettingsRow(onClick = { shareDownloadLink(context) }) {
                Icon(Icons.Filled.Share, null, tint = DeckColors.Blue)
                Spacer(Modifier.width(12.dp))
                Text(stringResource(R.string.send_download_link), color = DeckColors.Blue, fontSize = 17.sp)
            }
        }
        SettingsSection(stringResource(R.string.common_problems)) {
            HelpTip(Icons.Filled.Bluetooth, stringResource(R.string.computer_not_showing_up), stringResource(R.string.make_sure_bluetooth_is_on_for))
            HelpTip(Icons.Filled.VpnLock, stringResource(R.string.mac_asks_about_bluetooth), stringResource(R.string.allow_it_system_settings_privacy_security))
            HelpTip(Icons.Filled.PanTool, stringResource(R.string.slides_dont_change), stringResource(R.string.click_the_deck_icon_on_your))
        }
        SettingsSection(footer = stringResource(R.string.technical_details_to_share_if_you)) {
            SettingsRow(onClick = onDiagnostics) {
                Icon(Icons.Filled.MedicalServices, null, tint = DeckColors.Blue)
                Spacer(Modifier.width(12.dp))
                Text(stringResource(R.string.connection_diagnostics), color = DeckColors.Blue, fontSize = 17.sp)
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
