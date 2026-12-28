package com.dou.deck.ui.remote

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Keyboard
import androidx.compose.material.icons.filled.LightMode
import androidx.compose.material.icons.filled.NearMe
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.PanTool
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Replay
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Slideshow
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.dou.deck.DeckApplication
import com.dou.deck.Handedness
import com.dou.deck.R
import com.dou.deck.protocol.RemoteCommand
import com.dou.deck.protocol.PointerMessage
import com.dou.deck.remote.KeyboardController
import com.dou.deck.remote.PointerController
import com.dou.deck.remote.ScrollController
import com.dou.deck.ui.HintRow
import com.dou.deck.ui.PrimaryButton
import com.dou.deck.ui.pressable
import com.dou.deck.ui.theme.DeckColors
import com.dou.deck.ui.theme.glass
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlinx.coroutines.delay

/**
 * The remote: slide controls, pointer, scroll, keyboard and timer on arcs
 * around the holding thumb. A port of `ArcRemoteView.swift`.
 */
@Composable
fun ArcRemoteScreen(onOpenSettings: () -> Unit, arrangeRequested: Boolean, onArrangeStarted: () -> Unit) {
    val app = DeckApplication.instance
    val prefs = app.prefs
    val connection = app.connection
    val timer = app.timer
    val hand = prefs.hand
    val context = androidx.compose.ui.platform.LocalContext.current

    val keyboard = remember { KeyboardController(app.haptics) }
    val pointer = remember { PointerController(context.applicationContext, prefs, app.haptics) }
    val scroll = remember { ScrollController(app.haptics) }
    remember {
        pointer.send = { message ->
            connection.sendPointer(message)
            // A click can move the receiver's caret out from under what was typed
            if (message == PointerMessage.Click) keyboard.caretMoved()
        }
        keyboard.send = { connection.sendKeyboard(it) }
        scroll.send = { connection.sendPointer(it) }
        true
    }

    // Presenting: keep the screen (and with it the Bluetooth link) awake
    val view = LocalView.current
    DisposableEffect(prefs.keepScreenOn) {
        view.keepScreenOn = prefs.keepScreenOn
        onDispose { view.keepScreenOn = false }
    }
    DisposableEffect(Unit) {
        connection.onSnap = pointer::didSnap
        onDispose {
            connection.onSnap = null
            pointer.cancel()
            scroll.unlock(quietly = true)
            keyboard.close()
        }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_PAUSE) {
        pointer.cancel()
        scroll.cancel()
    }
    // Hands the receiver its own input source back while Deck is away
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) {
        keyboard.close()
        scroll.unlock(quietly = true)
    }

    var showDisconnect by remember { mutableStateOf(false) }
    var arranging by remember { mutableStateOf(false) }
    var pickingMinutes by remember { mutableStateOf<Int?>(null) }
    // Loading may adopt an older layout; saving it back marks it as adopted
    var arrangement by remember { mutableStateOf(ArcArrangement.load(prefs).also { if (it.isCustomized) it.save(prefs) }) }
    /** The button whose size the arrange header is changing. */
    var selected by remember { mutableStateOf<ArcControl?>(null) }
    /** Shown for a moment under the time after the screen button is tapped. */
    var screenNotice by remember { mutableStateOf<Boolean?>(null) }
    var dragging by remember { mutableStateOf<ArcControl?>(null) }
    val density = LocalDensity.current
    var readoutSize by remember { mutableStateOf(with(density) { Offset(190.dp.toPx(), 110.dp.toPx()) }) }
    var statusBarHeight by remember { mutableStateOf(0) }

    fun store(value: ArcArrangement) {
        arrangement = value
        value.save(prefs)
    }

    fun startArranging() {
        selected = arrangement.main.takeIf { it !in arrangement.hidden }
        arranging = true
    }

    fun finishArranging() {
        dragging = null
        selected = null
        arranging = false
        arrangement.save(prefs)
    }

    // Settings → Customize Buttons comes back here to arrange
    LaunchedEffect(arrangeRequested) {
        if (arrangeRequested) {
            startArranging()
            onArrangeStarted()
        }
    }
    // The main button can also be picked in Settings, which opens over this screen
    LaunchedEffect(prefs.arcMainButton) {
        val stored = ArcArrangement.load(prefs)
        if (stored.main != arrangement.main) arrangement = stored
    }
    LaunchedEffect(screenNotice) {
        if (screenNotice != null) {
            delay(2_000)
            screenNotice = null
        }
    }

    // Home Screen-style jiggle while arranging
    val wobbleTime by produceState(0f, arranging) {
        if (!arranging) {
            value = 0f
            return@produceState
        }
        while (true) withFrameMillis { value = it / 1000f }
    }

    Box(
        Modifier
            .fillMaxSize()
            .drawBehind {
                // Soft light from the holding corner, so the arcs read as radiating from the thumb
                val corner = Offset(if (hand == Handedness.RIGHT) size.width else 0f, size.height)
                drawRect(Brush.radialGradient(listOf(Color.White.copy(alpha = 0.09f), Color.Transparent), corner, 560.dp.toPx()))
            }
    ) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            StatusBar(
                app.connectedTitle ?: stringResource(R.string.connected),
                Modifier.onSizeChanged { statusBarHeight = it.height }
            ) { showDisconnect = true }

            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().navigationBarsPadding()) {
                val layout = with(density) { ArcLayout(maxWidth.toPx(), maxHeight.toPx(), hand, 24.dp.toPx()) }
                val currentLayout by rememberUpdatedState(layout)

                // Keep the whole button on screen, however large it was made
                fun clamped(point: Offset, diameter: Float, layout: ArcLayout): Offset {
                    val inset = diameter / 2 + with(density) { 4.dp.toPx() }
                    return Offset(
                        point.x.coerceIn(inset, maxOf(inset, layout.width - inset)),
                        point.y.coerceIn(inset, maxOf(inset, layout.height - inset))
                    )
                }

                fun positionOf(control: ArcControl, layout: ArcLayout): Offset =
                    clamped(layout.point(arrangement.normalizedPosition(control)), arrangement.diameter(control, layout), layout)

                if (arranging) {
                    // Tapping empty space finishes arranging, like the Home Screen
                    Box(Modifier.fillMaxSize().pointerInput(Unit) { detectTapGestures { finishArranging() } })
                }

                TimerArc(
                    layout = layout,
                    timer = timer,
                    pickingMinutes = pickingMinutes,
                    // Locked while running so a stray thumb can't change the limit mid-talk
                    enabled = !arranging && !timer.isRunning && !keyboard.isActive,
                    onPicking = { minutes ->
                        if (minutes != null && minutes != pickingMinutes) app.haptics.selection()
                        pickingMinutes = minutes
                    },
                    onPicked = { minutes ->
                        timer.updateConfig { it.copy(totalDuration = if (minutes == 0) null else minutes * 60L) }
                        pickingMinutes = null
                    },
                    modifier = Modifier.graphicsLayer {
                        alpha = if (scroll.isLocked) 0.15f else if (arranging || keyboard.isActive) 0.4f else 1f
                    }
                )

                if (arranging) {
                    ArrangeHeader(
                        alignEnd = hand == Handedness.LEFT,
                        arrangement = arrangement,
                        selected = selected,
                        onChange = { store(it) },
                        onMakeMain = {
                            app.haptics.impact()
                            store(arrangement.withMain(it))
                        },
                        onReset = {
                            store(ArcArrangement())
                            selected = arrangement.main
                        },
                        onDone = { finishArranging() },
                        modifier = Modifier
                            .align(if (hand == Handedness.RIGHT) Alignment.TopStart else Alignment.TopEnd)
                            .padding(horizontal = 24.dp)
                            .padding(top = 52.dp)
                    )
                } else if (!keyboard.isActive) {
                    val origin = layout.readoutOrigin(readoutSize.x, readoutSize.y, with(density) { 16.dp.toPx() })
                    TimerReadout(
                        timer = timer,
                        pointerActive = pointer.isActive,
                        scrolling = scroll.isActive,
                        typing = keyboard.isActive,
                        pickingMinutes = pickingMinutes,
                        notice = screenNotice?.let { if (it) stringResource(R.string.screen_stays_on) else stringResource(R.string.screen_can_turn_off) },
                        alignEnd = hand == Handedness.LEFT,
                        timeSize = with(density) { (layout.unit * 0.19f).toSp() },
                        modifier = Modifier
                            .wrapContentSize(unbounded = true)
                            .onSizeChanged { readoutSize = Offset(it.width.toFloat(), it.height.toFloat()) }
                            .offset { IntOffset(origin.x.roundToInt(), origin.y.roundToInt()) }
                    )
                }

                // Whichever held button is down; the rest step back while it works
                val busy = when {
                    pointer.isActive -> ArcControl.POINTER
                    scroll.isActive -> ArcControl.SCROLL
                    else -> null
                }
                val canArrange = { !arranging && !timer.isRunning && !pointer.isActive && !scroll.isActive && !scroll.isLocked }
                val visible = ArcControl.entries.filter { it !in arrangement.hidden }

                visible.forEach { control ->
                    key(control) {
                        val diameterPx = arrangement.diameter(control, layout)
                        val diameter = with(density) { diameterPx.toDp() }
                        val center = positionOf(control, layout)
                        val seed = control.defaultDegrees.toFloat()
                        Box(
                            Modifier
                                .offset { IntOffset((center.x - diameterPx / 2).roundToInt(), (center.y - diameterPx / 2).roundToInt()) }
                                .size(diameter)
                                .zIndex(if (dragging == control || (arranging && selected == control)) 2f else 1f)
                                .graphicsLayer {
                                    alpha = if (scroll.isLocked) 0f else if ((busy != null && control != busy) || keyboard.isActive) 0.3f else 1f
                                    if (arranging) {
                                        rotationZ = sin(wobbleTime * 24 + seed) * 4.5f
                                        translationX = sin(wobbleTime * 19 + seed * 1.7f) * 1.4f * density.density
                                        translationY = cos(wobbleTime * 21 + seed * 0.6f) * 1.4f * density.density
                                    }
                                }
                                .then(
                                    if (!arranging) Modifier else Modifier.pointerInput(control) {
                                        detectTapGestures { selected = control }
                                    }.pointerInput(control, layout.width, layout.height, hand) {
                                        var origin = Offset.Zero
                                        var travel = Offset.Zero
                                        detectDragGestures(
                                            onDragStart = {
                                                origin = positionOf(control, currentLayout)
                                                travel = Offset.Zero
                                                dragging = control
                                                selected = control
                                            },
                                            onDragEnd = {
                                                dragging = null
                                                arrangement.save(prefs)
                                            },
                                            onDragCancel = {
                                                dragging = null
                                                arrangement.save(prefs)
                                            },
                                            onDrag = { change, amount ->
                                                change.consume()
                                                travel += amount
                                                val l = currentLayout
                                                val target = clamped(origin + travel, arrangement.diameter(control, l), l)
                                                arrangement = arrangement.withPosition(control, l.normalized(target))
                                            }
                                        )
                                    }
                                )
                        ) {
                            if (arranging && selected == control) {
                                Box(Modifier.requiredSize(diameter + 10.dp).align(Alignment.Center).border(3.dp, DeckColors.OnTrack, CircleShape))
                            }
                            ControlBody(
                                control = control,
                                prominent = control == arrangement.main,
                                diameter = diameter,
                                interactive = !arranging,
                                pointer = pointer,
                                scroll = scroll,
                                keyboard = keyboard,
                                canArrange = canArrange,
                                onArrange = {
                                    app.haptics.impact()
                                    startArranging()
                                },
                                onToggleScreen = {
                                    prefs.keepScreenOn = !prefs.keepScreenOn
                                    screenNotice = prefs.keepScreenOn
                                    app.haptics.impact()
                                },
                                onOpenSettings = onOpenSettings
                            )
                        }
                        if (arranging && control.isRemovable) {
                            val badge = with(density) { 40.dp.toPx() }
                            val corner = center - Offset(diameterPx / 2, diameterPx / 2)
                            RemoveBadge(
                                stringResource(R.string.hide, stringResource(control.label)),
                                Modifier
                                    .offset { IntOffset((corner.x - badge / 2 + 6.dp.toPx()).roundToInt(), (corner.y - badge / 2 + 6.dp.toPx()).roundToInt()) }
                                    .zIndex(3f)
                            ) {
                                app.haptics.key()
                                dragging = null
                                if (selected == control) selected = null
                                store(arrangement.copy(hidden = arrangement.hidden + control))
                            }
                        }
                    }
                }

                if (keyboard.isActive) {
                    // Tapping what's left of the remote puts the keyboard away
                    Box(Modifier.fillMaxSize().zIndex(4f).pointerInput(Unit) { detectTapGestures { keyboard.close() } })
                }
            }
        }

        Column(
            Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .padding(top = with(density) { statusBarHeight.toDp() })
                .zIndex(5f)
        ) {
            if (keyboard.isActive) {
                // The keyboard covers the arcs, so the readout moves into the
                // space left between the status bar and the key panel
                BoxWithConstraints(
                    Modifier.weight(1f).fillMaxWidth().padding(horizontal = 24.dp),
                    contentAlignment = if (hand == Handedness.RIGHT) Alignment.CenterStart else Alignment.CenterEnd
                ) {
                    val timeSize = with(density) { minOf(maxWidth * 0.19f, maxHeight * 0.5f).toSp() }
                    if (maxHeight > 48.dp) {
                        TimerReadout(
                            timer = timer,
                            pointerActive = pointer.isActive,
                            scrolling = scroll.isActive,
                            typing = true,
                            pickingMinutes = null,
                            alignEnd = hand == Handedness.LEFT,
                            timeSize = timeSize
                        )
                    }
                }
            } else {
                Spacer(Modifier.weight(1f))
            }
            KeyboardHost(keyboard = keyboard, pointer = pointer, hand = hand)
        }

        AnimatedVisibility(scroll.isLocked, Modifier.zIndex(8f), enter = fadeIn(), exit = fadeOut()) {
            ScrollLockSurface(scroll)
        }

        if (!prefs.hasSeenRemoteTips) {
            RemoteTipsOverlay { prefs.hasSeenRemoteTips = true }
        }
    }

    if (showDisconnect) {
        AlertDialog(
            onDismissRequest = { showDisconnect = false },
            title = { Text(stringResource(R.string.disconnect_question)) },
            text = { Text(stringResource(R.string.your_phone_will_stop_controlling_you, app.connectedTitle ?: stringResource(R.string.this_computer))) },
            confirmButton = {
                TextButton(onClick = {
                    showDisconnect = false
                    timer.pause()
                    connection.disconnect()
                }) { Text(stringResource(R.string.disconnect), color = DeckColors.Red) }
            },
            dismissButton = { TextButton(onClick = { showDisconnect = false }) { Text(stringResource(R.string.cancel)) } }
        )
    }
}

