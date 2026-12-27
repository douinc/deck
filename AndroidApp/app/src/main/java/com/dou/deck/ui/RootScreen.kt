package com.dou.deck.ui

import android.app.Activity
import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.net.toUri
import com.dou.deck.DeckApplication
import com.dou.deck.R
import com.dou.deck.billing.BillingConstants
import com.dou.deck.billing.SubscriptionStatus
import com.dou.deck.ui.remote.ArcRemoteScreen
import com.dou.deck.ui.theme.DeckBackground
import com.dou.deck.ui.theme.DeckColors
import com.dou.deck.ui.theme.glass

/** Screens shown over the main content, like iOS sheets. */
private enum class Sheet { SETTINGS, KEYBOARD_BAR, RECEIVERS, HELP, DIAGNOSTICS, PAYWALL }

/** Onboarding first, then the subscription gate around the app. */
@Composable
fun DeckRoot() {
    val app = DeckApplication.instance
    if (!app.prefs.onboardingCompleted) {
        OnboardingScreen {
            app.prefs.onboardingCompleted = true
            // Starts scanning right after the permission was explained and asked
            app.connection.beginDiscovery()
        }
    } else {
        SubscriptionGate()
    }
}

/** Gates the app behind trial or subscription status. */
@Composable
private fun SubscriptionGate() {
    val app = DeckApplication.instance
    val sheets = remember { mutableStateListOf<Sheet>() }
    /** Settings asked the remote underneath to start arranging its buttons. */
    var arrangeRequested by remember { mutableStateOf(false) }
    fun push(sheet: Sheet) = sheets.add(sheet)
    fun pop() {
        if (sheets.isNotEmpty()) sheets.removeAt(sheets.lastIndex)
    }

    when (val status = app.subscriptions.status) {
        SubscriptionStatus.NotDetermined -> Box(Modifier.fillMaxSize().background(Color.Black), contentAlignment = Alignment.Center) {
            CircularProgressIndicator(color = Color.White)
        }
        SubscriptionStatus.Expired -> PaywallScreen(onClose = null)
        is SubscriptionStatus.Trial, SubscriptionStatus.Subscribed -> {
            DeckBackground {
                Column(Modifier.fillMaxSize()) {
                    if (status is SubscriptionStatus.Trial) {
                        TrialBanner(status.daysRemaining, Modifier.statusBarsPadding()) { push(Sheet.PAYWALL) }
                    }
                    // The banner already sits below the status bar
                    Box(Modifier.weight(1f).then(if (status is SubscriptionStatus.Trial) Modifier.consumeWindowInsets(WindowInsets.statusBars) else Modifier)) {
                        if (app.connection.isConnected) {
                            ArcRemoteScreen(
                                onOpenSettings = { push(Sheet.SETTINGS) },
                                arrangeRequested = arrangeRequested,
                                onArrangeStarted = { arrangeRequested = false }
                            )
                        } else {
                            Box(Modifier.fillMaxSize().statusBarsPadding()) {
                                ConnectionScreen(app.connection, onHelp = { push(Sheet.HELP) }, onReceivers = { push(Sheet.RECEIVERS) })
                            }
                        }
                    }
                }
            }
        }
    }

    BackHandler(enabled = sheets.isNotEmpty()) { pop() }
    AnimatedContent(
        targetState = sheets.lastOrNull(),
        transitionSpec = { (slideInVertically { it / 6 } + fadeIn()) togetherWith (slideOutVertically { it / 6 } + fadeOut()) },
        label = "sheet"
    ) { sheet ->
        when (sheet) {
            null -> Unit
            Sheet.SETTINGS -> SettingsScreen(
                onDone = ::pop,
                onCustomizeButtons = {
                    pop()
                    arrangeRequested = true
                },
                onKeyboardBar = { push(Sheet.KEYBOARD_BAR) },
                onReceivers = { push(Sheet.RECEIVERS) },
                onSubscription = { push(Sheet.PAYWALL) }
            )
            Sheet.KEYBOARD_BAR -> StripKeyEditorScreen(onDone = ::pop)
            Sheet.RECEIVERS -> ReceiversScreen(app.connection, onDone = ::pop)
            Sheet.HELP -> HelpScreen(onDone = ::pop, onDiagnostics = { push(Sheet.DIAGNOSTICS) })
            Sheet.DIAGNOSTICS -> DiagnosticsScreen(app.connection, onDone = ::pop)
            Sheet.PAYWALL -> PaywallScreen(onClose = ::pop)
        }
    }
}

