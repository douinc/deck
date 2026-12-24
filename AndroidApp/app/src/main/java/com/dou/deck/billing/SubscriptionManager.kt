package com.dou.deck.billing

import android.app.Activity
import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.PurchasesUpdatedListener
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import com.android.billingclient.api.acknowledgePurchase
import com.android.billingclient.api.queryProductDetails
import com.android.billingclient.api.queryPurchasesAsync
import com.dou.deck.R
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull

/** Where the user stands. Mirrors `AppSubscriptionStatus` in Swift. */
sealed class SubscriptionStatus {
    /** Still checking. */
    data object NotDetermined : SubscriptionStatus()
    /** In the 7-day local trial. */
    data class Trial(val daysRemaining: Int) : SubscriptionStatus()
    /** An active (or grace-period) Play subscription. */
    data object Subscribed : SubscriptionStatus()
    /** Trial over and no subscription. */
    data object Expired : SubscriptionStatus()
}

/**
 * Subscription state and purchases through Google Play Billing, gated the
 * same way as iOS's `SubscriptionManager`: an active subscription wins;
 * otherwise a 7-day local trial starts on first launch; after that, the
 * paywall.
 */
class SubscriptionManager(private val context: Context) : PurchasesUpdatedListener {

    var status by mutableStateOf<SubscriptionStatus>(SubscriptionStatus.NotDetermined); private set
    var product by mutableStateOf<ProductDetails?>(null); private set
    var productLoadFailed by mutableStateOf(false); private set
    var isPurchasing by mutableStateOf(false); private set
    var errorMessage by mutableStateOf<String?>(null); private set

    val hasAccess: Boolean get() = status is SubscriptionStatus.Trial || status is SubscriptionStatus.Subscribed

    val trialDaysRemaining: Int? get() = (status as? SubscriptionStatus.Trial)?.daysRemaining

    private val trial = TrialTracker(context)
    private val scope = MainScope()
    private val refreshLock = Mutex()
    private val client: BillingClient = BillingClient.newBuilder(context.applicationContext)
        .setListener(this)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .enableAutoServiceReconnection()
        .build()

    init {
        refresh()
        scope.launch { loadProduct() }
    }

    /** Re-checks the subscription (on launch, when the app returns, after a purchase). */
    fun refresh() {
        scope.launch { updateStatus() }
    }

    private suspend fun ensureConnected(): Boolean {
        if (client.isReady) return true
        val done = CompletableDeferred<Boolean>()
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                done.complete(result.responseCode == BillingClient.BillingResponseCode.OK)
            }

