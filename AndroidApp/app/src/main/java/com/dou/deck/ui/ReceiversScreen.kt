package com.dou.deck.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.clickable
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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

/**
 * Names the Deck USB receivers and forgets old ones. Shows the saved ones and
 * any other in range. A port of `ReceiversView`.
 */
@Composable
fun ReceiversScreen(connection: ConnectionManager, onDone: () -> Unit) {
    val app = DeckApplication.instance
    val saved = app.prefs.savedReceivers
    // Deck stops looking around while connected, so nothing counts as nearby then
    val nearby = connection.availableReceivers.filter { connection.receiverKinds[it] == ReceiverKind.USB }.toSet()
    val names = (saved.nicknames.keys + nearby).sortedWith(compareBy({ saved.title(it).lowercase() }, { it }))
    var renaming by remember { mutableStateOf<String?>(null) }

    fun store(value: SavedReceivers) {
        app.prefs.savedReceivers = value
        app.refreshNotification()
        renaming = null
    }

    SheetScreen(stringResource(R.string.usb_receivers), onDone) {
        SettingsSection(footer = stringResource(R.string.usb_receivers_help)) {
            if (names.isEmpty()) {
                Text(stringResource(R.string.usb_receivers_empty), color = DeckColors.Secondary, fontSize = 17.sp, modifier = Modifier.padding(16.dp))
            }
            names.forEachIndexed { index, name ->
                if (index > 0) SettingsDivider()
                Row(
                    Modifier.fillMaxWidth().clickable { renaming = name }.padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(receiverIcon(ReceiverKind.USB), null, tint = Color.White, modifier = Modifier.size(28.dp))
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

    renaming?.let { name ->
        var draft by remember(name) { mutableStateOf(saved.nicknames[name].orEmpty()) }
        AlertDialog(
            onDismissRequest = { renaming = null },
            title = { Text(stringResource(R.string.receiver_name)) },
            text = {
                OutlinedTextField(
                    draft, { draft = it.take(SavedReceivers.MAX_NAME_LENGTH) },
                    label = { Text(name) }, singleLine = true
                )
            },
            confirmButton = { TextButton(onClick = { store(saved.naming(name, draft)) }) { Text(stringResource(R.string.save)) } },
            dismissButton = {
                Row {
                    if (name in saved.nicknames) {
                        TextButton(onClick = { store(saved.forgetting(name)) }) { Text(stringResource(R.string.forget), color = DeckColors.Red) }
                    }
                    TextButton(onClick = { renaming = null }) { Text(stringResource(R.string.cancel)) }
                }
            }
        )
    }
}