@Composable
private fun ControlBody(
    control: ArcControl,
    prominent: Boolean,
    diameter: androidx.compose.ui.unit.Dp,
    interactive: Boolean,
    pointer: PointerController,
    scroll: ScrollController,
    keyboard: KeyboardController,
    canArrange: () -> Boolean,
    onArrange: () -> Unit,
    onToggleScreen: () -> Unit,
    onOpenSettings: () -> Unit
) {
    val app = DeckApplication.instance
    val connection = app.connection
    val timer = app.timer
    val allowArrange = { !control.isHeld && canArrange() }
    when (control) {
        ArcControl.PREVIOUS -> ArcButton(
            Icons.AutoMirrored.Filled.KeyboardArrowLeft, stringResource(R.string.previous), diameter,
            prominent = prominent, enabled = interactive, actsOnPress = control.actsOnPress
        ) { connection.previousSlide() }
        ArcControl.NEXT -> ArcButton(
            Icons.AutoMirrored.Filled.KeyboardArrowRight, stringResource(R.string.next), diameter,
            prominent = prominent, enabled = interactive, actsOnPress = control.actsOnPress
        ) {
            if (app.prefs.nextClicks) connection.click() else connection.nextSlide()
        }
        ArcControl.POINTER -> PointerButton(pointer, app.prefs.pointerMode, diameter, interactive, prominent)
        ArcControl.RESET_TIMER -> ArcButton(
            Icons.Filled.Replay, stringResource(R.string.reset_timer), diameter,
            prominent = prominent, enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) {
            app.haptics.impact()
            timer.reset()
        }
        ArcControl.TOGGLE_TIMER -> ArcButton(
            if (timer.isRunning) Icons.Filled.Pause else Icons.Filled.PlayArrow,
            if (timer.isRunning) stringResource(R.string.pause_timer) else stringResource(R.string.start_timer), diameter,
            tint = if (timer.isRunning) DeckColors.Orange else DeckColors.Green,
            prominent = prominent, enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) {
            app.haptics.impact()
            timer.toggle()
        }
        ArcControl.SETTINGS -> ArcButton(
            Icons.Filled.Settings, stringResource(R.string.settings), diameter,
            prominent = prominent, enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) {
            app.haptics.impact()
            onOpenSettings()
        }
        ArcControl.KEYBOARD -> ArcButton(
            Icons.Filled.Keyboard, stringResource(R.string.keyboard), diameter,
            prominent = prominent, enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) {
            app.haptics.impact()
            keyboard.open()
        }
        ArcControl.SCROLL -> ScrollButton(scroll, diameter, interactive, prominent)
        ArcControl.KEEP_AWAKE -> ArcButton(
            if (app.prefs.keepScreenOn) Icons.Filled.LightMode else Icons.Filled.Bedtime,
            if (app.prefs.keepScreenOn) stringResource(R.string.keep_screen_on_on) else stringResource(R.string.keep_screen_on_off), diameter,
            tint = if (app.prefs.keepScreenOn) DeckColors.WrapUp else Color.White,
            prominent = prominent, enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) { onToggleScreen() }
        ArcControl.RIGHT_CLICK -> ArcButton(
            control.icon, stringResource(R.string.right_click), diameter,
            prominent = prominent, enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) { connection.rightClick() }
        ArcControl.BLACK_SCREEN -> ArcButton(
            control.icon, stringResource(control.label), diameter,
            prominent = prominent, enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) { connection.sendCommand(RemoteCommand.BLACK_SCREEN) }
        ArcControl.START_SLIDESHOW -> ArcButton(
            control.icon, stringResource(control.label), diameter,
            prominent = prominent, enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) { connection.sendCommand(RemoteCommand.START_PRESENTATION) }
        ArcControl.END_SLIDESHOW -> ArcButton(
            control.icon, stringResource(control.label), diameter,
            prominent = prominent, enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) { connection.sendCommand(RemoteCommand.END_PRESENTATION) }
    }
}

