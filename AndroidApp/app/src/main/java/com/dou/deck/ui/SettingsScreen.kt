package com.dou.deck.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.Keyboard
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.RemoveCircle
import androidx.compose.material.icons.filled.Vibration
import androidx.compose.material.icons.filled.WorkspacePremium
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dou.deck.DeckApplication
import com.dou.deck.Handedness
import com.dou.deck.HapticStrength
import com.dou.deck.PointerMode
import com.dou.deck.billing.SubscriptionStatus
import com.dou.deck.protocol.SnapStrength
import com.dou.deck.protocol.StripKey
import com.dou.deck.timer.TimerConfig
import com.dou.deck.ui.theme.DeckColors

/** Remote settings. A port of `RemoteSettingsView`. */
@Composable
fun SettingsScreen(onDone: () -> Unit, onKeyboardBar: () -> Unit, onSubscription: () -> Unit) {
    val app = DeckApplication.instance
    val prefs = app.prefs
    val timer = app.timer
    val config = timer.config

    SheetScreen("Settings", onDone) {
        SettingsSection("Holding hand", "Controls arc around the thumb of the hand holding the phone.") {
            Box(Modifier.padding(12.dp)) {
                SegmentedControl(Handedness.entries, prefs.hand, { it.label }, { prefs.hand = it })
            }
        }

        SettingsSection(
            "Next button",
            "Sends a left click at the computer's cursor instead of the right arrow key. Use it for slides or apps that advance on click."
        ) {
            ToggleRow("Next Button Left-Clicks", prefs.nextClicks) { prefs.nextClicks = it }
        }

        val pointerFooter = (if (prefs.pointerMode == PointerMode.AIM)
            "Hold the pointer button and aim the phone to move the cursor. Tap it to click."
        else
            "Hold the pointer button and slide your thumb across the screen to move the cursor, like a trackpad. Tap it to click.") +
            " Spotlight dims the computer's screen around the cursor while you hold. Snap to Buttons pulls the cursor onto nearby buttons and links; keep moving to pull away. A stronger snap reaches farther and holds longer." +
            (if (prefs.pointerMode == PointerMode.AIM && !app.hasGyroscope) " This phone has no gyroscope, so Aim can't move the cursor: use Trackpad." else "")
        SettingsSection("Pointer", pointerFooter) {
            Box(Modifier.padding(12.dp)) {
                SegmentedControl(PointerMode.entries, prefs.pointerMode, { it.label }, { prefs.pointerMode = it })
            }
            SettingsDivider()
            ToggleRow("Spotlight", prefs.pointerSpotlight) { prefs.pointerSpotlight = it }
            SettingsDivider()
            ToggleRow("Snap to Buttons", prefs.pointerSnap) { prefs.pointerSnap = it }
            if (prefs.pointerSnap) {
                SettingsRow { Text("Snap Strength", color = Color.White, fontSize = 17.sp) }
                Box(Modifier.padding(start = 12.dp, end = 12.dp, bottom = 12.dp)) {
                    SegmentedControl(SnapStrength.entries, prefs.snapStrength, { it.label }, { prefs.snapStrength = it })
                }
            }
            SettingsDivider()
            SliderRow(prefs.pointerSensitivity.toFloat(), 0.4f..2.5f, "Slow", "Fast") { prefs.pointerSensitivity = it.toDouble() }
        }

        SettingsSection(
            "Haptics",
            "Choose how strong taps feel for buttons, keys and pointer gestures. Adjust the tap when the cursor snaps to a button or link separately. How different the levels feel depends on your phone. These settings leave timer alerts unchanged."
        ) {
            SettingsRow { Text("Controls", color = Color.White, fontSize = 17.sp) }
            Box(Modifier.padding(start = 12.dp, end = 12.dp, bottom = 12.dp)) {
                SegmentedControl(HapticStrength.entries, prefs.hapticStrength, { it.label }, {
                    prefs.hapticStrength = it
                    app.haptics.impact(it)
                })
            }
            SettingsDivider()
            SettingsRow { Text("Snap to Buttons", color = Color.White, fontSize = 17.sp) }
            Box(Modifier.padding(start = 12.dp, end = 12.dp, bottom = 12.dp)) {
                SegmentedControl(HapticStrength.entries, prefs.snapHapticStrength, { it.label }, {
                    prefs.snapHapticStrength = it
                    app.haptics.snap(it)
                })
            }
        }

        SettingsSection("Keyboard", "Choose the keys in the strip above the phone keyboard and their order.") {
            SettingsRow(onClick = onKeyboardBar) {
                Icon(Icons.Filled.Keyboard, null, tint = DeckColors.Blue)
                Spacer(Modifier.width(12.dp))
                Text("Keyboard Bar", color = Color.White, fontSize = 17.sp, modifier = Modifier.weight(1f))
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = DeckColors.Secondary)
            }
        }

        SettingsSection("Timer", "Receive haptic feedback at intervals during your presentation.") {
            ToggleRow("Haptic Alerts", config.isEnabled) { on -> timer.updateConfig { it.copy(isEnabled = on) } }
        }

        SettingsSection("Interval") {
            TimerConfig.presets.forEachIndexed { index, (name, interval) ->
                if (index > 0) SettingsDivider()
                CheckRow(name, config.vibrationInterval == interval) { timer.updateConfig { it.copy(vibrationInterval = interval) } }
            }
        }

        SettingsSection("Duration", "Set total duration for progress tracking and overtime alerts.") {
            TimerConfig.durationPresets.forEachIndexed { index, (name, duration) ->
                if (index > 0) SettingsDivider()
                CheckRow(name, config.totalDuration == duration) { timer.updateConfig { it.copy(totalDuration = duration) } }
            }
        }

        SettingsSection {
            SettingsRow(onClick = { timer.testVibration() }) {
                Icon(Icons.Filled.Vibration, null, tint = DeckColors.Blue)
                Spacer(Modifier.width(12.dp))
                Text("Test Haptic", color = DeckColors.Blue, fontSize = 17.sp)
            }
        }

        SettingsSection("Deck Pro") {
            SettingsRow(onClick = onSubscription) {
                Icon(Icons.Filled.WorkspacePremium, null, tint = DeckColors.Orange)
                Spacer(Modifier.width(12.dp))
                Text(
                    when (val status = app.subscriptions.status) {
                        SubscriptionStatus.Subscribed -> "Subscribed"
                        is SubscriptionStatus.Trial -> "Trial: ${status.daysRemaining} day${if (status.daysRemaining == 1) "" else "s"} left"
                        else -> "Subscription"
                    },
                    color = Color.White, fontSize = 17.sp, modifier = Modifier.weight(1f)
                )
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = DeckColors.Secondary)
            }
        }
    }
}

