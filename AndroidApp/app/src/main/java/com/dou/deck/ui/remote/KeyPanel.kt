package com.dou.deck.ui.remote

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardReturn
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.EditNote
import androidx.compose.material.icons.filled.KeyboardHide
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import com.dou.deck.DeckApplication
import com.dou.deck.Handedness
import com.dou.deck.R
import com.dou.deck.protocol.KeyboardMessage
import com.dou.deck.protocol.StripKey
import com.dou.deck.remote.KeyboardController
import com.dou.deck.remote.PointerController
import com.dou.deck.ui.pressable
import com.dou.deck.ui.theme.DeckColors
import com.dou.deck.ui.theme.glass
import kotlin.math.abs
import kotlin.math.hypot
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val BarHeight = 46.dp

/**
 * Owns the phone keyboard while typing on the receiver: the hidden capture
 * field, focus and IME visibility, and the key panel that sits on the IME.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun KeyboardHost(keyboard: KeyboardController, pointer: PointerController, hand: Handedness, modifier: Modifier = Modifier) {
    val captureLabel = stringResource(R.string.type_on_computer)
    val captureFocus = remember { FocusRequester() }
    val ime = LocalSoftwareKeyboardController.current
    val focusManager = LocalFocusManager.current
    val imeVisible by rememberUpdatedState(WindowInsets.isImeVisible)

    Column(modifier.fillMaxWidth().imePadding()) {
        // The invisible text field that owns the IME. Text lands on another
        // machine, where silent rewrites would surprise: no autocorrect.
        BasicTextField(
            value = keyboard.captureValue,
            onValueChange = keyboard::onCaptureChanged,
            singleLine = true,
            keyboardOptions = KeyboardOptions(
                capitalization = KeyboardCapitalization.None,
                autoCorrectEnabled = false,
                keyboardType = KeyboardType.Text,
                imeAction = ImeAction.Send
            ),
            keyboardActions = KeyboardActions(onSend = { keyboard.returnPressed() }, onDone = { keyboard.returnPressed() }),
            textStyle = TextStyle(color = Color.Transparent),
            cursorBrush = SolidColor(Color.Transparent),
            modifier = Modifier
                .size(1.dp)
                .alpha(0f)
                .focusRequester(captureFocus)
                .semantics { contentDescription = captureLabel }
        )

        AnimatedVisibility(
            keyboard.isActive,
            enter = slideInVertically { it } + fadeIn(),
            exit = slideOutVertically { it } + fadeOut()
        ) {
            KeyPanel(keyboard, pointer, hand)
        }
        if (!keyboard.isActive) Box(Modifier.navigationBarsPadding())
    }

    LaunchedEffect(keyboard.isActive, keyboard.isComposing) {
        if (keyboard.isActive) {
            if (!keyboard.isComposing) {
                captureFocus.requestFocus()
                ime?.show()
            }
        } else {
            focusManager.clearFocus(force = true)
            ime?.hide()
        }
    }

    // The system took the keyboard away (back gesture, hide key): stop typing
    LaunchedEffect(keyboard.isActive) {
        if (!keyboard.isActive) return@LaunchedEffect
        var seen = false
        snapshotFlow { imeVisible }.collect { visible ->
            if (visible) {
                seen = true
            } else if (seen) {
                // Moving focus to the message box can blink the IME
                delay(350)
                if (!imeVisible && keyboard.isActive) keyboard.close()
            }
        }
    }

    BackHandler(enabled = keyboard.isActive) { keyboard.close() }
}

/**
 * Sits on top of the IME so pointing, clicking and typing all happen without
 * putting the keyboard away. A port of `KeyPanel`: the typed echo (or the
 * message box) with the pointer beside it, then ⌘ + message-box toggle, a
 * scrolling strip of keys, and the arrow pad with the dismiss key.
 */
@Composable
private fun KeyPanel(keyboard: KeyboardController, pointer: PointerController, hand: Handedness) {
    val prefs = DeckApplication.instance.prefs
    Column(
        Modifier
            .fillMaxWidth()
            // A near miss between groups must not fall through to the remote
            .pointerInput(Unit) { detectTapGestures { } }
            .padding(horizontal = 12.dp)
            .padding(bottom = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (hand == Handedness.LEFT) PointerButton(pointer, prefs.pointerMode, BarHeight)
            MessageCard(keyboard, hand, Modifier.weight(1f))
            if (hand == Handedness.RIGHT) PointerButton(pointer, prefs.pointerMode, BarHeight)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            val strip = StripKey.decode(prefs.stripKeys)
            if (hand == Handedness.RIGHT) {
                ActionGroup(keyboard)
                KeyStrip(keyboard, strip, Modifier.weight(1f))
                ArrowGroup(keyboard, hand)
            } else {
                ArrowGroup(keyboard, hand)
                KeyStrip(keyboard, strip, Modifier.weight(1f))
                ActionGroup(keyboard)
            }
        }
    }
}

