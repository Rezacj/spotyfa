package com.spotyfa.music

import android.app.Application
import com.ryanheise.audioservice.AudioServicePlugin

class SpotyFaApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // Set the Flutter engine ID to match the main Flutter app's engine
        // The default Flutter engine ID is "io.flutter" - this is what the main app uses
        // This must be called BEFORE any FlutterEngine is created
        AudioServicePlugin.setFlutterEngineId("io.flutter")
    }
}