package com.velora.app

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.telephony.TelephonyManager
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        showOverLockIfAlarm(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        showOverLockIfAlarm(intent)
        super.onNewIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "velora/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // X-Network-Carrier (docs/api/README.md). Needs no permission.
                    "carrier" -> {
                        val tm = getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
                        result.success(tm?.networkOperatorName?.takeIf { it.isNotBlank() })
                    }
                    // Was the app built with a Google Maps key? (else OpenStreetMap)
                    "hasMapsKey" -> {
                        val key = try {
                            packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
                                .metaData?.getString("com.google.android.geo.API_KEY")
                        } catch (e: Exception) {
                            null
                        }
                        result.success(!key.isNullOrBlank())
                    }
                    // Android 14+: may the field alarm open full screen?
                    "canFullScreen" -> {
                        val ok = if (Build.VERSION.SDK_INT >= 34) {
                            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                                .canUseFullScreenIntent()
                        } else true
                        result.success(ok)
                    }
                    // The field alarm was answered: the app goes back behind the lock screen.
                    "setShowOverLock" -> {
                        setShowOverLock(call.arguments as? Boolean ?: false)
                        result.success(null)
                    }
                    // The clock warning: Settings → Date & time.
                    "openDateSettings" -> {
                        try {
                            startActivity(
                                Intent(android.provider.Settings.ACTION_DATE_SETTINGS)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Only the field alarm and a pushed field buzzer may show the app over
     * the lock screen (and turn the screen on). Their notifications
     * (flutter_local_notifications) open the app with action
     * SELECT_NOTIFICATION and the payload; anything else stays behind the lock.
     */
    private fun showOverLockIfAlarm(intent: Intent?) {
        if (intent?.action != "SELECT_NOTIFICATION") return
        val payload = intent.getStringExtra("payload") ?: return
        if (isAlarmPayload(payload)) setShowOverLock(true)
    }

    /** The stillness alarm (`kind: alarm`) or a buzzer push (13/12: a
     *  buzzer launch stayed behind the lock with the screen off). */
    private fun isAlarmPayload(payload: String): Boolean =
        payload.contains("\"kind\":\"alarm\"") ||
            payload.contains("\"type\":\"field_alert_buzzer\"")

    private fun setShowOverLock(show: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(show)
            setTurnScreenOn(show)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            @Suppress("DEPRECATION")
            if (show) window.addFlags(flags) else window.clearFlags(flags)
        }
    }
}
