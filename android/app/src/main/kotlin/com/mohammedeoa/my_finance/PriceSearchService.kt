package com.mohammedeoa.my_finance

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import es.antonborri.home_widget.HomeWidgetLaunchIntent

// Keeps the app working while it compares prices, so the search goes on after
// the person leaves the app or turns the screen off. The search itself runs in
// Dart; this only holds a notification and keeps the processor awake.
class PriceSearchService : Service() {
    private var lock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            val n = notice(this, intent?.getStringExtra("title") ?: "", intent?.getStringExtra("text") ?: "")
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(ID, n)
            }
            if (lock == null) {
                lock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
                    .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "mali:prices")
                    .apply { setReferenceCounted(false) }
            }
            // Let go by itself if the search never says it ended.
            lock?.acquire(60 * 60 * 1000L)
        } catch (e: Exception) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    // Android 15 limits how long such work may run in a day.
    override fun onTimeout(startId: Int, fgsType: Int) {
        stopSelf()
    }

    override fun onDestroy() {
        try {
            lock?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {}
        lock = null
        super.onDestroy()
    }

    companion object {
        private const val ID = 7402
        private const val CHANNEL = "price_search"

        private fun notice(c: Context, title: String, text: String): Notification {
            val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val b = if (Build.VERSION.SDK_INT >= 26) {
                nm.createNotificationChannel(NotificationChannel(CHANNEL, "البحث عن الأسعار", NotificationManager.IMPORTANCE_LOW))
                Notification.Builder(c, CHANNEL)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(c)
            }
            // Opens the page of the prices, where the search shows how far it is.
            b.setContentIntent(HomeWidgetLaunchIntent.getActivity(c, MainActivity::class.java, Uri.parse("mali://prices")))
            return b.setSmallIcon(R.mipmap.ic_launcher).setContentTitle(title).setContentText(text)
                .setOngoing(true).setOnlyAlertOnce(true).build()
        }

        fun start(c: Context, title: String, text: String): Boolean = try {
            val i = Intent(c, PriceSearchService::class.java).putExtra("title", title).putExtra("text", text)
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
            true
        } catch (e: Exception) {
            false
        }

        fun update(c: Context, title: String, text: String) {
            try {
                (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(ID, notice(c, title, text))
            } catch (_: Exception) {}
        }

        fun stop(c: Context) {
            c.stopService(Intent(c, PriceSearchService::class.java))
        }
    }
}
