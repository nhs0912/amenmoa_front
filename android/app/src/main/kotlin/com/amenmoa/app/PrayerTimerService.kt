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
        startForeground(NOTIFICATION_ID, notification(session, shownElapsed, duration, sampled, running && !expired, confirmation))
        if (running && expires && remaining > 0) {
            handler.postDelayed({
                getSystemService(NotificationManager::class.java).notify(
                    NOTIFICATION_ID,
                    notification(session, elapsed + limit, duration, sampled, false, duration == 0L),
                )
            }, remaining)
        }
        return START_NOT_STICKY
    }

    private fun notification(
        session: String, elapsed: Long, duration: Long, sampled: Long, running: Boolean, confirmation: Boolean,
    ): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "기도 타이머", NotificationManager.IMPORTANCE_LOW)
            )
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val openApp = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val complete = duration > 0 && elapsed >= duration
        val countDown = duration > 0 && Build.VERSION.SDK_INT >= 24
        val value = if (duration > 0) (duration - elapsed).coerceAtLeast(0) else elapsed
        val time = String.format(Locale.ROOT, "%02d:%02d", value / 60, value % 60)
        val detail = when {
            complete -> "목표 시간 완료"
            confirmation -> "아직 기도 중인가요? · $time"
            !running -> "일시정지 · $time"
            else -> "기도 중"
        }
        builder.setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setCategory("stopwatch")
            .setContentTitle("기도 타이머")
            .setContentText(detail)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setContentIntent(openApp)
            .setShowWhen(running)
            .setUsesChronometer(running)
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        if (running) {
            builder.setWhen(if (countDown) sampled + value * 1000 else sampled - elapsed * 1000)
        }
        if (Build.VERSION.SDK_INT >= 24) builder.setChronometerCountDown(countDown)
        if (!complete) {
            builder.addAction(action(session, if (running) "pause" else "resume", if (running) "일시정지" else "이어가기", 1))
        }
        builder.addAction(action(session, "finish", "마치기", 2))
        return builder.build()
    }

    private fun action(session: String, command: String, label: String, request: Int): Notification.Action {
        val intent = Intent(this, PrayerTimerService::class.java).setAction(command).putExtra("sessionId", session)
        val pending = PendingIntent.getService(this, request, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return Notification.Action.Builder(null, label, pending).build()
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
