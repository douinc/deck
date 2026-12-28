package com.dou.deck.ui

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Laptop
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.PhoneAndroid
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dou.deck.R
import com.dou.deck.ui.theme.DeckBackground
import com.dou.deck.ui.theme.DeckColors
import com.dou.deck.ui.theme.glass
import androidx.compose.ui.res.painterResource
import com.dou.deck.protocol.ReceiverKind
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import kotlin.math.roundToInt
import androidx.compose.foundation.Image
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import com.dou.deck.DeckApplication
import com.dou.deck.connection.SavedReceivers

/** Where people get the free receiver app for their computer. */
object DeckLinks {
    const val DOWNLOAD = "https://github.com/douinc/deck/releases/latest"
    const val DOWNLOAD_DISPLAY = "github.com/douinc/deck"
}

/** Press feedback shared by every button: a slight shrink and fade. */
@Composable
fun Modifier.pressable(onClick: () -> Unit, enabled: Boolean = true, scaleTo: Float = 0.97f): Modifier {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    return this
        .scale(if (pressed) scaleTo else 1f)
        .alpha(if (pressed) 0.75f else 1f)
        .clickable(interactionSource = interaction, indication = null, enabled = enabled, onClick = onClick)
}

/** The big white call to action. */
@Composable
fun PrimaryButton(title: String, modifier: Modifier = Modifier, icon: ImageVector? = null, enabled: Boolean = true, onClick: () -> Unit) {
    Row(
        modifier
            .fillMaxWidth()
            .background(if (enabled) Color.White else Color.White.copy(alpha = 0.4f), RoundedCornerShape(16.dp))
            .pressable(onClick, enabled)
            .padding(vertical = 16.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (icon != null) {
            Icon(icon, contentDescription = null, tint = Color.Black, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(8.dp))
        }
        Text(title, color = Color.Black, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    }
}

/** A translucent capsule button. */
@Composable
fun GlassCapsuleButton(title: String, modifier: Modifier = Modifier, icon: ImageVector? = null, onClick: () -> Unit) {
    Row(
        modifier
            .glass(CircleShape)
            .pressable(onClick)
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (icon != null) {
            Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
        }
        Text(title, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Medium)
    }
}

/** Icon + one plain-language sentence. */
@Composable
fun HintRow(icon: ImageVector, text: String, tint: Color = DeckColors.Secondary) {
    Row(verticalAlignment = Alignment.Top) {
        Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(22.dp))
        Spacer(Modifier.width(12.dp))
        Text(text, color = Color.White.copy(alpha = 0.85f), fontSize = 15.sp, modifier = Modifier.weight(1f))
    }
}

data class ChecklistItem(val icon: ImageVector, val title: String, val detail: String)

/** A short list of "check this" items. */
@Composable
fun ChecklistCard(items: List<ChecklistItem>, modifier: Modifier = Modifier) {
    Column(
        modifier
            .fillMaxWidth()
            .glass(RoundedCornerShape(18.dp), fill = 0.08f, edge = 0.08f)
            .padding(18.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp)
    ) {
        items.forEach { item ->
            Row(verticalAlignment = Alignment.Top) {
                Icon(item.icon, contentDescription = null, tint = DeckColors.Blue, modifier = Modifier.size(24.dp))
                Spacer(Modifier.width(14.dp))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(item.title, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                    Text(item.detail, color = DeckColors.Secondary, fontSize = 13.sp)
                }
            }
        }
    }
}

/** Phone ⟷ computer, with a link that reflects the connection state. */
enum class LinkState { IDLE, SEARCHING, CONNECTING, CONNECTED, FAILED }

@Composable
fun DevicePairIllustration(state: LinkState, receiver: ReceiverKind = ReceiverKind.MAC, receiverName: String? = null) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(18.dp)) {
        DeviceBadge(highlighted = true) { Icon(Icons.Filled.PhoneAndroid, null, tint = it, modifier = Modifier.size(44.dp)) }
        Box(Modifier.width(56.dp), contentAlignment = Alignment.Center) {
            when (state) {
                LinkState.IDLE -> Icon(Icons.Filled.MoreHoriz, null, tint = DeckColors.Tertiary, modifier = Modifier.size(36.dp))
                LinkState.SEARCHING, LinkState.CONNECTING -> {
                    val pulse by rememberInfiniteTransition(label = "link").animateFloat(
                        0.3f, 1f, infiniteRepeatable(tween(700), RepeatMode.Reverse), label = "pulse"
                    )
                    Icon(
                        Icons.Filled.MoreHoriz, null,
                        tint = (if (state == LinkState.CONNECTING) DeckColors.Blue else Color.White).copy(alpha = pulse),
                        modifier = Modifier.size(36.dp)
                    )
                }
                LinkState.CONNECTED -> Icon(Icons.Filled.CheckCircle, null, tint = DeckColors.Green, modifier = Modifier.size(32.dp))
                LinkState.FAILED -> Icon(Icons.Filled.Cancel, null, tint = DeckColors.Orange, modifier = Modifier.size(32.dp))
            }
        }
        DeviceBadge(highlighted = state == LinkState.CONNECTED || state == LinkState.CONNECTING) { ReceiverIcon(receiver, 44.dp, receiverName, it) }
    }
}

