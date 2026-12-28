package com.dou.deck.ui.remote

import android.text.format.DateFormat
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dou.deck.R
import com.dou.deck.timer.PresentationTimer
import com.dou.deck.ui.theme.DeckColors
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.delay
import kotlin.math.abs
import kotlin.math.pow
import kotlin.math.roundToInt

const val TIMER_MAX_MINUTES = 90

/** A tick per minute would blur into a band; every fifth, longer one is a quarter hour. */
private const val TICKS = TIMER_MAX_MINUTES / 3

/**
 * Time gauge on an arc concentric with the button rows, drawn like a watch's
 * chapter ring: a hairline track, one tick every three minutes, and a glowing head.
 * While the timer is stopped, sliding along the arc sets the limit. A port of
 * `TimerArc` in `ArcRemoteView.swift`.
 */
@Composable
fun TimerArc(
    layout: ArcLayout,
    timer: PresentationTimer,
    pickingMinutes: Int?,
    enabled: Boolean,
    onPicking: (Int?) -> Unit,
    onPicked: (Int) -> Unit,
    modifier: Modifier = Modifier
) {
    val density = LocalDensity.current
    val start = layout.timerStartDegrees
    val end = layout.timerEndDegrees
    val picking = pickingMinutes != null

    val total = timer.config.totalDuration
    val isOverTime = !picking && total != null && timer.elapsedTime >= total
    val target: Float = when {
        pickingMinutes != null -> pickingMinutes.toFloat() / TIMER_MAX_MINUTES
        // Same scale as the drag, so the bar rests exactly where it was set
        timer.remainingTime != null -> (timer.remainingTime!!.toFloat() / (TIMER_MAX_MINUTES * 60)).coerceAtMost(1f)
        else -> (timer.elapsedTime % 60) / 60f
    }
    val fraction by animateFloatAsState(
        target,
        if (picking) snap() else tween(if (target == 0f) 200 else 1000, easing = LinearEasing),
        label = "fraction"
    )
    val color: Color = when {
        picking -> Color.White
        timer.progress == null -> Color.White
        else -> DeckColors.timerTint(timer.progress!!)
    }
    val grow = if (picking) ArcLayout.PHI else 1f
    val measurer = rememberTextMeasurer()

    val currentEnabled by rememberUpdatedState(enabled)
    val currentLayout by rememberUpdatedState(layout)
    val currentOnPicking by rememberUpdatedState(onPicking)
    val currentOnPicked by rememberUpdatedState(onPicked)
    val band = with(density) { 28.dp.toPx() }
    val slop = with(density) { 6.dp.toPx() }

    Canvas(
        modifier
            .fillMaxSize()
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    val l = currentLayout
                    if (!currentEnabled) return@awaitEachGesture
                    // Generous touch band around the thin stroke
                    val distance = l.distanceFromPivot(down.position)
                    val angle = l.degreesAt(down.position)
                    if (abs(distance - l.timerRadius) > band || angle < l.timerStartDegrees - 4 || angle > l.timerEndDegrees + 4) {
                        return@awaitEachGesture
                    }
                    var dragging = false
                    var last: Int? = null
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (!change.pressed) {
                            if (dragging) currentOnPicked(minutes(l, change.position))
                            break
                        }
                        if (!dragging && (change.position - down.position).getDistance() < slop) continue
                        dragging = true
                        change.consume()
                        val minutes = minutes(l, change.position)
                        if (minutes != last) {
                            last = minutes
                            currentOnPicking(minutes)
                        }
                    }
                    if (dragging) currentOnPicking(null)
                }
            }
    ) {
        val hairline = 1.dp.toPx()
        val barWidth = hairline * ArcLayout.PHI.pow(2)      // ≈ 2.6
        val headDiameter = hairline * ArcLayout.PHI.pow(5)  // ≈ 11

        // Chapter ring: ticks just outside the track, every fifth φ² longer
        val gap = 6.dp.toPx()
        val minor = 5.dp.toPx()
        val major = minor * ArcLayout.PHI * ArcLayout.PHI
        for (index in 0..TICKS) {
            val position = index.toFloat() / TICKS
            val degrees = start + (end - start) * position
            val length = if (index % 5 == 0) major else minor
            val a = layout.point(layout.timerRadius + gap, degrees)
            val b = layout.point(layout.timerRadius + gap + length, degrees)
            if (!isOverTime) drawLine(Color.White.copy(alpha = 0.2f), a, b, hairline, StrokeCap.Round)
            val lit = if (isOverTime) 1f else fraction
            if (fraction > 0 && position <= lit + 0.0001f) drawLine(color, a, b, hairline * 1.5f, StrokeCap.Round)
        }

        val track = layout.arc(layout.timerRadius, start, end)
        drawPath(track, Color.White.copy(alpha = 0.13f), style = Stroke(hairline))

        // Remaining time, fading toward its tail
        if (fraction > 0.001f) {
            val headDegrees = start + (end - start) * fraction
            val bar = layout.arc(layout.timerRadius, start, headDegrees, steps = maxOf(2, (48 * fraction).roundToInt()))
            drawPath(
                bar,
                Brush.linearGradient(
                    listOf(color.copy(alpha = 0.15f), color),
                    start = layout.point(layout.timerRadius, start),
                    end = layout.point(layout.timerRadius, headDegrees)
                ),
                style = Stroke(barWidth * grow, cap = StrokeCap.Round)
            )
        }

        // Glowing head
        val head = layout.point(layout.timerRadius, start + (end - start) * fraction)
        val glow = 14.dp.toPx() * grow
        drawCircle(
            Brush.radialGradient(listOf(color.copy(alpha = 0.55f), color.copy(alpha = 0f)), center = head, radius = glow),
            radius = glow, center = head
        )
        drawCircle(Color.White, radius = headDiameter * grow / 2, center = head)

        // Scale shown only while sliding, so the resting arc stays quiet
        if (picking) {
            for (minute in listOf(30, 60, 90)) {
                val degrees = start + (end - start) * minute / TIMER_MAX_MINUTES
                val at = layout.point(layout.timerRadius + 30.dp.toPx(), degrees)
                val text = measurer.measure("$minute", TextStyle(color = Color.White.copy(alpha = 0.55f), fontSize = 11.sp, fontWeight = FontWeight.SemiBold))
                drawText(text, topLeft = Offset(at.x - text.size.width / 2f, at.y - text.size.height / 2f))
            }
        }
    }
}

