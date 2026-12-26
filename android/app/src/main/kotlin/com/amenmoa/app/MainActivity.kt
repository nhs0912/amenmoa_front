package com.amenmoa.app

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingUpdate: Intent? = null
    private var requestedNotifications = false
    private var permissionPending = false

    private fun channelBlocked(): Boolean = Build.VERSION.SDK_INT >= 26 &&
        getSystemService(NotificationManager::class.java)
            .getNotificationChannel(PrayerTimerService.CHANNEL_ID)?.importance == NotificationManager.IMPORTANCE_NONE

    private fun notificationsBlocked(): Boolean = Build.VERSION.SDK_INT >= 24 &&
        !getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    private fun openNotificationSettings() {
        val intent = when {
            Build.VERSION.SDK_INT >= 26 && !notificationsBlocked() && channelBlocked() ->
                Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    .putExtra(Settings.EXTRA_CHANNEL_ID, PrayerTimerService.CHANNEL_ID)
            Build.VERSION.SDK_INT >= 26 -> Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            else -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        }
        startActivity(intent)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && pendingUpdate != null) requestTimerPermission()
    }

    private fun requestTimerPermission() {
        if (Build.VERSION.SDK_INT >= 33 && !requestedNotifications && hasWindowFocus()) {
            requestedNotifications = true
            permissionPending = true
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_REQUEST)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.amenmoa/share")
            .setMethodCallHandler { call, result ->
                val url = call.arguments as? String
                if (call.method != "shareLink" || url == null) {
                    result.notImplemented()
                } else {
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, url)
                    }
                    startActivity(Intent.createChooser(send, null))
                    result.success(true)
                }
            }
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.amenmoa/prayer_activity")
        PrayerTimerService.onAction = { action, id -> channel.invokeMethod(action, id) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "openSettings" -> {
                    openNotificationSettings()
                    result.success(true)
                }
                "update" -> {
                    val id = call.argument<String>("sessionId")
                    if (id == null) {
                        result.error("missing_session", "Prayer session is required.", null)
                        return@setMethodCallHandler
                    }
                    val intent = Intent(this, PrayerTimerService::class.java).apply {
                        putExtra("sessionId", id)
                        putExtra("liveUpdates", call.argument<Boolean>("liveUpdates") != false)
                        putExtra("title", call.argument<String>("title"))
                        putExtra("elapsedSeconds", call.argument<Number>("elapsedSeconds")?.toLong() ?: 0L)
                        putExtra("durationSeconds", call.argument<Number>("durationSeconds")?.toLong() ?: 0L)
                        putExtra("sampledAtMillis", call.argument<Number>("sampledAtMillis")?.toLong() ?: System.currentTimeMillis())
                        putExtra("idleSeconds", call.argument<Number>("idleSeconds")?.toLong() ?: 0L)
                        putExtra("running", call.argument<Boolean>("running") == true)
                    }
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                    ) {
                        pendingUpdate = intent
                        requestTimerPermission()
                        if (requestedNotifications && !permissionPending) {
                            channel.invokeMethod("blocked", id)
                        }
                        result.success(false)
                    } else if (notificationsBlocked() || channelBlocked()) {
                        channel.invokeMethod("blocked", id)
                        result.success(false)
                    } else {
                        pendingUpdate = null
                        result.success(publish(intent))
                    }
                }
                "end" -> {
                    pendingUpdate = null
                    stopService(Intent(this, PrayerTimerService::class.java))
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == "com.amenmoa.OPEN_TIMER") {
            intent.getStringExtra("sessionId")?.let { PrayerTimerService.onAction?.invoke("detail", it) }
        }
    }

    private fun publish(intent: Intent): Boolean {
        try {
            if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
            return true
        } catch (error: IllegalStateException) {
            Log.w("PrayerTimer", "Android deferred starting the timer notification", error)
        } catch (error: SecurityException) {
            Log.w("PrayerTimer", "Android denied the timer notification", error)
        }
        return false
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NOTIFICATION_REQUEST) {
            permissionPending = false
            val update = pendingUpdate
            pendingUpdate = null
            if (update != null) {
                if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED && !channelBlocked()) {
                    publish(update)
                } else {
                    update.getStringExtra("sessionId")?.let { PrayerTimerService.onAction?.invoke("blocked", it) }
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        PrayerTimerService.onAction = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        const val NOTIFICATION_REQUEST = 419
    }
}
