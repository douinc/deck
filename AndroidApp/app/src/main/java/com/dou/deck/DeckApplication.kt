package com.dou.deck

import android.app.Application
import com.dou.deck.billing.SubscriptionManager
import com.dou.deck.connection.ConnectionManager
import com.dou.deck.timer.Haptics
import com.dou.deck.timer.PresentationTimer
import com.dou.deck.timer.PresentingNotification

/** Owns the app-wide services, which outlive any one screen. */
class DeckApplication : Application() {
    lateinit var prefs: Prefs; private set
    lateinit var haptics: Haptics; private set
    lateinit var connection: ConnectionManager; private set
    lateinit var timer: PresentationTimer; private set
    lateinit var subscriptions: SubscriptionManager; private set
    private lateinit var notification: PresentingNotification

    override fun onCreate() {
        super.onCreate()
        instance = this
        prefs = Prefs(this)
        haptics = Haptics(this, prefs)
        connection = ConnectionManager(this, haptics)
        timer = PresentationTimer(haptics)
        subscriptions = SubscriptionManager(this)
        notification = PresentingNotification(this)

        connection.onLinkChanged = { _, _ -> refreshNotification() }
        timer.onStateChanged = { refreshNotification() }

        // Returning users: start looking right away. First launch waits for
        // onboarding to explain the Bluetooth permission.
        if (prefs.onboardingCompleted) connection.beginDiscovery()
    }

    /** Aim mode needs a gyroscope; Trackpad mode works everywhere. */
    val hasGyroscope: Boolean
        get() = getSystemService(android.hardware.SensorManager::class.java)
            ?.getDefaultSensor(android.hardware.Sensor.TYPE_GYROSCOPE) != null

    fun refreshNotification() = notification.update(connection.connectedName, timer)

    companion object {
        lateinit var instance: DeckApplication
            private set
    }
}
