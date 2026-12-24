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
        val channel = NotificationChannel(CHANNEL_ID, context.getString(R.string.presenting), NotificationManager.IMPORTANCE_LOW).apply {
            description = context.getString(R.string.shows_the_connected_computer_and_your)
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
            .setContentTitle(context.getString(R.string.presenting_on, receiverName))
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)

        val total = timer.config.totalDuration
        val limit = total?.let { (it / 60).toInt() }
        if (timer.isRunning) {
            val now = System.currentTimeMillis()
            builder.setShowWhen(true).setUsesChronometer(true)
            val remaining = total?.let { it - timer.elapsedTime }
            if (remaining != null && remaining > 0) {
                builder.setChronometerCountDown(true)
                    .setWhen(now + remaining * 1000)
                    .setContentText(context.getString(R.string.left_of_minutes, total.toInt() / 60))
            } else {
                builder.setWhen(now - timer.elapsedTime * 1000)
                    .setContentText(if (limit != null) context.getString(R.string.over_minutes, limit) else context.getString(R.string.elapsed))
            }
        } else {
            builder.setShowWhen(false).setContentText(
                when {
                    timer.elapsedTime > 0 -> context.getString(R.string.paused_time, PresentationTimer.format(timer.elapsedTime))
                    limit != null -> context.getString(R.string.timer_ready_min_limit, limit)
                    else -> context.getString(R.string.timer_ready)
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
