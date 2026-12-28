package com.dou.deck.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.clickable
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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dou.deck.DeckApplication
import com.dou.deck.R
import com.dou.deck.connection.ConnectionManager
import com.dou.deck.connection.SavedReceivers
import com.dou.deck.protocol.ReceiverKind
import com.dou.deck.ui.theme.DeckColors
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Image
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.outlined.AddCircleOutline
import androidx.compose.ui.draw.clip
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.emoji2.emojipicker.EmojiPickerView

/**
 * Names the Deck USB receivers, gives them icons and forgets old ones. Shows
 * the saved ones and any other in range. A port of `ReceiversView`.
 */
@Composable
fun ReceiversScreen(connection: ConnectionManager, onDone: () -> Unit) {
    val app = DeckApplication.instance
    val saved = app.prefs.savedReceivers
    // Deck stops looking around while connected, so nothing counts as nearby then
    val nearby = connection.availableReceivers.filter { connection.receiverKinds[it] == ReceiverKind.USB }.toSet()
    val names = (saved.nicknames.keys + nearby).sortedWith(compareBy({ saved.title(it).lowercase() }, { it }))
    var editing by remember { mutableStateOf<String?>(null) }

    editing?.let { name ->
        BackHandler { editing = null }
        ReceiverEditor(name) { editing = null }
        return
    }

    SheetScreen(stringResource(R.string.usb_receivers), onDone) {
        SettingsSection(footer = stringResource(R.string.usb_receivers_help)) {
            if (names.isEmpty()) {
                Text(stringResource(R.string.usb_receivers_empty), color = DeckColors.Secondary, fontSize = 17.sp, modifier = Modifier.padding(16.dp))
            }
            names.forEachIndexed { index, name ->
                if (index > 0) SettingsDivider()
                Row(
                    Modifier.fillMaxWidth().clickable { editing = name }.padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    ReceiverIcon(ReceiverKind.USB, 32.dp, name)
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(saved.title(name), color = Color.White, fontSize = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        if (saved.title(name) != name) Text(name, color = DeckColors.Secondary, fontSize = 12.sp)
                    }
                    when {
                        connection.connectedName == name -> Text(stringResource(R.string.connected), color = DeckColors.Green, fontSize = 15.sp)
                        !connection.isConnected && name in nearby -> Text(stringResource(R.string.nearby), color = DeckColors.Secondary, fontSize = 15.sp)
                    }
                }
            }
        }
    }
}

private val suggestedEmoji = listOf("🎤", "🎓", "🏫", "🏢", "🏠", "💻", "📽️", "🎬", "⭐️", "❤️", "🚀")

/** Name and icon of one receiver. Changes are saved as they are made. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ReceiverEditor(name: String, onDone: () -> Unit) {
    val app = DeckApplication.instance
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val saved = app.prefs.savedReceivers
    val icon = saved.icons[name]
    var nickname by remember { mutableStateOf(saved.nicknames[name].orEmpty()) }
    var showEmojiPicker by remember { mutableStateOf(false) }

    fun setIcon(value: String?) {
        app.prefs.savedReceivers = app.prefs.savedReceivers.withIcon(name, value)
    }

    // The system's picker runs outside the app, so it needs no access to the photos
    val photoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val photo = withContext(Dispatchers.IO) { ReceiverPhoto.encode(context.contentResolver, uri) }
            if (photo != null) {
                setIcon(photo)
            } else {
                Toast.makeText(context, R.string.photo_not_opened, Toast.LENGTH_LONG).show()
            }
        }
    }

    SheetScreen(saved.title(name), onDone) {
        Column(
            Modifier.fillMaxWidth().padding(top = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            ReceiverIcon(ReceiverKind.USB, 88.dp, name)
            Text(name, color = DeckColors.Secondary, fontSize = 13.sp)
        }

        SettingsSection(stringResource(R.string.receiver_name)) {
            EditorField(nickname, name) {
                nickname = it.take(SavedReceivers.MAX_NAME_LENGTH)
                app.prefs.savedReceivers = app.prefs.savedReceivers.naming(name, nickname)
                app.refreshNotification()
            }
        }

        SettingsSection(stringResource(R.string.icon)) {
            FlowRow(Modifier.fillMaxWidth().padding(12.dp), Arrangement.spacedBy(8.dp), Arrangement.spacedBy(8.dp)) {
                val logo = stringResource(R.string.deck_logo)
                IconChoice(icon == null, Modifier.semantics { contentDescription = logo }, { setIcon(null) }) { ReceiverIcon(ReceiverKind.USB, 30.dp) }
                // The suggestions, and the chosen emoji if it isn't one of them
                val other = icon?.takeIf { it !in suggestedEmoji && !it.startsWith(SavedReceivers.PHOTO) }
                (suggestedEmoji + listOfNotNull(other)).forEach { emoji ->
                    IconChoice(icon == emoji, onClick = { setIcon(emoji) }) { Text(emoji, fontSize = 24.sp) }
                }
                Box(Modifier.size(44.dp).clip(CircleShape).clickable { showEmojiPicker = true }, contentAlignment = Alignment.Center) {
                    Icon(Icons.Outlined.AddCircleOutline, stringResource(R.string.more_emoji), tint = DeckColors.Blue, modifier = Modifier.size(28.dp))
                }
            }
            SettingsDivider()
            SettingsRow(onClick = { photoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }) {
                Icon(Icons.Filled.Image, null, tint = DeckColors.Blue)
                Spacer(Modifier.width(12.dp))
                Text(stringResource(R.string.choose_photo), color = DeckColors.Blue, fontSize = 17.sp)
            }
        }

        if (name in saved.nicknames) {
            SettingsSection {
                SettingsRow(onClick = {
                    app.prefs.savedReceivers = saved.forgetting(name)
                    app.refreshNotification()
                    onDone()
                }) { Text(stringResource(R.string.forget), color = DeckColors.Red, fontSize = 17.sp) }
            }
        }
    }

    if (showEmojiPicker) {
        Dialog(onDismissRequest = { showEmojiPicker = false }) {
            Box(Modifier.widthIn(max = 420.dp).fillMaxWidth().height(420.dp).background(Color(0xFF1C1C1E), RoundedCornerShape(20.dp)).padding(8.dp)) {
                AndroidView(
                    factory = { EmojiPickerView(it) },
                    modifier = Modifier.fillMaxSize(),
                    update = { picker ->
                        picker.setOnEmojiPickedListener {
                            setIcon(it.emoji)
                            showEmojiPicker = false
                        }
                    }
                )
            }
        }
    }
}

@Composable
private fun EditorField(value: String, placeholder: String, onChange: (String) -> Unit) {
    TextField(
        value, onChange, Modifier.fillMaxWidth(), singleLine = true,
        placeholder = { Text(placeholder) },
        colors = TextFieldDefaults.colors(
            focusedContainerColor = Color.Transparent, unfocusedContainerColor = Color.Transparent,
            focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent
        )
    )
}

@Composable
private fun IconChoice(isSelected: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit, content: @Composable () -> Unit) {
    val shape = RoundedCornerShape(10.dp)
    Box(
        modifier
            .size(44.dp)
            .background(Color.White.copy(alpha = if (isSelected) 0.18f else 0f), shape)
            .border(2.dp, if (isSelected) DeckColors.Blue else Color.Transparent, shape)
            .selectable(isSelected, onClick = onClick),
        contentAlignment = Alignment.Center
    ) { content() }
}
