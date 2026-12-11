package com.dou.deck.ui.remote

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.NearMe
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.dou.deck.PointerMode
import com.dou.deck.remote.PointerController
import com.dou.deck.remote.ScrollController

/** How long a button is held before the remote goes into arrange mode. */
private const val ARRANGE_HOLD_MS = 800L

/**
 * A round button on the arcs. Tap for its action; a long press (where
 * allowed) starts arranging instead. A port of `ArcButton`.
 */
@Composable
fun ArcButton(
    icon: ImageVector,
    label: String,
    diameter: Dp,
    modifier: Modifier = Modifier,
    prominent: Boolean = false,
    tint: Color = Color.White,
    enabled: Boolean = true,
    canArrange: () -> Boolean = { false },
    onArrange: () -> Unit = {},
    onClick: () -> Unit
) {
    var pressed by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(if (pressed) 0.92f else 1f, tween(120), label = "press")
    val click by rememberUpdatedState(onClick)
    val arrangeAllowed by rememberUpdatedState(canArrange)
    val arrange by rememberUpdatedState(onArrange)

    Box(
        modifier
            .size(diameter)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
                alpha = if (pressed) 0.75f else 1f
            }
            .clip(CircleShape)
            .background(if (prominent) Color.White.copy(alpha = 0.94f) else Color.White.copy(alpha = 0.10f), CircleShape)
            .border(1.dp, Color.White.copy(alpha = if (prominent) 0f else 0.14f), CircleShape)
            .semantics {
                contentDescription = label
                role = Role.Button
                onClick { click(); true }
            }
            .then(
                if (!enabled) Modifier else Modifier.pointerInput(Unit) {
                    awaitEachGesture {
                        awaitFirstDown(requireUnconsumed = false)
                        pressed = true
                        try {
                            var finished = false
                            val up = withTimeoutOrNull(ARRANGE_HOLD_MS) { waitForUpOrCancellation().also { finished = true } }
                            when {
                                up != null -> {
                                    up.consume()
                                    click()
                                }
                                finished -> Unit   // Slid off: cancelled
                                arrangeAllowed() -> {
                                    arrange()
                                    waitForUpOrCancellation()
                                }
                                else -> waitForUpOrCancellation()?.let {
                                    it.consume()
                                    click()
                                }
                            }
                        } finally {
                            pressed = false
                        }
                    }
                }
            ),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            icon, contentDescription = null,
            tint = if (prominent) Color.Black else tint,
            modifier = Modifier.size(diameter * (if (prominent) 0.5f else 0.42f))
        )
    }
}

/**
 * Press, then slide anywhere: reports the travel since the press (in dp)
 * until the finger lifts. `onCancel` runs instead of `onEnd` if the gesture
 * is torn down (the screen left, the app backgrounded).
 */
fun Modifier.holdAndSlide(
    onBegin: () -> Unit,
    onMove: (dx: Float, dy: Float, timeMillis: Long) -> Unit,
    onEnd: () -> Unit,
    onCancel: () -> Unit = onEnd
): Modifier = pointerInput(Unit) {
    awaitEachGesture {
        val down = awaitFirstDown(requireUnconsumed = false)
        down.consume()
        onBegin()
        var ended = false
        try {
            while (true) {
                val event = awaitPointerEvent()
                val change: PointerInputChange = event.changes.firstOrNull { it.id == down.id } ?: break
                if (!change.pressed) {
                    change.consume()
                    break
                }
                // Keeps reporting after the finger leaves the button
                val travel = change.position - down.position
                onMove(travel.x / density, travel.y / density, change.uptimeMillis)
                change.consume()
            }
            ended = true
        } finally {
            if (ended) onEnd() else onCancel()
        }
    }
}

/** Hold to move the cursor (aim the phone, or slide the thumb); tap to click. */
@Composable
fun PointerButton(pointer: PointerController, mode: PointerMode, diameter: Dp, interactive: Boolean = true) {
    HeldButton(
        icon = if (mode == PointerMode.AIM) Icons.Filled.NearMe else Icons.Filled.TouchApp,
        label = if (mode == PointerMode.AIM) "Pointer. Hold and point the phone to move the cursor. Tap to click."
        else "Pointer. Hold and slide across the screen to move the cursor. Tap to click.",
        active = pointer.isActive,
        diameter = diameter,
        modifier = if (!interactive) Modifier else Modifier.holdAndSlide(
            onBegin = { pointer.pressBegan() },
            onMove = { dx, dy, t -> pointer.dragChanged(dx, dy, t) },
            onEnd = { pointer.pressEnded() },
            onCancel = { pointer.cancel() }
        )
    )
}

/** Hold and slide to scroll what is under the receiver's cursor. */
@Composable
fun ScrollButton(scroll: ScrollController, diameter: Dp, interactive: Boolean = true) {
    HeldButton(
        icon = Icons.Filled.SwapVert,
        label = "Scroll. Hold and slide to scroll what is under the cursor.",
        active = scroll.isActive,
        diameter = diameter,
        modifier = if (!interactive) Modifier else Modifier.holdAndSlide(
            onBegin = { scroll.pressBegan() },
            onMove = { dx, dy, t -> scroll.dragChanged(dx, dy, t) },
            onEnd = { scroll.pressEnded() }
        )
    )
}

@Composable
private fun HeldButton(icon: ImageVector, label: String, active: Boolean, diameter: Dp, modifier: Modifier) {
    val scale by animateFloatAsState(if (active) 1.15f else 1f, tween(150), label = "held")
    Box(
        Modifier
            .size(diameter)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .clip(CircleShape)
            .background(if (active) Color.White else Color.White.copy(alpha = 0.10f), CircleShape)
            .border(1.dp, Color.White.copy(alpha = 0.14f), CircleShape)
            .semantics {
                contentDescription = label
                role = Role.Button
            }
            .then(modifier),
        contentAlignment = Alignment.Center
    ) {
        Icon(icon, null, tint = if (active) Color.Black else Color.White, modifier = Modifier.size(diameter * 0.42f))
    }
}

/** The minus on a wobbling button, like the Home Screen's. */
@Composable
fun RemoveBadge(label: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Box(
        modifier
            .size(40.dp)
            .semantics {
                contentDescription = label
                role = Role.Button
            }
            .pointerInput(Unit) {
                awaitEachGesture {
                    awaitFirstDown().consume()
                    waitForUpOrCancellation()?.let {
                        it.consume()
                        onClick()
                    }
                }
            },
        contentAlignment = Alignment.Center
    ) {
        Box(Modifier.size(24.dp).background(Color.White.copy(alpha = 0.94f), CircleShape), contentAlignment = Alignment.Center) {
            Icon(Icons.Filled.Remove, null, tint = Color.Black, modifier = Modifier.size(16.dp))
        }
    }
}
