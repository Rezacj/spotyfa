# Preserve notification icons
-keep class android.graphics.drawable.Icon { *; }
-keep class androidx.core.graphics.drawable.IconCompat { *; }

# Preserve FileProvider
-keep class androidx.core.content.FileProvider { *; }

# Preserve audio_service classes
-keep class com.ryanheise.audioservice.** { *; }

# Preserve MediaSession/Notification related classes
-keep class android.media.session.** { *; }
-keep class android.app.Notification { *; }
-keep class android.app.NotificationChannel { *; }
-keep class android.app.NotificationManager { *; }
-keep class androidx.media.** { *; }
-keep class androidx.media3.** { *; }

# Notification icon resources are retained for release resource shrinking via
# res/raw/keep.xml (audio_service loads the icon dynamically with getIdentifier).