/**
 * The icon for a receiver. A USB receiver looks like the Deck logo, which its
 * case is shaped after, unless the user picked an icon for this `name`.
 */
@Composable
fun ReceiverIcon(kind: ReceiverKind, size: Dp, name: String? = null, tint: Color = Color.White) {
    val modifier = Modifier.size(size)
    when (kind) {
        ReceiverKind.MAC -> Icon(Icons.Filled.Laptop, null, tint = tint, modifier = modifier)
        ReceiverKind.WINDOWS -> Icon(painterResource(R.drawable.receiver_windows), null, tint = tint, modifier = modifier)
        ReceiverKind.USB -> {
            val icon = name?.let { DeckApplication.instance.prefs.savedReceivers.icons[it] }
            val photo = remember(icon) { icon?.let(ReceiverPhoto::decode) }
            when {
                photo != null -> Image(photo, null, modifier.clip(RoundedCornerShape(percent = 24)), contentScale = ContentScale.Crop)
                icon == null || icon.startsWith(SavedReceivers.PHOTO) -> Image(painterResource(R.drawable.deck_logo), null, modifier)
                else -> Box(modifier, contentAlignment = Alignment.Center) {
                    // Sized in dp, so a large font setting doesn't cut it off
                    Text(icon, fontSize = with(LocalDensity.current) { (size * 0.76f).toSp() }, maxLines = 1, softWrap = false)
                }
            }
        }
    }
}

@Composable
private fun DeviceBadge(highlighted: Boolean, icon: @Composable (tint: Color) -> Unit) {
    Box(
        Modifier
            .size(96.dp)
            .glass(CircleShape, fill = 0.08f, edge = if (highlighted) 0.35f else 0.08f),
        contentAlignment = Alignment.Center
    ) {
        icon(if (highlighted) Color.White else DeckColors.Secondary)
    }
}

// MARK: - Settings-style screens

/** A full-screen page with a title bar and a Done button, like an iOS sheet. */
@Composable
fun SheetScreen(title: String, onDone: () -> Unit, doneLabel: String = stringResource(R.string.done), content: @Composable ColumnScope.() -> Unit) {
    DeckBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp)) {
                Text(title, color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.align(Alignment.Center))
                Text(
                    doneLabel, color = DeckColors.Blue, fontSize = 17.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.align(Alignment.CenterEnd).pressable(onDone).padding(4.dp)
                )
            }
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 16.dp)
                    .padding(bottom = 32.dp),
                content = content
            )
        }
    }
}

@Composable
fun SettingsSection(header: String? = null, footer: String? = null, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.padding(top = 20.dp)) {
        if (header != null) {
            Text(header.uppercase(), color = DeckColors.Secondary, fontSize = 13.sp, modifier = Modifier.padding(start = 16.dp, bottom = 6.dp))
        }
        Column(Modifier.fillMaxWidth().background(Color(0xFF1C1C1E), RoundedCornerShape(12.dp)), content = content)
        if (footer != null) {
            Text(footer, color = DeckColors.Secondary, fontSize = 13.sp, modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 6.dp))
        }
    }
}

@Composable
fun SettingsDivider() = HorizontalDivider(Modifier.padding(start = 16.dp), color = Color.White.copy(alpha = 0.1f))

@Composable
fun SettingsRow(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    content: @Composable RowScope.() -> Unit
) {
    Row(
        modifier
            .fillMaxWidth()
            .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(horizontal = 16.dp, vertical = 12.dp)
            .height(IntrinsicMinRowHeight),
        verticalAlignment = Alignment.CenterVertically,
        content = content
    )
}