/** Pick the keys in the strip above the keyboard and their order. A port of `StripKeyEditor`. */
@Composable
fun StripKeyEditorScreen(onDone: () -> Unit) {
    val prefs = DeckApplication.instance.prefs
    val keys = StripKey.decode(prefs.stripKeys)
    val unused = StripKey.entries.filter { it !in keys }
    fun store(list: List<StripKey>) {
        prefs.stripKeys = StripKey.encode(list)
    }

    SheetScreen("Keyboard Bar", onDone) {
        SettingsSection("In the bar", "Use the arrows to change the order. Keys run left to right in the strip above the keyboard.") {
            if (keys.isEmpty()) {
                SettingsRow { Text("No keys. Add some below.", color = DeckColors.Secondary, fontSize = 17.sp) }
            }
            keys.forEachIndexed { index, key ->
                if (index > 0) SettingsDivider()
                SettingsRow {
                    Icon(
                        Icons.Filled.RemoveCircle, "Remove ${key.label}", tint = DeckColors.Red,
                        modifier = Modifier.size(24.dp).pressable({ store(keys - key) })
                    )
                    Spacer(Modifier.width(12.dp))
                    KeyFace(key)
                    Spacer(Modifier.width(12.dp))
                    Text(key.label, color = Color.White, fontSize = 17.sp, modifier = Modifier.weight(1f))
                    Icon(
                        Icons.Filled.KeyboardArrowUp, "Move ${key.label} left",
                        tint = if (index > 0) Color.White else DeckColors.Tertiary,
                        modifier = Modifier.size(32.dp).pressable({
                            if (index > 0) store(keys.toMutableList().apply { add(index - 1, removeAt(index)) })
                        }, enabled = index > 0)
                    )
                    Icon(
                        Icons.Filled.KeyboardArrowDown, "Move ${key.label} right",
                        tint = if (index < keys.lastIndex) Color.White else DeckColors.Tertiary,
                        modifier = Modifier.size(32.dp).pressable({
                            if (index < keys.lastIndex) store(keys.toMutableList().apply { add(index + 1, removeAt(index)) })
                        }, enabled = index < keys.lastIndex)
                    )
                }
            }
        }

        if (unused.isNotEmpty()) {
            SettingsSection("More keys") {
                unused.forEachIndexed { index, key ->
                    if (index > 0) SettingsDivider()
                    SettingsRow(onClick = { store(keys + key) }) {
                        Icon(Icons.Filled.AddCircle, "Add ${key.label}", tint = DeckColors.Green, modifier = Modifier.size(24.dp))
                        Spacer(Modifier.width(12.dp))
                        KeyFace(key)
                        Spacer(Modifier.width(12.dp))
                        Text(key.label, color = Color.White, fontSize = 17.sp)
                    }
                }
            }
        }

        SettingsSection {
            val isDefault = prefs.stripKeys == StripKey.DEFAULT_STORED
            SettingsRow(onClick = if (isDefault) null else ({ prefs.stripKeys = StripKey.DEFAULT_STORED })) {
                Text("Reset to Default", color = if (isDefault) DeckColors.Tertiary else DeckColors.Blue, fontSize = 17.sp)
            }
        }
    }
}

@Composable
private fun KeyFace(key: StripKey) {
    Box(
        Modifier.size(48.dp, 30.dp).background(Color.White.copy(alpha = 0.12f), CircleShape),
        contentAlignment = Alignment.Center
    ) {
        Text(key.face, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Medium)
    }
}