private fun minutes(layout: ArcLayout, location: Offset): Int {
    val degrees = layout.degreesAt(location)
    val fraction = ((degrees - layout.timerStartDegrees) / (layout.timerEndDegrees - layout.timerStartDegrees)).coerceIn(0.0, 1.0)
    return snapMinutes(fraction * TIMER_MAX_MINUTES)
}

/**
 * Every minute can be picked, but multiples of five, which most talks use,
 * have a wider catch: at 90 minutes a single one is only about 5 dp long.
 */
internal fun snapMinutes(minutes: Double): Int {
    val five = (minutes / 5).roundToInt() * 5
    return if (abs(minutes - five) < 0.8) five else minutes.roundToInt()
}

/** The time in the phone's 12- or 24-hour format, without AM or PM to fit the timer's space. */
@Composable
private fun clockText(): String {
    val context = LocalContext.current
    val now by produceState(LocalTime.now()) {
        while (true) {
            delay(60_000 - System.currentTimeMillis() % 60_000)
            value = LocalTime.now()
        }
    }
    val pattern = if (DateFormat.is24HourFormat(context)) "HH:mm" else "h:mm"
    return now.format(DateTimeFormatter.ofPattern(pattern, Locale.ROOT))
}

/** The big time readout beside the arcs. A port of `TimerReadout`. */
@Composable
fun TimerReadout(
    timer: PresentationTimer,
    pointerActive: Boolean,
    scrolling: Boolean,
    typing: Boolean,
    pickingMinutes: Int?,
    alignEnd: Boolean,
    timeSize: TextUnit,
    modifier: Modifier = Modifier,
    /** A short confirmation that takes the caption's place for a moment. */
    notice: String? = null
) {
    val total = timer.config.totalDuration
    // With no limit and nothing timed yet, 00:00 would say nothing: show the time of day
    val showsClock = pickingMinutes == null && total == null && !timer.isRunning && timer.elapsedTime <= 0
    val timeText = when {
        showsClock -> clockText()
        pickingMinutes != null -> String.format(Locale.ROOT, "%02d:00", pickingMinutes)
        total == null -> timer.formattedTime
        else -> {
            // With a limit set the readout counts down, then counts up the overrun
            val remaining = total - timer.elapsedTime
            (if (remaining < 0) "+" else "") + PresentationTimer.format(remaining)
        }
    }
    val caption = when {
        pickingMinutes != null -> if (pickingMinutes == 0) stringResource(R.string.no_limit) else stringResource(R.string.time_limit)
        notice != null -> notice
        pointerActive -> stringResource(R.string.pointer_active)
        scrolling -> stringResource(R.string.scrolling)
        typing -> stringResource(R.string.typing_on_computer)
        total != null -> {
            val limit = (total / 60).toInt()
            when {
                timer.elapsedTime >= total -> stringResource(R.string.over_minutes, limit)
                timer.isRunning -> stringResource(R.string.left_of_minutes, limit)
                timer.elapsedTime > 0 -> stringResource(R.string.paused_minutes, limit)
                else -> stringResource(R.string.minutes_limit, limit)
            }
        }
        timer.isRunning -> stringResource(R.string.elapsed)
        timer.elapsedTime > 0 -> stringResource(R.string.paused)
        else -> stringResource(R.string.slide_the_arc_to_set_a)
    }
    val timeColor = when {
        showsClock -> Color.White.copy(alpha = 0.75f)
        pickingMinutes != null -> Color.White
        total != null && timer.elapsedTime >= total -> DeckColors.Over
        total != null && timer.elapsedTime >= total * 0.9 -> DeckColors.Urgent
        else -> Color.White
    }
    val active = timer.isRunning || pointerActive || scrolling || typing || notice != null || pickingMinutes != null

    Column(modifier.alpha(if (active) 1f else 0.6f), horizontalAlignment = if (alignEnd) Alignment.End else Alignment.Start) {
        Text(
            timeText, color = timeColor, fontSize = timeSize, fontWeight = FontWeight.Thin,
            style = TextStyle(fontFeatureSettings = "tnum"), maxLines = 1
        )
        Text(
            caption, color = DeckColors.Secondary, fontWeight = FontWeight.Medium, maxLines = 1,
            // Three golden steps below the time
            fontSize = (timeSize.value / ArcLayout.PHI.pow(3)).sp
        )
    }
}
