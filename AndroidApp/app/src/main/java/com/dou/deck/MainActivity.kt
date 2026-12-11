package com.dou.deck

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import com.dou.deck.ui.DeckRoot
import com.dou.deck.ui.theme.DeckTheme

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Dark only, for stage visibility
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        )
        setContent {
            DeckTheme {
                DeckRoot()
            }
        }
    }

    override fun onResume() {
        super.onResume()
        val app = DeckApplication.instance
        // Catches purchases made elsewhere, renewals, and a permission or
        // Bluetooth switch flipped in Settings meanwhile.
        app.subscriptions.refresh()
        app.connection.handleAppBecameActive()
        app.refreshNotification()
    }
}
