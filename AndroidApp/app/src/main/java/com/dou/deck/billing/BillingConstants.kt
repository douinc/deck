package com.dou.deck.billing

/**
 * Google Play product setup. These must exist in Play Console
 * (Monetize › Products › Subscriptions) before purchases work:
 *
 * - Subscription product ID: [SUBSCRIPTION_PRODUCT_ID], the same ID as the
 *   iOS App Store product (valid on Play: lowercase, digits, '.', '_').
 * - Base plan [BASE_PLAN_ID]: auto-renewing, billed every year.
 * - Offer [TRIAL_OFFER_ID] on that base plan: one free phase of 7 days,
 *   eligibility "new customer acquisition, never had this subscription".
 *
 * On top of Play's own trial offer, the app grants a 7-day local trial on
 * first launch (no sign-up), exactly like iOS (see TrialTracker).
 */
object BillingConstants {
    const val SUBSCRIPTION_PRODUCT_ID = "com.dou.clicker_ios.subscription.yearly"
    const val BASE_PLAN_ID = "yearly"
    const val TRIAL_OFFER_ID = "free-trial"
    const val TRIAL_DAYS = 7

    const val TERMS_URL = "https://play.google.com/about/play-terms/"
    const val PRIVACY_URL = "https://douinc.github.io/deck/PRIVACY_POLICY.html"

    fun manageUrl(packageName: String) =
        "https://play.google.com/store/account/subscriptions?sku=$SUBSCRIPTION_PRODUCT_ID&package=$packageName"
}
