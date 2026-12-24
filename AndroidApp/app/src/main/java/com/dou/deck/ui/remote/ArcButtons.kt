package com.dou.deck.ui.remote

import android.os.Build
import android.view.RoundedCorner
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.NearMe
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dou.deck.PointerMode
import com.dou.deck.R
import com.dou.deck.remote.PointerController
import com.dou.deck.remote.ScrollController
import com.dou.deck.ui.theme.DeckColors

/** How long a button is held before the remote goes into arrange mode. */
private const val ARRANGE_HOLD_MS = 800L

/**
 * A round button on the arcs. Tap for its action; a long press (where
 * allowed) starts arranging instead. With `actsOnPress` the action runs on
 * touch, without waiting for the finger to lift. A port of `ArcButton`.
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
    actsOnPress: Boolean = false,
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
                            if (actsOnPress) {
                                click()
                                waitForUpOrCancellation()?.consume()
                                return@awaitEachGesture
                            }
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
fun PointerButton(pointer: PointerController, mode: PointerMode, diameter: Dp, interactive: Boolean = true, prominent: Boolean = false) {
    HeldButton(
        icon = if (mode == PointerMode.AIM) Icons.Filled.NearMe else Icons.Filled.TouchApp,
        label = if (mode == PointerMode.AIM) stringResource(R.string.pointer_aim_description)
        else stringResource(R.string.pointer_trackpad_description),
        active = pointer.isActive,
        prominent = prominent,
        diameter = diameter,
        modifier = if (!interactive) Modifier else Modifier.holdAndSlide(
            onBegin = { pointer.pressBegan() },
            onMove = { dx, dy, t -> pointer.dragChanged(dx, dy, t) },
            onEnd = { pointer.pressEnded() },
            onCancel = { pointer.cancel() }
        )
    )
}

/** Hold and slide to scroll what is under the receiver's cursor; double-tap to lock scrolling on. */
@Composable
fun ScrollButton(scroll: ScrollController, diameter: Dp, interactive: Boolean = true, prominent: Boolean = false) {
    val lockLabel = stringResource(R.string.lock_scrolling)
    HeldButton(
        icon = Icons.Filled.SwapVert,
        label = stringResource(R.string.scroll_hold_and_slide_to_scroll),
        active = scroll.isActive,
        prominent = prominent,
        diameter = diameter,
        modifier = if (!interactive) Modifier else Modifier
            .semantics { customActions = listOf(CustomAccessibilityAction(lockLabel) { scroll.lock(); true }) }
            .scrollGesture(scroll)
    )
}

private fun Modifier.scrollGesture(scroll: ScrollController) = holdAndSlide(
    onBegin = { scroll.pressBegan() },
    onMove = { dx, dy, t -> scroll.dragChanged(dx, dy, t) },
    onEnd = { scroll.pressEnded() },
    onCancel = { scroll.cancel() }
)

/**
 * Covers the whole remote while scrolling is locked: a slide anywhere scrolls.
 * A double tap or a still long press puts the buttons back. The glowing edge
 * says the screen is in another mode, and the ring fills as a press unlocks it.
 */
@Composable
fun ScrollLockSurface(scroll: ScrollController, modifier: Modifier = Modifier) {
    val edge by animateFloatAsState(if (scroll.isActive) 0.9f else 0.5f, tween(150), label = "edge")
    val ring by animateFloatAsState(
        if (scroll.isUnlocking) 1f else 0f,
        if (scroll.isUnlocking) tween(ScrollController.UNLOCK_HOLD_MS.toInt(), easing = LinearEasing) else tween(150),
        label = "unlock"
    )
    val unlockLabel = stringResource(R.string.unlock_scrolling)
    val view = LocalView.current
    // The device's own corner radius in pixels (0 = square); older Android doesn't tell
    val screenCorner = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        (view.rootWindowInsets?.getRoundedCorner(RoundedCorner.POSITION_TOP_LEFT)?.radius ?: 0).toFloat()
    } else null
    Box(
        modifier
            .fillMaxSize()
            // Clear enough that the timer stays readable
            .background(Color.Black.copy(alpha = 0.25f))
            .drawBehind {
                // Centered on the screen's edge, so only the inner half shows
                val width = 6.dp.toPx()
                val corner = CornerRadius(screenCorner ?: 40.dp.toPx())
                // A few wide, faint strokes make the glow
                for (step in 4 downTo 0) {
                    drawRoundRect(
                        DeckColors.OnTrack.copy(alpha = if (step == 0) edge else edge * 0.10f),
                        cornerRadius = corner, style = Stroke(width * (1 + step * 1.5f))
                    )
                }
            }
            .semantics(mergeDescendants = true) {
                role = Role.Button
                onClick(unlockLabel) { scroll.unlock(); true }
            }
            .scrollGesture(scroll),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier.navigationBarsPadding().padding(horizontal = 40.dp).padding(bottom = 96.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Box(
                Modifier
                    .size(124.dp)
                    .drawBehind {
                        val width = 5.dp.toPx()
                        drawArc(
                            Color.White, startAngle = -90f, sweepAngle = 360f * ring, useCenter = false,
                            topLeft = Offset(width / 2, width / 2), size = Size(size.width - width, size.height - width),
                            style = Stroke(width, cap = StrokeCap.Round)
                        )
                    },
                contentAlignment = Alignment.Center
            ) {
                Box(Modifier.size(104.dp).background(DeckColors.OnTrack, CircleShape), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.SwapVert, null, tint = Color.Black, modifier = Modifier.size(52.dp))
                }
            }
            Spacer(Modifier.size(14.dp))
            Text(stringResource(R.string.scrolling_is_locked_on), color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
            Spacer(Modifier.size(6.dp))
            Text(
                stringResource(R.string.slide_anywhere_to_scroll_double_tap),
                color = DeckColors.Secondary, fontSize = 15.sp, textAlign = TextAlign.Center
            )
        }
    }
}

@Composable
private fun HeldButton(icon: ImageVector, label: String, active: Boolean, prominent: Boolean, diameter: Dp, modifier: Modifier) {
    val scale by animateFloatAsState(if (active) 1.15f else 1f, tween(150), label = "held")
    val filled = active || prominent
    Box(
        Modifier
            .size(diameter)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .clip(CircleShape)
            .background(Color.White.copy(alpha = if (active) 1f else if (prominent) 0.94f else 0.10f), CircleShape)
            .border(1.dp, Color.White.copy(alpha = if (filled) 0f else 0.14f), CircleShape)
            .semantics {
                contentDescription = label
                role = Role.Button
            }
            .then(modifier),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            icon, null, tint = if (filled) Color.Black else Color.White,
            modifier = Modifier.size(diameter * (if (prominent) 0.5f else 0.42f))
        )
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
