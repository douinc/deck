package com.dou.deck.ui.remote

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Keyboard
import androidx.compose.material.icons.filled.NearMe
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PanTool
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Replay
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Slideshow
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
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

/**
 * The remote: slide controls, pointer, scroll, keyboard and timer on arcs
 * around the holding thumb. A port of `ArcRemoteView.swift`.
 */
@Composable
fun ArcRemoteScreen(onOpenSettings: () -> Unit) {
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
    DisposableEffect(Unit) {
        connection.onSnap = pointer::didSnap
        view.keepScreenOn = true
        onDispose {
            connection.onSnap = null
            view.keepScreenOn = false
            pointer.cancel()
            scroll.pressEnded()
            keyboard.close()
        }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_PAUSE) {
        pointer.cancel()
        scroll.pressEnded()
    }
    // Hands the receiver its own input source back while Deck is away
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { keyboard.close() }

    var showDisconnect by remember { mutableStateOf(false) }
    var arranging by remember { mutableStateOf(false) }
    var pickingMinutes by remember { mutableStateOf<Int?>(null) }
    var positions by remember { mutableStateOf(ArcControl.decodePositions(prefs.arcPositions)) }
    var hidden by remember { mutableStateOf(ArcControl.decodeHidden(prefs.hiddenControls)) }
    var dragging by remember { mutableStateOf<ArcControl?>(null) }
    val density = LocalDensity.current
    var readoutSize by remember { mutableStateOf(with(density) { Offset(190.dp.toPx(), 110.dp.toPx()) }) }
    var statusBarHeight by remember { mutableStateOf(0) }

    fun savePositions() {
        prefs.arcPositions = ArcControl.encodePositions(positions)
    }

    fun setHidden(value: Set<ArcControl>) {
        hidden = value
        prefs.hiddenControls = ArcControl.encodeHidden(value)
    }

    fun finishArranging() {
        dragging = null
        arranging = false
        savePositions()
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
                connection.connectedName ?: "Connected",
                Modifier.onSizeChanged { statusBarHeight = it.height }
            ) { showDisconnect = true }

            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().navigationBarsPadding()) {
                val layout = with(density) { ArcLayout(maxWidth.toPx(), maxHeight.toPx(), hand, 24.dp.toPx()) }
                val currentLayout by rememberUpdatedState(layout)

                fun positionOf(control: ArcControl): Offset {
                    positions[control]?.let { return layout.point(it) }
                    val radius = when (control.ring) {
                        ArcControl.Ring.POCKET -> layout.pocketRadius
                        ArcControl.Ring.INNER -> layout.innerRadius
                        ArcControl.Ring.OUTER -> layout.outerRadius
                    }
                    return layout.point(radius, control.defaultDegrees)
                }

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
                    modifier = Modifier.graphicsLayer { alpha = if (arranging || keyboard.isActive) 0.4f else 1f }
                )

                if (arranging) {
                    ArrangeHeader(
                        alignEnd = hand == Handedness.LEFT,
                        canReset = positions.isNotEmpty() || hidden.isNotEmpty(),
                        hidden = ArcControl.entries.filter { it in hidden },
                        onAdd = { setHidden(hidden - it) },
                        onReset = {
                            positions = emptyMap()
                            savePositions()
                            setHidden(emptySet())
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
                val canArrange = { !arranging && !timer.isRunning && !pointer.isActive && !scroll.isActive }
                val visible = ArcControl.entries.filter { it !in hidden }

                visible.forEach { control ->
                    key(control) {
                        val diameterPx = if (control == ArcControl.NEXT) layout.primaryDiameter else layout.secondaryDiameter
                        val diameter = with(density) { diameterPx.toDp() }
                        val center = positionOf(control)
                        val seed = control.defaultDegrees.toFloat()
                        Box(
                            Modifier
                                .offset { IntOffset((center.x - diameterPx / 2).roundToInt(), (center.y - diameterPx / 2).roundToInt()) }
                                .size(diameter)
                                .zIndex(if (dragging == control) 2f else 1f)
                                .graphicsLayer {
                                    alpha = if ((busy != null && control != busy) || keyboard.isActive) 0.3f else 1f
                                    if (arranging) {
                                        rotationZ = sin(wobbleTime * 24 + seed) * 4.5f
                                        translationX = sin(wobbleTime * 19 + seed * 1.7f) * 1.4f * density.density
                                        translationY = cos(wobbleTime * 21 + seed * 0.6f) * 1.4f * density.density
                                    }
                                }
                                .then(
                                    if (!arranging) Modifier else Modifier.pointerInput(control, layout.width, layout.height, hand) {
                                        var origin = Offset.Zero
                                        var travel = Offset.Zero
                                        detectDragGestures(
                                            onDragStart = {
                                                origin = positionOf(control)
                                                travel = Offset.Zero
                                                dragging = control
                                            },
                                            onDragEnd = {
                                                dragging = null
                                                savePositions()
                                            },
                                            onDragCancel = {
                                                dragging = null
                                                savePositions()
                                            },
                                            onDrag = { change, amount ->
                                                change.consume()
                                                travel += amount
                                                val l = currentLayout
                                                // Keep the whole button on screen
                                                val inset = diameterPx / 2 + 4.dp.toPx()
                                                val x = (origin.x + travel.x).coerceIn(inset, l.width - inset)
                                                val y = (origin.y + travel.y).coerceIn(inset, l.height - inset)
                                                positions = positions + (control to l.normalized(Offset(x, y)))
                                            }
                                        )
                                    }
                                )
                        ) {
                            ControlBody(
                                control = control,
                                diameter = diameter,
                                interactive = !arranging,
                                pointer = pointer,
                                scroll = scroll,
                                keyboard = keyboard,
                                canArrange = canArrange,
                                onArrange = {
                                    app.haptics.impact()
                                    arranging = true
                                },
                                onOpenSettings = onOpenSettings
                            )
                        }
                        if (arranging && control.isRemovable) {
                            val badge = with(density) { 40.dp.toPx() }
                            val corner = center - Offset(diameterPx / 2, diameterPx / 2)
                            RemoveBadge(
                                "Hide ${control.label}",
                                Modifier
                                    .offset { IntOffset((corner.x - badge / 2 + 6.dp.toPx()).roundToInt(), (corner.y - badge / 2 + 6.dp.toPx()).roundToInt()) }
                                    .zIndex(3f)
                            ) {
                                dragging = null
                                setHidden(hidden + control)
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

        if (!prefs.hasSeenRemoteTips) {
            RemoteTipsOverlay { prefs.hasSeenRemoteTips = true }
        }
    }

    if (showDisconnect) {
        AlertDialog(
            onDismissRequest = { showDisconnect = false },
            title = { Text("Disconnect?") },
            text = { Text("Your phone will stop controlling ${connection.connectedName ?: "this computer"}. You can reconnect anytime.") },
            confirmButton = {
                TextButton(onClick = {
                    showDisconnect = false
                    timer.pause()
                    connection.disconnect()
                }) { Text("Disconnect", color = DeckColors.Red) }
            },
            dismissButton = { TextButton(onClick = { showDisconnect = false }) { Text("Cancel") } }
        )
    }
}

@Composable
private fun ControlBody(
    control: ArcControl,
    diameter: androidx.compose.ui.unit.Dp,
    interactive: Boolean,
    pointer: PointerController,
    scroll: ScrollController,
    keyboard: KeyboardController,
    canArrange: () -> Boolean,
    onArrange: () -> Unit,
    onOpenSettings: () -> Unit
) {
    val app = DeckApplication.instance
    val connection = app.connection
    val timer = app.timer
    val allowArrange = { !control.isHeld && canArrange() }
    when (control) {
        ArcControl.PREVIOUS -> ArcButton(
            Icons.AutoMirrored.Filled.KeyboardArrowLeft, "Previous", diameter,
            enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) { connection.previousSlide() }
        ArcControl.NEXT -> ArcButton(
            Icons.AutoMirrored.Filled.KeyboardArrowRight, "Next", diameter, prominent = true,
            enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) {
            if (app.prefs.nextClicks) connection.click() else connection.nextSlide()
        }
        ArcControl.POINTER -> PointerButton(pointer, app.prefs.pointerMode, diameter, interactive)
        ArcControl.RESET_TIMER -> ArcButton(
            Icons.Filled.Replay, "Reset timer", diameter,
            enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) { timer.reset() }
        ArcControl.TOGGLE_TIMER -> ArcButton(
            if (timer.isRunning) Icons.Filled.Pause else Icons.Filled.PlayArrow,
            if (timer.isRunning) "Pause timer" else "Start timer", diameter,
            tint = if (timer.isRunning) DeckColors.Orange else DeckColors.Green,
            enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) { timer.toggle() }
        ArcControl.SETTINGS -> ArcButton(
            Icons.Filled.Settings, "Settings", diameter,
            enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) { onOpenSettings() }
        ArcControl.KEYBOARD -> ArcButton(
            Icons.Filled.Keyboard, "Keyboard", diameter,
            enabled = interactive, canArrange = allowArrange, onArrange = onArrange
        ) { keyboard.open() }
        ArcControl.SCROLL -> ScrollButton(scroll, diameter, interactive)
    }
}

@Composable
private fun StatusBar(name: String, modifier: Modifier = Modifier, onDisconnect: () -> Unit) {
    Row(modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(8.dp).background(DeckColors.Green, CircleShape))
        Spacer(Modifier.width(8.dp))
        Text("Controlling $name", color = DeckColors.Secondary, fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 1, modifier = Modifier.weight(1f))
        Text(
            "Disconnect", color = DeckColors.Red.copy(alpha = 0.8f), fontSize = 15.sp,
            modifier = Modifier.pressable(onDisconnect).padding(4.dp)
        )
    }
}

/** Replaces the timer readout while buttons are being rearranged. */
@Composable
private fun ArrangeHeader(
    alignEnd: Boolean,
    canReset: Boolean,
    hidden: List<ArcControl>,
    onAdd: (ArcControl) -> Unit,
    onReset: () -> Unit,
    onDone: () -> Unit,
    modifier: Modifier = Modifier
) {
    Column(modifier.zIndex(3f), horizontalAlignment = if (alignEnd) Alignment.End else Alignment.Start) {
        Text("Arrange Buttons", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.size(6.dp))
        Text(
            "Drag each button to where your thumb wants it. Tap − to hide one you don't use.",
            color = DeckColors.Secondary, fontSize = 15.sp, textAlign = if (alignEnd) TextAlign.End else TextAlign.Start
        )
        Row(Modifier.padding(top = 14.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(
                "Done", color = Color.Black, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                modifier = Modifier.background(Color.White, CircleShape).pressable(onDone).padding(horizontal = 18.dp, vertical = 9.dp)
            )
            if (canReset) {
                Text(
                    "Reset", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.glass(CircleShape).pressable(onReset).padding(horizontal = 18.dp, vertical = 9.dp)
                )
            }
        }
        AnimatedVisibility(hidden.isNotEmpty(), enter = fadeIn(), exit = fadeOut()) {
            Column(Modifier.padding(top = 14.dp), horizontalAlignment = if (alignEnd) Alignment.End else Alignment.Start) {
                Text("Hidden", color = DeckColors.Secondary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                // Hidden buttons wait here; tap one to put it back
                Row(
                    Modifier.horizontalScroll(rememberScrollState()).padding(4.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    hidden.forEach { control ->
                        key(control) {
                            AnimatedVisibility(true, enter = scaleIn() + fadeIn(), exit = scaleOut() + fadeOut()) {
                                Box(Modifier.size(52.dp).pressable({ onAdd(control) })) {
                                    Box(
                                        Modifier.align(Alignment.BottomEnd).size(48.dp).glass(CircleShape),
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Icon(control.icon, "Add ${control.label}", tint = Color.White, modifier = Modifier.size(22.dp))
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
                Text("You're connected!", color = DeckColors.Green, fontSize = 20.sp, fontWeight = FontWeight.Bold)
            }
            HintRow(Icons.Filled.Slideshow, "On your computer, start your slideshow and click on it once so it's in front.", Color.White)
            HintRow(Icons.AutoMirrored.Filled.KeyboardArrowRight, "Tap the big white button for the next slide.", Color.White)
            HintRow(Icons.AutoMirrored.Filled.KeyboardArrowLeft, "Tap the arrow below it to go back.", Color.White)
            HintRow(Icons.Filled.NearMe, "Hold the pointer button and aim your phone to move the cursor. Tap it to click.", Color.White)
            HintRow(Icons.Filled.PanTool, "Touch and hold any other button to rearrange the layout to fit your thumb.", Color.White)
            HintRow(Icons.Filled.Timer, "Press ▶ on the timer to track your talk. Your phone gently buzzes to keep you on time.", Color.White)
            HintRow(Icons.Filled.Notifications, "While connected, the timer also shows in your notifications.", Color.White)
            PrimaryButton("Got It", onClick = onDismiss)
        }
    }
}
