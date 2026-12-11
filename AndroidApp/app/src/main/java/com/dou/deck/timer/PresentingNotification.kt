package com.dou.deck.timer

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.dou.deck.MainActivity
import com.dou.deck.R

/**
 * Android's stand-in for the iOS Live Activity: an ongoing, silent
 * notification while connected, showing the receiver's name and the talk
 * timer. The system chronometer keeps the time live without re-posting it
 * every second. A plain notification (no foreground service): Deck keeps the
 * screen on while the remote is open, which is what keeps the link alive.
 */
class PresentingNotification(private val context: Context) {

    private val manager = NotificationManagerCompat.from(context)

    init {
        val channel = NotificationChannel(CHANNEL_ID, "Presenting", NotificationManager.IMPORTANCE_LOW).apply {
            description = "Shows the connected computer and your talk timer while you present."
            setShowBadge(false)
        }
        context.getSystemService(NotificationManager::class.java)?.createNotificationChannel(channel)
    }

    /** Shows, updates or removes the notification. */
    fun update(receiverName: String?, timer: PresentationTimer) {
        if (receiverName == null) {
            manager.cancel(NOTIFICATION_ID)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return

        val open = PendingIntent.getActivity(
            context, 0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_deck)
            .setContentTitle("Presenting on $receiverName")
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)

        val total = timer.config.totalDuration
        val limit = total?.let { "${it / 60} min" }
        if (timer.isRunning) {
            val now = System.currentTimeMillis()
            builder.setShowWhen(true).setUsesChronometer(true)
            val remaining = total?.let { it - timer.elapsedTime }
            if (remaining != null && remaining > 0) {
                builder.setChronometerCountDown(true)
                    .setWhen(now + remaining * 1000)
                    .setContentText("Left of $limit")
            } else {
                builder.setWhen(now - timer.elapsedTime * 1000)
                    .setContentText(if (limit != null) "Over $limit" else "Elapsed")
            }
        } else {
            builder.setShowWhen(false).setContentText(
                when {
                    timer.elapsedTime > 0 -> "Paused · ${PresentationTimer.format(timer.elapsedTime)}"
                    limit != null -> "Timer ready · $limit limit"
                    else -> "Timer ready"
                }
            )
        }
        manager.notify(NOTIFICATION_ID, builder.build())
    }


    private companion object {
        const val CHANNEL_ID = "presenting"
        const val NOTIFICATION_ID = 1
    }
}
