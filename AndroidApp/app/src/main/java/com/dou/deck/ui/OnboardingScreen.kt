package com.dou.deck.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bluetooth
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dou.deck.R
import com.dou.deck.ble.BlePermissions
import com.dou.deck.ui.theme.DeckBackground
import com.dou.deck.ui.theme.DeckColors
import com.dou.deck.ui.theme.glass
import kotlinx.coroutines.launch

/**
 * First launch: what Deck is, the free receiver app it needs, and then the
 * Bluetooth ("Nearby devices") and notification permissions, asked right
 * after explaining them. A port of `OnboardingView.swift`.
 */
@Composable
fun OnboardingScreen(onFinish: () -> Unit) {
    val pager = rememberPagerState { 3 }
    val scope = rememberCoroutineScope()
    val request = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        // Whatever the answer, carry on: the connection screen explains a denial.
        onFinish()
    }

    DeckBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
            HorizontalPager(pager, modifier = Modifier.weight(1f)) { page ->
                when (page) {
                    0 -> OnboardingPage(
                        "Your phone is now a clicker",
                        "Change slides on your Mac or PC from anywhere in the room. Works with Keynote, PowerPoint, Google Slides and more."
                    ) { DevicePairIllustration(LinkState.CONNECTED) }
                    1 -> OnboardingPage(
                        "Get Deck for your computer",
                        "Deck needs a small free helper app on the Mac or PC you present from. It sits quietly in the menu bar or system tray."
                    ) { ReceiverAppVisual() }
                    else -> OnboardingPage(
                        "One quick permission",
                        "Deck talks to your computer over Bluetooth. Next, your phone asks to find nearby devices. This is only how it finds your computer."
                    ) { PermissionVisual() }
                }
            }

            PageDots(count = 3, current = pager.currentPage)
            Spacer(Modifier.height(20.dp))
            PrimaryButton(
                title = when (pager.currentPage) {
                    0 -> "Get Started"
                    1 -> "Deck Is on My Computer"
                    else -> "Continue"
                },
                modifier = Modifier.padding(horizontal = 24.dp).padding(bottom = 12.dp)
            ) {
                if (pager.currentPage < 2) {
                    scope.launch { pager.animateScrollToPage(pager.currentPage + 1) }
                } else {
                    request.launch(BlePermissions.onboarding)
                }
            }
        }
    }
}

@Composable
private fun OnboardingPage(title: String, message: String, visual: @Composable () -> Unit) {
    Column(
        Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 28.dp, vertical = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(28.dp)
    ) {
        Spacer(Modifier.height(8.dp))
        visual()
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(title, color = Color.White, fontSize = 28.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
            Text(message, color = DeckColors.Secondary, fontSize = 17.sp, textAlign = TextAlign.Center)
        }
    }
}

@Composable
private fun ReceiverAppVisual() {
    val context = LocalContext.current
    Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            Box(
                Modifier.size(88.dp).glass(RoundedCornerShape(22.dp), fill = 0.08f),
                contentAlignment = Alignment.Center
            ) {
                Icon(painterResource(R.drawable.deck_logo), null, tint = Color.Unspecified, modifier = Modifier.size(60.dp))
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            HintRow(Icons.Filled.Download, "On your computer, go to ${DeckLinks.DOWNLOAD_DISPLAY} and download Deck for Mac or Windows.", DeckColors.Blue)
            HintRow(Icons.Filled.TouchApp, "Open it, then look for the Deck icon in the menu bar (Mac) or system tray (Windows).", DeckColors.Blue)
        }
        Row(
            Modifier
                .fillMaxWidth()
                .background(Color.White.copy(alpha = 0.12f), RoundedCornerShape(12.dp))
                .pressable({ shareDownloadLink(context) })
                .padding(vertical = 12.dp),
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(Icons.Filled.Share, null, tint = Color.White, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(8.dp))
            Text("Send the Download Link to My Computer", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Medium)
        }
    }
}

@Composable
private fun PermissionVisual() {
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Column(
            Modifier.fillMaxWidth().glass(RoundedCornerShape(18.dp), fill = 0.08f).padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            HintRow(Icons.Filled.Bluetooth, "Nearby devices: lets Deck find and connect to your computer over Bluetooth. Deck never uses it to find your location.", DeckColors.Blue)
            HintRow(Icons.Filled.Notifications, "Notifications: shows your talk timer while you present.", DeckColors.Blue)
        }
        HintRow(Icons.Filled.TouchApp, "When Android asks, tap Allow.", DeckColors.Green)
    }
}

@Composable
private fun PageDots(count: Int, current: Int) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) {
        repeat(count) { index ->
            val width by animateDpAsState(if (index == current) 20.dp else 8.dp, label = "dot")
            Box(
                Modifier
                    .padding(horizontal = 4.dp)
                    .size(width = width, height = 8.dp)
                    .background(if (index == current) Color.White else Color.White.copy(alpha = 0.25f), CircleShape)
            )
        }
    }
}

/** Opens the share sheet with the receiver download link. */
fun shareDownloadLink(context: android.content.Context) {
    val send = android.content.Intent(android.content.Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(android.content.Intent.EXTRA_TEXT, DeckLinks.DOWNLOAD)
    }
    context.startActivity(android.content.Intent.createChooser(send, "Send Deck download link").addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK))
}