@Composable
private fun MessageCard(keyboard: KeyboardController, hand: Handedness, modifier: Modifier) {
    Column(
        modifier
            .heightIn(min = BarHeight)
            .glass(RoundedCornerShape(23.dp))
            .padding(start = 16.dp, end = if (keyboard.isComposing) 6.dp else 16.dp, bottom = if (keyboard.isComposing) 6.dp else 0.dp)
    ) {
        if (keyboard.isComposing) {
            // Pull down to go back to typing straight onto the receiver
            Box(
                Modifier
                    .fillMaxWidth()
                    .height(16.dp)
                    .pointerInput(Unit) {
                        var total = 0f
                        detectVerticalDragGestures(
                            onDragStart = { total = 0f },
                            onDragEnd = { if (total > 16.dp.toPx()) keyboard.toggleCompose() }
                        ) { change, amount ->
                            change.consume()
                            total += amount
                        }
                    },
                contentAlignment = Alignment.Center
            ) {
                Box(Modifier.size(36.dp, 4.dp).background(Color.White.copy(alpha = 0.3f), CircleShape))
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                ComposeField(keyboard, Modifier.weight(1f))
                Spacer8()
                SendButton(keyboard)
            }
        } else {
            Echo(keyboard, hand)
        }
    }
}

@Composable
private fun Spacer8() = Box(Modifier.width(8.dp))

@Composable
private fun Echo(keyboard: KeyboardController, hand: Handedness) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = BarHeight),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = if (hand == Handedness.RIGHT) Arrangement.Start else Arrangement.End
    ) {
        when {
            keyboard.armed.isNotEmpty() -> Text(
                stringResource(R.string.next_key, KeyboardMessage.symbols(keyboard.armed)),
                color = DeckColors.Secondary, fontSize = 15.sp, fontWeight = FontWeight.Medium
            )
            keyboard.draft.isEmpty() -> Text(stringResource(R.string.type_or_dictate), color = DeckColors.Secondary, fontSize = 15.sp, fontWeight = FontWeight.Medium)
            else -> {
                // Show the end of what was typed, where the caret is
                Text(
                    keyboard.draft.takeLast(80), color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Light,
                    maxLines = 1, overflow = TextOverflow.Clip, softWrap = false,
                    modifier = Modifier.weight(1f, fill = false)
                )
                Box(Modifier.padding(start = 3.dp).size(1.5.dp, 22.dp).background(Color.White.copy(alpha = 0.6f), CircleShape))
            }
        }
    }
}

/** The message box: an ordinary, visible field; nothing reaches the receiver until sent. */
@Composable
private fun ComposeField(keyboard: KeyboardController, modifier: Modifier) {
    val messageLabel = stringResource(R.string.message)
    val focus = remember { FocusRequester() }
    val ime = LocalSoftwareKeyboardController.current
    LaunchedEffect(Unit) {
        focus.requestFocus()
        ime?.show()
    }
    BasicTextField(
        value = keyboard.message,
        onValueChange = keyboard::onMessageChanged,
        singleLine = true,
        textStyle = TextStyle(color = Color.White, fontSize = 17.sp),
        cursorBrush = SolidColor(Color.White),
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send),
        keyboardActions = KeyboardActions(onSend = { keyboard.sendMessage() }),
        modifier = modifier
            .height(34.dp)
            .focusRequester(focus)
            .onPreviewKeyEvent { event ->
                // Nothing left in the box: Backspace on the receiver instead
                if (event.key == Key.Backspace && event.type == KeyEventType.KeyDown && keyboard.message.text.isEmpty()) {
                    keyboard.messageBackspaceWhenEmpty()
                    true
                } else {
                    false
                }
            }
            .semantics { contentDescription = messageLabel },
        decorationBox = { inner ->
            Box(contentAlignment = Alignment.CenterStart) {
                if (keyboard.message.text.isEmpty()) Text(stringResource(R.string.message_your_computer), color = Color.White.copy(alpha = 0.4f), fontSize = 17.sp)
                inner()
            }
        }
    )
}

