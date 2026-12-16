package com.velora.alarm_sound

import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Registered in every engine (app, tracking service, push handler). */
class AlarmSoundPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "velora/alarm_sound")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                val sound = call.argument<String>("sound")
                val ids = call.argument<List<Int>>("ids")
                if (sound == null || ids == null) {
                    result.error("ARGS", "sound and ids are required", null)
                } else {
                    result.success(AlarmSound.start(context, sound, ids.toSet()))
                }
            }
            "sync" -> {
                AlarmSound.sync(context)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}

/**
 * One looping player for the whole process, shared by every engine. Plays
 * only outside normal ringer mode (in normal mode the notification's own
 * sound rings), and stops once none of [ids] is showing.
 */
object AlarmSound {
    private const val TAG = "VeloraAlarmSound"
    private val main = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private var ids: Set<Int> = emptySet()
    private var watcher: Runnable? = null

    @Synchronized
    fun start(context: Context, sound: String, ids: Set<Int>): Boolean {
        val audio = context.getSystemService(AudioManager::class.java)
        if (audio.ringerMode == AudioManager.RINGER_MODE_NORMAL) return false
        this.ids = this.ids + ids
        if (player != null) return true
        val res = context.resources.getIdentifier(sound, "raw", context.packageName)
        if (res == 0) {
            Log.w(TAG, "no raw resource $sound")
            return false
        }
        return try {
            val p = MediaPlayer()
            p.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            context.resources.openRawResourceFd(res).use {
                p.setDataSource(it.fileDescriptor, it.startOffset, it.length)
            }
            p.isLooping = true
            p.setWakeMode(context.applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
            p.prepare()
            p.start()
            player = p
            watch(context.applicationContext)
            Log.i(TAG, "ringing on the alarm stream (ringer mode ${audio.ringerMode})")
            true
        } catch (e: Exception) {
            Log.w(TAG, "could not play $sound", e)
            stop()
            false
        }
    }

    /** Stops when none of the alarm notifications is showing. */
    @Synchronized
    fun sync(context: Context) {
        if (player != null && !anyShowing(context)) stop()
    }

    private fun anyShowing(context: Context): Boolean {
        val nm = context.getSystemService(NotificationManager::class.java)
        return nm.activeNotifications.any { it.id in ids }
    }

    private fun watch(context: Context) {
        val r = object : Runnable {
            override fun run() {
                sync(context)
                if (player != null) main.postDelayed(this, 1000)
            }
        }
        watcher = r
        // The notification is posted just before start; give it a moment.
        main.postDelayed(r, 2000)
    }

    @Synchronized
    fun stop() {
        watcher?.let(main::removeCallbacks)
        watcher = null
        ids = emptySet()
        player?.let {
            try {
                it.stop()
            } catch (_: IllegalStateException) {
            }
            it.release()
            Log.i(TAG, "stopped")
        }
        player = null
    }
}
