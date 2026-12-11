package com.dou.deck.billing

import android.content.Context
import androidx.core.content.edit
import java.util.concurrent.TimeUnit

/**
 * Tracks the 7-day no-sign-up trial. iOS keeps the start date in the
 * Keychain, which survives deleting the app; Android has no equivalent, so
 * this lives in its own SharedPreferences file that Auto Backup includes
 * (see res/xml/backup_rules.xml). With backup on, it comes back after a
 * reinstall; without it, reinstalling starts a new local trial.
 */
class TrialTracker(context: Context) {
    private val prefs = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
    private val duration = TimeUnit.DAYS.toMillis(BillingConstants.TRIAL_DAYS.toLong())

    val trialStart: Long? get() = prefs.getLong(KEY, 0L).takeIf { it > 0 }

    val hasTrialStarted: Boolean get() = trialStart != null

    val isTrialActive: Boolean
        get() = trialStart?.let { System.currentTimeMillis() < it + duration } ?: false

    /** Whole days left, like Calendar.dateComponents([.day]) on iOS. */
    val daysRemaining: Int
        get() {
            val start = trialStart ?: return 0
            val left = start + duration - System.currentTimeMillis()
            return maxOf(0, TimeUnit.MILLISECONDS.toDays(left).toInt())
        }

    fun startTrial() {
        if (trialStart == null) prefs.edit { putLong(KEY, System.currentTimeMillis()) }
    }

    companion object {
        const val FILE = "deck_trial"
        private const val KEY = "trialStartMillis"
    }
}