@Composable
private fun SendButton(keyboard: KeyboardController) {
    val empty = keyboard.message.text.isEmpty()
    val sendLabel = if (empty) stringResource(R.string.return_key) else stringResource(R.string.send_to_computer)
    Box(
        Modifier
            .size(34.dp)
            .background(Color.White.copy(alpha = if (empty) 0.12f else 0.94f), CircleShape)
            .pressable({ keyboard.sendMessage() }, scaleTo = 0.92f)
            .semantics { contentDescription = sendLabel },
        contentAlignment = Alignment.Center
    ) {
        Icon(
            if (empty) Icons.AutoMirrored.Filled.KeyboardReturn else Icons.Filled.ArrowUpward, null,
            tint = if (empty) Color.White.copy(alpha = 0.6f) else Color.Black, modifier = Modifier.size(18.dp)
        )
    }
}

// MARK: - Bar

@Composable
private fun ActionGroup(keyboard: KeyboardController) {
    Row(Modifier.glass(CircleShape).padding(horizontal = 4.dp)) {
        BarKey(stringResource(R.string.command), lit = KeyboardMessage.Modifier.COMMAND in keyboard.armed, onClick = { keyboard.toggle(KeyboardMessage.Modifier.COMMAND) }) {
            Text("⌘", fontSize = 17.sp, color = it)
        }
        BarKey(stringResource(R.string.message_box), lit = keyboard.isComposing, onClick = { keyboard.toggleCompose() }) {
            Icon(Icons.Filled.EditNote, null, tint = it, modifier = Modifier.size(20.dp))
        }
    }
}

@Composable
private fun KeyStrip(keyboard: KeyboardController, keys: List<StripKey>, modifier: Modifier) {
    if (keys.isEmpty()) {
        // Every key taken out: keep the other two groups at the ends
        Box(modifier)
        return
    }
    Box(modifier.height(BarHeight).glass(CircleShape)) {
        Row(
            Modifier
                .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                .drawWithContent {
                    drawContent()
                    // Keys fade out at both ends, the hint that there are more
                    drawRect(
                        Brush.horizontalGradient(
                            0f to Color.Transparent, 0.1f to Color.Black, 0.9f to Color.Black, 1f to Color.Transparent
                        ),
                        blendMode = BlendMode.DstIn
                    )
                }
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 8.dp)
        ) {
            keys.forEach { key ->
                val modifier = key.modifier
                BarKey(
                    key.label,
                    lit = modifier != null && modifier in keyboard.armed,
                    onClick = {
                        if (modifier != null) keyboard.toggle(modifier) else key.key?.let { keyboard.press(it) }
                    }
                ) { color ->
                    Text(key.face, color = color, fontSize = if (key.face.length > 1) 15.sp else 17.sp, fontWeight = FontWeight.Medium)
                }
            }
        }
    }
}

@Composable
private fun ArrowGroup(keyboard: KeyboardController, hand: Handedness) {
    Row(Modifier.zIndex(1f).glass(CircleShape).padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        if (hand == Handedness.LEFT) DismissKey(keyboard)
        ArrowPad(keyboard)
        if (hand == Handedness.RIGHT) DismissKey(keyboard)
    }
}

@Composable
private fun DismissKey(keyboard: KeyboardController) {
    BarKey(stringResource(R.string.hide_keyboard), onClick = { keyboard.dismiss() }) {
        Icon(Icons.Filled.KeyboardHide, null, tint = it, modifier = Modifier.size(20.dp))
    }
}

@Composable
private fun BarKey(label: String, lit: Boolean = false, onClick: () -> Unit, content: @Composable (Color) -> Unit) {
    Box(
        Modifier
            .size(42.dp, BarHeight)
            .pressable(onClick, scaleTo = 0.92f)
            .semantics {
                contentDescription = label
                selected = lit
            },
        contentAlignment = Alignment.Center
    ) {
        Box(
            Modifier.size(42.dp, 34.dp).background(Color.White.copy(alpha = if (lit) 0.94f else 0f), CircleShape),
            contentAlignment = Alignment.Center
        ) {
            content(if (lit) Color.Black else Color.White)
        }
    }
}

// MARK: - Arrow pad

