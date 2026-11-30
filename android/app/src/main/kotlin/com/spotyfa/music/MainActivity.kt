package com.spotyfa.music

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceFragmentActivity() {
    private val NOTIFICATION_CLICK_ACTION = "com.spotyfa.music.NOTIFICATION_CLICK"
    private val DEFAULT_NOTIFICATION_CLICK_ACTION = "com.ryanheise.audioservice.NOTIFICATION_CLICK"
    private val CHANNEL = "com.spotyfa.music/notification"
    private val AUDIO_CHANNEL_ID = "com.spotyfa.music.audio"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createNotificationChannel()
        handleNotificationIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleNotificationIntent(intent)
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                AUDIO_CHANNEL_ID,
                "SpotyFa Music Playback",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Music playback controls and progress"
                // Low importance so it doesn't make sound/vibrate for ongoing playback
                enableLights(false)
                enableVibration(false)
                setShowBadge(true)
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(channel)
        }
    }

    private fun handleNotificationIntent(intent: Intent?) {
        if (intent?.action == NOTIFICATION_CLICK_ACTION || intent?.action == DEFAULT_NOTIFICATION_CLICK_ACTION) {
            // Send message to Flutter to navigate to NowPlaying screen
            val flutterEngine = flutterEngine ?: return
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).invokeMethod("onNotificationClick", null)
        }
    }
}