/** Remaining trial days with an upgrade prompt. */
@Composable
private fun TrialBanner(daysRemaining: Int, modifier: Modifier = Modifier, onUpgrade: () -> Unit) {
    Row(
        modifier
            .padding(horizontal = 16.dp)
            .padding(top = 8.dp)
            .fillMaxWidth()
            .glass(RoundedCornerShape(12.dp), fill = 0.08f, edge = 0.08f)
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(Icons.Filled.Schedule, null, tint = DeckColors.Orange, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(8.dp))
        Text(
            pluralStringResource(R.plurals.trial_days_left, daysRemaining, daysRemaining),
            color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Medium, modifier = Modifier.weight(1f)
        )
        Text(
            stringResource(R.string.upgrade), color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
            modifier = Modifier.background(DeckColors.Orange, CircleShape).pressable(onUpgrade).padding(horizontal = 12.dp, vertical = 6.dp)
        )
    }
}

/**
 * The Deck Pro paywall: product, price from Google Play, subscribe, restore,
 * manage, and legal links. `onClose` is null when the trial has ended and
 * the paywall is the whole app.
 */
@Composable
fun PaywallScreen(onClose: (() -> Unit)?) {
    val app = DeckApplication.instance
    val subscriptions = app.subscriptions
    val context = LocalContext.current
    fun open(url: String) = context.startActivity(Intent(Intent.ACTION_VIEW, url.toUri()))

    DeckBackground {
        Column(
            Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(24.dp)
        ) {
            if (onClose != null) {
                Box(Modifier.fillMaxWidth()) {
                    Text(
                        stringResource(R.string.close), color = DeckColors.Blue, fontSize = 17.sp, fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.align(Alignment.CenterEnd).pressable(onClose).padding(4.dp)
                    )
                }
            }
            Spacer(Modifier.size(8.dp))
            Icon(painterResource(R.drawable.deck_logo), null, tint = Color.Unspecified, modifier = Modifier.size(88.dp))
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Deck Pro", color = Color.White, fontSize = 34.sp, fontWeight = FontWeight.Bold)
                Text(stringResource(R.string.control_your_presentations_with_ease), color = DeckColors.Secondary, fontSize = 17.sp, textAlign = TextAlign.Center)
            }
            Column(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                listOf(
                    stringResource(R.string.wireless_slide_control_over_bluetooth),
                    stringResource(R.string.pointer_spotlight_and_remote_keyboard),
                    stringResource(R.string.presentation_timer_with_haptics)
                ).forEach { feature ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.CheckCircle, null, tint = DeckColors.Green, modifier = Modifier.size(22.dp))
                        Spacer(Modifier.width(12.dp))
                        Text(feature, color = Color.White, fontSize = 17.sp)
                    }
                }
            }

            if (subscriptions.status is SubscriptionStatus.Subscribed) {
                Text(stringResource(R.string.youre_subscribed_thank_you), color = DeckColors.Green, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                PrimaryButton(stringResource(R.string.manage_subscription)) { open(BillingConstants.manageUrl(context.packageName)) }
            } else {
                val price = subscriptions.priceText
                when {
                    price != null -> Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Text(
                            if (subscriptions.offerHasFreeTrial) "${BillingConstants.TRIAL_DAYS} days free, then $price" else price,
                            color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Medium, textAlign = TextAlign.Center
                        )
                        PrimaryButton(
                            if (subscriptions.offerHasFreeTrial) stringResource(R.string.start_free_trial) else stringResource(R.string.subscribe),
                            enabled = !subscriptions.isPurchasing
                        ) { (context as? Activity)?.let { subscriptions.purchase(it) } }
                        Text(stringResource(R.string.cancel_anytime_in_google_play_renews), color = DeckColors.Secondary, fontSize = 12.sp, textAlign = TextAlign.Center)
                    }
                    subscriptions.productLoadFailed -> Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Text(stringResource(R.string.subscriptions_arent_available_right_now_check), color = DeckColors.Secondary, fontSize = 15.sp, textAlign = TextAlign.Center)
                        PrimaryButton(stringResource(R.string.try_again)) {
                            subscriptions.refresh()
                            (context as? Activity)?.let { subscriptions.purchase(it) }
                        }
                    }
                    else -> CircularProgressIndicator(color = Color.White)
                }
                Text(
                    stringResource(R.string.restore_purchases), color = DeckColors.Blue, fontSize = 15.sp, fontWeight = FontWeight.Medium,
                    modifier = Modifier.pressable({ subscriptions.restore() }).padding(8.dp)
                )
            }

            subscriptions.errorMessage?.let { Text(it, color = DeckColors.Orange, fontSize = 13.sp, textAlign = TextAlign.Center) }

            Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.terms_of_service), color = DeckColors.Blue, fontSize = 13.sp, modifier = Modifier.pressable({ open(BillingConstants.TERMS_URL) }))
                Text("·", color = DeckColors.Secondary)
                Text(stringResource(R.string.privacy_policy), color = DeckColors.Blue, fontSize = 13.sp, modifier = Modifier.pressable({ open(BillingConstants.PRIVACY_URL) }))
            }
        }
    }
}