private val IntrinsicMinRowHeight = 24.dp

@Composable
fun ToggleRow(title: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    SettingsRow(onClick = { onChange(!checked) }) {
        Text(title, color = Color.White, fontSize = 17.sp, modifier = Modifier.weight(1f))
        Switch(
            checked = checked, onCheckedChange = onChange,
            colors = SwitchDefaults.colors(checkedTrackColor = DeckColors.Green, checkedThumbColor = Color.White)
        )
    }
}

/** An iOS-style segmented control. */
@Composable
fun <T> SegmentedControl(options: List<T>, selected: T, label: @Composable (T) -> String, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    Row(
        modifier
            .fillMaxWidth()
            .background(Color.White.copy(alpha = 0.1f), RoundedCornerShape(9.dp))
            .padding(2.dp)
    ) {
        options.forEach { option ->
            val isSelected = option == selected
            Box(
                Modifier
                    .weight(1f)
                    .background(if (isSelected) Color.White.copy(alpha = 0.28f) else Color.Transparent, RoundedCornerShape(7.dp))
                    .clickable { onSelect(option) }
                    .padding(vertical = 7.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(label(option), color = Color.White, fontSize = 14.sp, fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal)
            }
        }
    }
}

@Composable
fun SliderRow(value: Float, range: ClosedFloatingPointRange<Float>, minLabel: String, maxLabel: String, onChange: (Float) -> Unit) {
    SettingsRow {
        Text(minLabel, color = DeckColors.Secondary, fontSize = 13.sp)
        Slider(value = value, onValueChange = onChange, valueRange = range, modifier = Modifier.weight(1f).padding(horizontal = 10.dp))
        Text(maxLabel, color = DeckColors.Secondary, fontSize = 13.sp)
    }
}

/** A titled slider over whole stops from 0 to `last`, with its current value on the right. */
@Composable
fun TimerSliderRow(title: String, label: String, stop: Int, last: Int, onChange: (Int) -> Unit) {
    Column(Modifier.padding(horizontal = 16.dp).padding(top = 12.dp)) {
        Row {
            Text(title, color = Color.White, fontSize = 17.sp, modifier = Modifier.weight(1f))
            Text(label, color = DeckColors.Secondary, fontSize = 17.sp)
        }
        Slider(
            value = stop.toFloat(), valueRange = 0f..last.toFloat(), steps = last - 1,
            onValueChange = { if (it.roundToInt() != stop) onChange(it.roundToInt()) },
            modifier = Modifier.semantics {
                contentDescription = title
                stateDescription = label
            }
        )
    }
}

@Composable
fun StatusRow(label: String, value: String, color: Color = Color.White) {
    SettingsRow {
        Text(label, color = DeckColors.Secondary, fontSize = 15.sp)
        Spacer(Modifier.width(12.dp))
        Text(value, color = color, fontSize = 14.sp, fontFamily = FontFamily.Monospace, textAlign = TextAlign.End, maxLines = 2, modifier = Modifier.weight(1f))
    }
}

/** Numbered step on the help screen. */
@Composable
fun HelpStep(number: Int, title: String, detail: String) {
    Row(Modifier.padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.Top) {
        Box(Modifier.size(26.dp).background(Color.White, CircleShape), contentAlignment = Alignment.Center) {
            Text("$number", color = Color.Black, fontSize = 14.sp, fontWeight = FontWeight.Bold)
        }
        Spacer(Modifier.width(14.dp))
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(title, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Text(detail, color = DeckColors.Secondary, fontSize = 13.sp)
        }
    }
}

@Composable
fun HelpTip(icon: ImageVector, title: String, detail: String) {
    Row(Modifier.padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.Top) {
        Icon(icon, null, tint = DeckColors.Orange, modifier = Modifier.size(24.dp))
        Spacer(Modifier.width(14.dp))
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(title, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Text(detail, color = DeckColors.Secondary, fontSize = 13.sp)
        }
    }
}

/** A small round badge with a border, used for hidden buttons and similar. */
@Composable
fun RoundGlassIcon(icon: ImageVector, modifier: Modifier = Modifier, size: Int = 48) {
    Box(
        modifier.size(size.dp).glass(CircleShape).border(1.dp, Color.White.copy(alpha = 0.14f), CircleShape),
        contentAlignment = Alignment.Center
    ) {
        Icon(icon, null, tint = Color.White, modifier = Modifier.size((size * 0.4).dp))
    }
}
