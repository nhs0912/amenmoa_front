package com.amenmoa.app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingUpdate: Intent? = null
    private var requestedNotifications = false

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && pendingUpdate != null) requestTimerPermission()
    }

    private fun requestTimerPermission() {
        if (Build.VERSION.SDK_INT >= 33 && !requestedNotifications && hasWindowFocus()) {
            requestedNotifications = true
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_REQUEST)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.amenmoa/prayer_activity")
        PrayerTimerService.onAction = { action, id -> channel.invokeMethod(action, id) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    val id = call.argument<String>("sessionId")
                    if (id == null) {
                        result.error("missing_session", "Prayer session is required.", null)
                        return@setMethodCallHandler
                    }
                    val intent = Intent(this, PrayerTimerService::class.java).apply {
                        putExtra("sessionId", id)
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
            val update = pendingUpdate
            pendingUpdate = null
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED && update != null) publish(update)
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