@Composable
private fun StatusBar(name: String, modifier: Modifier = Modifier, onDisconnect: () -> Unit) {
    Row(modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(8.dp).background(DeckColors.Green, CircleShape))
        Spacer(Modifier.width(8.dp))
        Text(stringResource(R.string.controlling, name), color = DeckColors.Secondary, fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 1, modifier = Modifier.weight(1f))
        Text(
            stringResource(R.string.disconnect), color = DeckColors.Red.copy(alpha = 0.8f), fontSize = 15.sp,
            modifier = Modifier.pressable(onDisconnect).padding(4.dp)
        )
    }
}

/** Replaces the timer readout while buttons are being rearranged. */
@Composable
private fun ArrangeHeader(
    alignEnd: Boolean,
    arrangement: ArcArrangement,
    /** The button last touched; its size and role can be changed here. */
    selected: ArcControl?,
    onChange: (ArcArrangement) -> Unit,
    onMakeMain: (ArcControl) -> Unit,
    onReset: () -> Unit,
    onDone: () -> Unit,
    modifier: Modifier = Modifier
) {
    val hidden = ArcControl.entries.filter { it in arrangement.hidden }
    Column(modifier.zIndex(3f), horizontalAlignment = if (alignEnd) Alignment.End else Alignment.Start) {
        Text(stringResource(R.string.arrange_buttons), color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.size(6.dp))
        Text(
            stringResource(R.string.drag_each_button_to_where_your),
            color = DeckColors.Secondary, fontSize = 15.sp, textAlign = if (alignEnd) TextAlign.End else TextAlign.Start
        )
        Row(Modifier.padding(top = 14.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(
                stringResource(R.string.done), color = Color.Black, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                modifier = Modifier.background(Color.White, CircleShape).pressable(onDone).padding(horizontal = 18.dp, vertical = 9.dp)
            )
            if (arrangement.isCustomized) {
                Text(
                    stringResource(R.string.reset), color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.glass(CircleShape).pressable(onReset).padding(horizontal = 18.dp, vertical = 9.dp)
                )
            }
        }
        if (selected != null) {
            Row(Modifier.padding(top = 14.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(selected.icon, null, tint = Color.White, modifier = Modifier.size(20.dp))
                Text(stringResource(selected.label), color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                if (selected == arrangement.main) {
                    Text(stringResource(R.string.main_button_badge), color = DeckColors.OnTrack, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                } else {
                    Text(
                        stringResource(R.string.make_main), color = Color.Black, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.background(DeckColors.OnTrack, CircleShape).pressable({ onMakeMain(selected) }).padding(horizontal = 12.dp, vertical = 6.dp)
                    )
                }
            }
            val sizeLabel = stringResource(R.string.button_size)
            Slider(
                value = arrangement.sizeOf(selected),
                onValueChange = { onChange(arrangement.withSize(selected, it)) },
                valueRange = ArcArrangement.SIZE_RANGE,
                colors = SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = DeckColors.OnTrack, inactiveTrackColor = Color.White.copy(alpha = 0.2f)),
                modifier = Modifier.widthIn(max = 220.dp).semantics { contentDescription = sizeLabel }
            )
        }
        AnimatedVisibility(hidden.isNotEmpty(), enter = fadeIn(), exit = fadeOut()) {
            Column(Modifier.padding(top = 14.dp), horizontalAlignment = if (alignEnd) Alignment.End else Alignment.Start) {
                Text(stringResource(R.string.hidden), color = DeckColors.Secondary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                // Hidden buttons wait here; tap one to put it back
                Row(
                    Modifier.horizontalScroll(rememberScrollState()).padding(4.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    hidden.forEach { control ->
                        key(control) {
                            AnimatedVisibility(true, enter = scaleIn() + fadeIn(), exit = scaleOut() + fadeOut()) {
                                Box(Modifier.size(52.dp).pressable({ onChange(arrangement.copy(hidden = arrangement.hidden - control)) })) {
                                    Box(
                                        Modifier.align(Alignment.BottomEnd).size(48.dp).glass(CircleShape),
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Icon(control.icon, stringResource(R.string.add, stringResource(control.label)), tint = Color.White, modifier = Modifier.size(22.dp))
                                    }
                                    Box(
                                        Modifier.size(18.dp).background(DeckColors.OnTrack, CircleShape),
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Icon(Icons.Filled.Add, null, tint = Color.Black, modifier = Modifier.size(12.dp))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/** Shown once, the first time someone connects. */
@Composable
private fun RemoteTipsOverlay(onDismiss: () -> Unit) {
    Box(
        Modifier
            .fillMaxSize()
            .zIndex(10f)
            .background(Color.Black.copy(alpha = 0.75f))
            .pointerInput(Unit) { detectTapGestures { onDismiss() } },
        contentAlignment = Alignment.Center
    ) {
        Column(
            Modifier
                .padding(horizontal = 20.dp)
                .background(Color(0xFF1C1C1E).copy(alpha = 0.96f), RoundedCornerShape(24.dp))
                .pointerInput(Unit) { detectTapGestures { } }
                .padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.CheckCircle, null, tint = DeckColors.Green)
                Spacer(Modifier.width(8.dp))
                Text(stringResource(R.string.youre_connected), color = DeckColors.Green, fontSize = 20.sp, fontWeight = FontWeight.Bold)
            }
            HintRow(Icons.Filled.Slideshow, stringResource(R.string.on_your_computer_start_your_slideshow), Color.White)
            HintRow(Icons.Filled.NearMe, stringResource(R.string.hold_the_big_white_button_and), Color.White)
            HintRow(Icons.AutoMirrored.Filled.KeyboardArrowRight, stringResource(R.string.tap_the_arrows_on_either_side), Color.White)
            HintRow(Icons.Filled.SwapVert, stringResource(R.string.hold_the_scroll_button_and_slide), Color.White)
            HintRow(Icons.Filled.PanTool, stringResource(R.string.touch_and_hold_any_other_button), Color.White)
            HintRow(Icons.Filled.Timer, stringResource(R.string.press_on_the_timer_to_track), Color.White)
            HintRow(Icons.Filled.Notifications, stringResource(R.string.while_connected_the_timer_also_shows), Color.White)
            PrimaryButton(stringResource(R.string.got_it), onClick = onDismiss)
        }
    }
}