            override fun onBillingServiceDisconnected() {
                done.complete(false)
            }
        })
        return withTimeoutOrNull(CONNECT_TIMEOUT) { done.await() } ?: false
    }

    suspend fun loadProduct() {
        productLoadFailed = false
        if (!ensureConnected()) {
            productLoadFailed = true
            return
        }
        val params = QueryProductDetailsParams.newBuilder()
            .setProductList(
                listOf(
                    QueryProductDetailsParams.Product.newBuilder()
                        .setProductId(BillingConstants.SUBSCRIPTION_PRODUCT_ID)
                        .setProductType(BillingClient.ProductType.SUBS)
                        .build()
                )
            )
            .build()
        val result = client.queryProductDetails(params)
        product = result.productDetailsList?.firstOrNull { it.productId == BillingConstants.SUBSCRIPTION_PRODUCT_ID }
        productLoadFailed = product == null
    }

    suspend fun updateStatus() = refreshLock.withLock {
        if (hasActiveSubscription()) {
            status = SubscriptionStatus.Subscribed
            return@withLock
        }
        status = when {
            trial.isTrialActive -> SubscriptionStatus.Trial(trial.daysRemaining)
            !trial.hasTrialStarted -> {
                // First launch: start the trial
                trial.startTrial()
                SubscriptionStatus.Trial(BillingConstants.TRIAL_DAYS)
            }
            else -> SubscriptionStatus.Expired
        }
    }

    private suspend fun hasActiveSubscription(): Boolean {
        if (!ensureConnected()) return false
        val result = client.queryPurchasesAsync(
            QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.SUBS).build()
        )
        if (result.billingResult.responseCode != BillingClient.BillingResponseCode.OK) return false
        val active = result.purchasesList.filter {
            it.productsList.any { product -> product.productId == BillingConstants.SUBSCRIPTION_PRODUCT_ID } &&
                it.purchaseState == Purchase.PurchaseState.PURCHASED
        }
        active.forEach { acknowledge(it) }
        return active.isNotEmpty()
    }

    private suspend fun acknowledge(purchase: Purchase) {
        if (purchase.isAcknowledged) return
        client.acknowledgePurchase(
            AcknowledgePurchaseParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build()
        )
    }

    /** The offer to buy: Play's free-trial offer if this account is eligible, else the base plan. */
    val offer: ProductDetails.SubscriptionOfferDetails?
        get() {
            val offers = product?.subscriptionOfferDetails.orEmpty()
                .filter { it.basePlanId == BillingConstants.BASE_PLAN_ID }
                .ifEmpty { product?.subscriptionOfferDetails.orEmpty() }
            return offers.firstOrNull { offer -> offer.pricingPhases.pricingPhaseList.any { it.priceAmountMicros == 0L } }
                ?: offers.firstOrNull { it.offerId == null }
                ?: offers.firstOrNull()
        }

    /** True when the offer starts with a free phase (Play's trial). */
    val offerHasFreeTrial: Boolean
        get() = offer?.pricingPhases?.pricingPhaseList?.firstOrNull()?.priceAmountMicros == 0L

    /** "$19.99 / year", from the recurring phase. */
    val priceText: String?
        get() {
            val phase = offer?.pricingPhases?.pricingPhaseList?.lastOrNull() ?: return null
            val price = phase.formattedPrice
            return when (phase.billingPeriod) {
                "P1Y" -> context.getString(R.string.price_per_year, price)
                "P1M" -> context.getString(R.string.price_per_month, price)
                "P1W" -> context.getString(R.string.price_per_week, price)
                "P6M" -> context.getString(R.string.price_per_six_months, price)
                "P3M" -> context.getString(R.string.price_per_three_months, price)
                else -> "$price / ${phase.billingPeriod}"
            }
        }

    fun purchase(activity: Activity) {
        val details = product ?: run {
            scope.launch { loadProduct() }
            return
        }
        val offer = offer ?: return
        errorMessage = null
        val params = BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(
                listOf(
                    BillingFlowParams.ProductDetailsParams.newBuilder()
                        .setProductDetails(details)
                        .setOfferToken(offer.offerToken)
                        .build()
                )
            )
            .build()
        val result = client.launchBillingFlow(activity, params)
        isPurchasing = result.responseCode == BillingClient.BillingResponseCode.OK
        if (!isPurchasing) errorMessage = context.getString(R.string.couldnt_start_the_purchase, result.debugMessage.ifEmpty { "code ${result.responseCode}" })
    }

    /** Play restores automatically; this just re-reads what Play knows. */
    fun restore() {
        scope.launch {
            updateStatus()
            if (status !is SubscriptionStatus.Subscribed) errorMessage = context.getString(R.string.no_active_deck_pro_subscription_found)
        }
    }

    override fun onPurchasesUpdated(result: BillingResult, purchases: MutableList<Purchase>?) {
        scope.launch {
            isPurchasing = false
            when (result.responseCode) {
                BillingClient.BillingResponseCode.OK -> {
                    purchases.orEmpty()
                        .filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
                        .forEach { acknowledge(it) }
                    updateStatus()
                }
                BillingClient.BillingResponseCode.USER_CANCELED -> Unit
                BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED -> updateStatus()
                else -> errorMessage = context.getString(R.string.purchase_failed, result.debugMessage.ifEmpty { "code ${result.responseCode}" })
            }
        }
    }

    private companion object {
        const val CONNECT_TIMEOUT = 5_000L
    }
}
