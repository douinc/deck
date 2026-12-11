package com.dou.deck.ui.theme

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.dp

object DeckColors {
    val Blue = Color(0xFF0A84FF)
    val Green = Color(0xFF30D158)
    val Orange = Color(0xFFFF9F0A)
    val Red = Color(0xFFFF453A)
    val Yellow = Color(0xFFFFD60A)
    val Secondary = Color(0x99EBEBF5)   // iOS secondaryLabel (dark)
    val Tertiary = Color(0x4DEBEBF5)

    // Soft timer tints, readable in a dark room without glaring
    val OnTrack = Color(0.56f, 0.93f, 0.80f)   // Mint
    val WrapUp = Color(1.0f, 0.82f, 0.48f)     // Amber
    val Urgent = Color(1.0f, 0.62f, 0.36f)     // Orange
    val Over = Color(1.0f, 0.42f, 0.40f)       // Coral

    fun timerTint(progress: Double): Color = when {
        progress >= 1.0 -> Over
        progress >= 0.9 -> Urgent
        progress >= 0.75 -> WrapUp
        else -> OnTrack
    }
}

private val scheme = darkColorScheme(
    primary = DeckColors.Blue,
    onPrimary = Color.White,
    secondary = Color.White,
    background = Color.Black,
    onBackground = Color.White,
    surface = Color(0xFF1C1C1E),
    onSurface = Color.White,
    surfaceVariant = Color(0xFF2C2C2E),
    onSurfaceVariant = DeckColors.Secondary,
    surfaceContainerHigh = Color(0xFF2C2C2E),
    error = DeckColors.Red
)

@Composable
fun DeckTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = scheme, content = content)
}

/** The frosted "glass" every floating surface shares: a translucent fill and a hairline edge. */
fun Modifier.glass(shape: Shape, fill: Float = 0.10f, edge: Float = 0.14f, edgeColor: Color = Color.White): Modifier =
    this.clip(shape)
        .background(Color.White.copy(alpha = fill), shape)
        .border(1.dp, edgeColor.copy(alpha = edge), shape)

/** Black to near-black, like the iOS background gradient. */
@Composable
fun DeckBackground(modifier: Modifier = Modifier, content: @Composable BoxScope.() -> Unit) {
    Box(
        modifier
            .fillMaxSize()
            .background(Brush.verticalGradient(listOf(Color.Black, Color(0.08f, 0.08f, 0.08f)))),
        content = content
    )
}
