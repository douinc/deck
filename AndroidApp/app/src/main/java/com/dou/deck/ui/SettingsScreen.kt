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
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Keyboard
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.PanTool
import androidx.compose.material.icons.filled.RemoveCircle
import androidx.compose.material.icons.filled.Usb
import androidx.compose.material.icons.filled.Vibration
import androidx.compose.material.icons.filled.WorkspacePremium
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dou.deck.DeckApplication
import com.dou.deck.Handedness
import com.dou.deck.HapticStrength
import com.dou.deck.PointerMode
import com.dou.deck.R
import com.dou.deck.billing.SubscriptionStatus
import com.dou.deck.protocol.SnapStrength
import com.dou.deck.protocol.StripKey
import com.dou.deck.timer.TimerConfig
import com.dou.deck.ui.remote.ArcArrangement
import com.dou.deck.ui.remote.ArcControl
import com.dou.deck.ui.theme.DeckColors
import com.dou.deck.ui.remote.TIMER_MAX_MINUTES
import kotlin.math.roundToInt

/** Remote settings. A port of `RemoteSettingsView`. */
@Composable
fun SettingsScreen(onDone: () -> Unit, onCustomizeButtons: () -> Unit, onKeyboardBar: () -> Unit, onReceivers: () -> Unit, onSubscription: () -> Unit) {
    val app = DeckApplication.instance
    val prefs = app.prefs
    val timer = app.timer
    val config = timer.config

    SheetScreen(stringResource(R.string.settings), onDone) {
        SettingsSection(stringResource(R.string.holding_hand), stringResource(R.string.controls_arc_around_the_thumb_of)) {
            Box(Modifier.padding(12.dp)) {
                SegmentedControl(Handedness.entries, prefs.hand, { stringResource(it.label) }, { prefs.hand = it })
            }
        }

        SettingsSection(
            stringResource(R.string.buttons),
            stringResource(R.string.buttons_footer)
        ) {
            val arrangement = ArcArrangement.decode(prefs.arcMainButton, prefs.arcPositions, prefs.arcSizes, prefs.hiddenControls, prefs.addedControls)
            var choosing by remember { mutableStateOf(false) }
            Box {
                SettingsRow(onClick = { choosing = true }) {
                    Text(stringResource(R.string.main_button), color = Color.White, fontSize = 17.sp, modifier = Modifier.weight(1f))
                    Text(stringResource(arrangement.main.label), color = DeckColors.Secondary, fontSize = 17.sp)
                    Icon(Icons.Filled.KeyboardArrowDown, null, tint = DeckColors.Secondary)
                }
                DropdownMenu(expanded = choosing, onDismissRequest = { choosing = false }) {
                    ArcControl.entries.forEach { control ->
                        DropdownMenuItem(
                            text = { Text(stringResource(control.label)) },
                            leadingIcon = { Icon(control.icon, null) },
                            trailingIcon = { if (control == arrangement.main) Icon(Icons.Filled.Check, null, tint = DeckColors.Blue) },
                            onClick = {
                                choosing = false
                                arrangement.withMain(control).save(prefs)
                            }
                        )
                    }
                }
            }
            SettingsDivider()
            SettingsRow(onClick = onCustomizeButtons) {
                Icon(Icons.Filled.PanTool, null, tint = DeckColors.Blue)
                Spacer(Modifier.width(12.dp))
                Text(stringResource(R.string.customize_buttons), color = Color.White, fontSize = 17.sp, modifier = Modifier.weight(1f))
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = DeckColors.Secondary)
            }
        }

        SettingsSection(
            stringResource(R.string.next_button),
            stringResource(R.string.next_button_footer)
        ) {
            ToggleRow(stringResource(R.string.next_button_left_clicks), prefs.nextClicks) { prefs.nextClicks = it }
        }

        val pointerFooter = (if (prefs.pointerMode == PointerMode.AIM)
            stringResource(R.string.pointer_footer_aim)
        else
            stringResource(R.string.pointer_footer_trackpad)) +
            " " + stringResource(R.string.spotlight_dims_the_computers_screen_around) +
            (if (prefs.pointerMode == PointerMode.AIM && !app.hasGyroscope) " " + stringResource(R.string.this_phone_has_no_gyroscope_so) else "") +
            "\n\n" + stringResource(R.string.usb_receiver_limits)
        SettingsSection(stringResource(R.string.pointer), pointerFooter) {
            Box(Modifier.padding(12.dp)) {
                SegmentedControl(PointerMode.entries, prefs.pointerMode, { stringResource(it.label) }, { prefs.pointerMode = it })
            }
            SettingsDivider()
            ToggleRow(stringResource(R.string.spotlight), prefs.pointerSpotlight) { prefs.pointerSpotlight = it }
            SettingsDivider()
            ToggleRow(stringResource(R.string.snap_to_buttons), prefs.pointerSnap) { prefs.pointerSnap = it }
            if (prefs.pointerSnap) {
                SettingsRow { Text(stringResource(R.string.snap_strength), color = Color.White, fontSize = 17.sp) }
                Box(Modifier.padding(start = 12.dp, end = 12.dp, bottom = 12.dp)) {
                    SegmentedControl(SnapStrength.entries, prefs.snapStrength, { stringResource(it.label) }, { prefs.snapStrength = it })
                }
            }
            SettingsDivider()
            SliderRow(prefs.pointerSensitivity.toFloat(), 0.4f..2.5f, stringResource(R.string.slow), stringResource(R.string.fast)) { prefs.pointerSensitivity = it.toDouble() }
        }

        SettingsSection(
            stringResource(R.string.haptics),
            stringResource(R.string.choose_how_strong_taps_feel_for)
        ) {
            SettingsRow { Text(stringResource(R.string.controls), color = Color.White, fontSize = 17.sp) }
            Box(Modifier.padding(start = 12.dp, end = 12.dp, bottom = 12.dp)) {
                SegmentedControl(HapticStrength.entries, prefs.hapticStrength, { stringResource(it.label) }, {
                    prefs.hapticStrength = it
                    app.haptics.impact(it)
                })
            }
            SettingsDivider()
            SettingsRow { Text(stringResource(R.string.snap_to_buttons), color = Color.White, fontSize = 17.sp) }
            Box(Modifier.padding(start = 12.dp, end = 12.dp, bottom = 12.dp)) {
                SegmentedControl(HapticStrength.entries, prefs.snapHapticStrength, { stringResource(it.label) }, {
                    prefs.snapHapticStrength = it
                    app.haptics.snap(it)
                })
            }
        }

        SettingsSection(stringResource(R.string.keyboard), stringResource(R.string.choose_the_keys_in_the_strip)) {
            SettingsRow(onClick = onKeyboardBar) {
                Icon(Icons.Filled.Keyboard, null, tint = DeckColors.Blue)
                Spacer(Modifier.width(12.dp))
                Text(stringResource(R.string.keyboard_bar), color = Color.White, fontSize = 17.sp, modifier = Modifier.weight(1f))
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = DeckColors.Secondary)
            }
        }

        SettingsSection(footer = stringResource(R.string.usb_receivers_footer)) {
            SettingsRow(onClick = onReceivers) {
                Icon(Icons.Filled.Usb, null, tint = DeckColors.Blue)
                Spacer(Modifier.width(12.dp))
                Text(stringResource(R.string.usb_receivers), color = Color.White, fontSize = 17.sp, modifier = Modifier.weight(1f))
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = DeckColors.Secondary)
            }
        }

        SettingsSection(stringResource(R.string.timer), stringResource(R.string.keep_screen_on_stops_your_phone)) {
            ToggleRow(stringResource(R.string.keep_screen_on_setting), prefs.keepScreenOn) { prefs.keepScreenOn = it }
            SettingsDivider()
            ToggleRow(stringResource(R.string.haptic_alerts), config.isEnabled) { on -> timer.updateConfig { it.copy(isEnabled = on) } }
        }

        SettingsSection(footer = stringResource(R.string.set_total_duration_for_progress_tracking)) {
            // The interval's stops aren't evenly spaced in time, so the slider moves over their positions
            TimerSliderRow(
                stringResource(R.string.interval), durationLabel(config.vibrationInterval),
                TimerConfig.intervals.indexOfLast { it <= config.vibrationInterval }.coerceAtLeast(0), TimerConfig.intervals.lastIndex
            ) { index -> timer.updateConfig { it.copy(vibrationInterval = TimerConfig.intervals[index]) } }
            SettingsDivider()
            TimerSliderRow(
                stringResource(R.string.duration), durationLabel(config.totalDuration),
                ((config.totalDuration ?: 0) / TimerConfig.DURATION_STEP.toFloat()).roundToInt(), (TIMER_MAX_MINUTES * 60 / TimerConfig.DURATION_STEP).toInt()
            ) { stop -> timer.updateConfig { it.copy(totalDuration = if (stop == 0) null else stop * TimerConfig.DURATION_STEP) } }
        }

        SettingsSection {
            SettingsRow(onClick = { timer.testVibration() }) {
                Icon(Icons.Filled.Vibration, null, tint = DeckColors.Blue)
                Spacer(Modifier.width(12.dp))
                Text(stringResource(R.string.test_haptic), color = DeckColors.Blue, fontSize = 17.sp)
            }
        }

        SettingsSection("Deck Pro") {
            SettingsRow(onClick = onSubscription) {
                Icon(Icons.Filled.WorkspacePremium, null, tint = DeckColors.Orange)
                Spacer(Modifier.width(12.dp))
                Text(
                    when (val status = app.subscriptions.status) {
                        SubscriptionStatus.Subscribed -> stringResource(R.string.subscribed)
                        is SubscriptionStatus.Trial -> pluralStringResource(R.plurals.trial_days_left, status.daysRemaining, status.daysRemaining)
                        else -> stringResource(R.string.subscription)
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

    SheetScreen(stringResource(R.string.keyboard_bar), onDone) {
        SettingsSection(stringResource(R.string.in_the_bar), stringResource(R.string.use_the_arrows_to_change_the)) {
            if (keys.isEmpty()) {
                SettingsRow { Text(stringResource(R.string.no_keys_add_some_below), color = DeckColors.Secondary, fontSize = 17.sp) }
            }
            keys.forEachIndexed { index, key ->
                if (index > 0) SettingsDivider()
                SettingsRow {
                    Icon(
                        Icons.Filled.RemoveCircle, stringResource(R.string.remove, key.label), tint = DeckColors.Red,
                        modifier = Modifier.size(24.dp).pressable({ store(keys - key) })
                    )
                    Spacer(Modifier.width(12.dp))
                    KeyFace(key)
                    Spacer(Modifier.width(12.dp))
                    Text(key.label, color = Color.White, fontSize = 17.sp, modifier = Modifier.weight(1f))
                    Icon(
                        Icons.Filled.KeyboardArrowUp, stringResource(R.string.move_left, key.label),
                        tint = if (index > 0) Color.White else DeckColors.Tertiary,
                        modifier = Modifier.size(32.dp).pressable({
                            if (index > 0) store(keys.toMutableList().apply { add(index - 1, removeAt(index)) })
                        }, enabled = index > 0)
                    )
                    Icon(
                        Icons.Filled.KeyboardArrowDown, stringResource(R.string.move_right, key.label),
                        tint = if (index < keys.lastIndex) Color.White else DeckColors.Tertiary,
                        modifier = Modifier.size(32.dp).pressable({
                            if (index < keys.lastIndex) store(keys.toMutableList().apply { add(index + 1, removeAt(index)) })
                        }, enabled = index < keys.lastIndex)
                    )
                }
            }
        }

        if (unused.isNotEmpty()) {
            SettingsSection(stringResource(R.string.more_keys)) {
                unused.forEachIndexed { index, key ->
                    if (index > 0) SettingsDivider()
                    SettingsRow(onClick = { store(keys + key) }) {
                        Icon(Icons.Filled.AddCircle, stringResource(R.string.add, key.label), tint = DeckColors.Green, modifier = Modifier.size(24.dp))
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
                Text(stringResource(R.string.reset_to_default), color = if (isDefault) DeckColors.Tertiary else DeckColors.Blue, fontSize = 17.sp)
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

/** "30 sec", "5 min", or "No limit" for null. */
@Composable
private fun durationLabel(seconds: Long?): String = when {
    seconds == null -> stringResource(R.string.no_limit)
    seconds < 60 -> stringResource(R.string.seconds, seconds.toInt())
    else -> stringResource(R.string.minutes, (seconds / 60).toInt())
}
