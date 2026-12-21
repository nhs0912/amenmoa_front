package com.amenmoa.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import java.util.Locale

class PrayerTimerService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var currentSession: String? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val session = intent?.getStringExtra("sessionId")
        if (intent == null || session == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        val action = intent.action
        if (action != null) {
            if (session == currentSession) onAction?.invoke(action, session)
            return START_NOT_STICKY
        }

        val liveUpdates = intent.getBooleanExtra("liveUpdates", true)
        val title = intent.getStringExtra("title")?.trim()?.takeIf { it.isNotEmpty() } ?: "기도 타이머"
        currentSession = session
        handler.removeCallbacksAndMessages(null)
        val duration = intent.getLongExtra("durationSeconds", 0)
        val elapsed = intent.getLongExtra("elapsedSeconds", 0)
        val sampled = intent.getLongExtra("sampledAtMillis", System.currentTimeMillis())
        val idle = intent.getLongExtra("idleSeconds", 0)
        val running = intent.getBooleanExtra("running", false)
        val elapsedSinceSample = (System.currentTimeMillis() - sampled).coerceAtLeast(0)
        val limit = if (duration > 0) duration - elapsed else idle
        val remaining = limit * 1000 - elapsedSinceSample
        val expires = duration > 0 || idle > 0
        val expired = running && expires && remaining <= 0
        val shownElapsed = if (expired) elapsed + limit else elapsed
        val confirmation = expired && duration == 0L
        startForeground(NOTIFICATION_ID, notification(session, title, liveUpdates, shownElapsed, duration, sampled, running && !expired, confirmation))
        if (running && expires && remaining > 0) {
            handler.postDelayed({
                getSystemService(NotificationManager::class.java).notify(
                    NOTIFICATION_ID,
                    notification(session, title, liveUpdates, elapsed + limit, duration, sampled, false, duration == 0L),
                )
            }, remaining)
        }
        return START_NOT_STICKY
    }

    private fun notification(
        session: String, title: String, liveUpdates: Boolean, elapsed: Long, duration: Long, sampled: Long, running: Boolean, confirmation: Boolean,
    ): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "기도 타이머", NotificationManager.IMPORTANCE_DEFAULT).apply { setSound(null, null) }
            )
        }
        fun newBuilder() = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val openApp = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java)
                .setAction("com.amenmoa.OPEN_TIMER").putExtra("sessionId", session)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val complete = duration > 0 && elapsed >= duration
        val countDown = duration > 0 && Build.VERSION.SDK_INT >= 24
        val value = if (duration > 0) (duration - elapsed).coerceAtLeast(0) else elapsed
        val time = String.format(Locale.ROOT, "%02d:%02d", value / 60, value % 60)
        val whenMillis = sampled + (if (countDown) value else -elapsed) * 1000
        val base = SystemClock.elapsedRealtime() + (whenMillis - System.currentTimeMillis())
        fun card(expanded: Boolean): RemoteViews {
            val layout = if (expanded) R.layout.timer_expanded else R.layout.timer_compact
            return RemoteViews(packageName, layout).apply {
                setTextViewText(R.id.topic, title)
                setChronometerCountDown(R.id.time, countDown)
                setChronometer(R.id.time, base, null, running)
                if (!running) setTextViewText(R.id.time, time)
                if (expanded) {
                    setViewVisibility(R.id.toggle, if (complete) View.GONE else View.VISIBLE)
                    setTextViewText(R.id.toggle, if (running) "Ⅱ  일시정지" else "▶  이어가기")
                    setTextViewText(R.id.finish, "✓  마치기")
                    setOnClickPendingIntent(R.id.toggle, action(session, if (running) "pause" else "resume", 1))
                    setOnClickPendingIntent(R.id.finish, action(session, "finish", 2))
                }
            }
        }
        // System surfaces may ignore custom views, especially on a cover display.
        fun standard(label: String): Notification.Builder {
            val builder = newBuilder()
                .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
                .setCategory("stopwatch")
                .setContentTitle(label)
                .setOnlyAlertOnce(true)
                .setOngoing(true)
                .setContentIntent(openApp)
                .setShowWhen(running)
                .setUsesChronometer(running)
                .setWhen(whenMillis)
            if (running) {
                builder.setChronometerCountDown(countDown)
            } else {
                builder.setContentText(when {
                    confirmation -> "아직 기도 중인가요? · $time"
                    complete -> "목표 시간 완료"
                    else -> "일시정지 · $time"
                })
            }
            return builder
        }

        // The redacted lock screen must never contain the topic or action buttons.
        val redacted = standard("기도 타이머").setVisibility(Notification.VISIBILITY_PUBLIC).build()
        val builder = standard(title)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(redacted)
        if (liveUpdates && running && Build.VERSION.SDK_INT >= 36 && manager.canPostPromotedNotifications()) {
            // The typed setter requires SDK 36.1. Android 16 also accepts the documented extra.
            builder.addExtras(android.os.Bundle().apply { putBoolean("android.requestPromotedOngoing", true) })
            builder.addAction(Notification.Action.Builder(null, "일시정지", action(session, "pause", 1)).build())
            builder.addAction(Notification.Action.Builder(null, "마치기", action(session, "finish", 2)).build())
        } else {
            builder.setShowWhen(false)
                .setUsesChronometer(false)
                .setStyle(Notification.DecoratedCustomViewStyle())
                .setCustomContentView(card(false))
                .setCustomBigContentView(card(true))
        }
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder.build()
    }

    private fun action(session: String, command: String, request: Int): PendingIntent {
        val intent = Intent(this, PrayerTimerService::class.java).setAction(command).putExtra("sessionId", session)
        return PendingIntent.getService(this, request, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    companion object {
        const val CHANNEL_ID = "prayer_timer"
        private const val NOTIFICATION_ID = 415
        var onAction: ((String, String) -> Unit)? = null
    }
}