private val ArrowKeys = listOf(KeyboardMessage.Key.RIGHT, KeyboardMessage.Key.DOWN, KeyboardMessage.Key.LEFT, KeyboardMessage.Key.UP)

/**
 * Hold and slide towards an arrow: that key goes out at once and repeats
 * until the thumb lifts or comes back to the middle. Sliding round to another
 * side changes direction without lifting.
 */
@Composable
private fun ArrowPad(keyboard: KeyboardController) {
    val padLabel = stringResource(R.string.arrow_keys_hold_and_slide_towards)
    val arrowLabels = mapOf(
        KeyboardMessage.Key.UP to stringResource(R.string.up),
        KeyboardMessage.Key.DOWN to stringResource(R.string.down),
        KeyboardMessage.Key.LEFT to stringResource(R.string.left),
        KeyboardMessage.Key.RIGHT to stringResource(R.string.right)
    )
    var held by remember { mutableStateOf(false) }
    var direction by remember { mutableStateOf<KeyboardMessage.Key?>(null) }
    val scope = rememberCoroutineScope()
    val state = remember { object { var job: Job? = null; var didPress = false } }

    fun update(dx: Float, dy: Float) {
        val distance = hypot(dx, dy)
        val next = when {
            distance < 8f -> null                // Back in the middle: stop
            distance < 14f -> direction          // Not far enough to pick
            abs(dx) > abs(dy) -> if (dx > 0) KeyboardMessage.Key.RIGHT else KeyboardMessage.Key.LEFT
            else -> if (dy > 0) KeyboardMessage.Key.DOWN else KeyboardMessage.Key.UP
        }
        if (next == direction) return
        direction = next
        state.job?.cancel()
        val key = next ?: return
        state.didPress = true
        keyboard.press(key, keepModifiers = true)
        state.job = scope.launch {
            // Like a held key: a pause, then a steady run
            delay(400)
            while (true) {
                keyboard.press(key, keepModifiers = true, isRepeat = true)
                delay(70)
            }
        }
    }

    fun stop() {
        state.job?.cancel()
        state.job = null
        direction = null
        held = false
        // Modifiers armed for this hold are spent once an arrow has gone out
        if (state.didPress) keyboard.releaseModifiers()
        state.didPress = false
    }

    Box(
        Modifier
            .size(42.dp, BarHeight)
            .zIndex(if (held) 1f else 0f)
            .semantics {
                contentDescription = padLabel
                customActions = ArrowKeys.map { key ->
                    CustomAccessibilityAction(arrowLabels.getValue(key)) { keyboard.press(key); true }
                }
            }
            .holdAndSlide(
                onBegin = { held = true },
                onMove = { dx, dy, _ -> update(dx, dy) },
                onEnd = { stop() }
            ),
        contentAlignment = Alignment.Center
    ) {
        Canvas(
            Modifier
                .size(42.dp)
                .graphicsLayer {
                    val scale = if (held) 1.5f else 1f
                    scaleX = scale
                    scaleY = scale
                }
        ) {
            val c = center
            val r = size.minDimension / 2
            if (held) {
                drawCircle(Color(0xFF2C2C2E), r)
                direction?.let { key ->
                    val angle = ArrowKeys.indexOf(key) * 90f
                    drawArc(Color.White.copy(alpha = 0.94f), angle - 45f, 90f, useCenter = true, topLeft = Offset(c.x - r, c.y - r), size = Size(r * 2, r * 2))
                }
                drawCircle(Color.White.copy(alpha = 0.2f), r, style = Stroke(1.dp.toPx()))
            } else {
                drawCircle(Color.White, 13.5.dp.toPx() - 0.8.dp.toPx(), style = Stroke(1.6.dp.toPx()))
            }
            drawCircle(Color.White, 3.5.dp.toPx())
            ArrowKeys.forEachIndexed { index, key ->
                rotate(index * 90f, c) {
                    val reach = (if (held) 13f else 8.5f).dp.toPx()
                    val s = 2.5.dp.toPx()
                    val tip = Offset(c.x + reach + s, c.y)
                    val path = Path().apply {
                        moveTo(tip.x, tip.y)
                        lineTo(tip.x - s * 1.6f, tip.y - s)
                        lineTo(tip.x - s * 1.6f, tip.y + s)
                        close()
                    }
                    drawPath(path, if (key == direction) Color.Black else Color.White)
                }
            }
        }
    }
}
