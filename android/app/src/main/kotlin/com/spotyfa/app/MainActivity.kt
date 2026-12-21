package com.spotyfa.app

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

private class MediaOperationException(
    val code: String,
    message: String,
) : Exception(message)

class MainActivity : AudioServiceActivity() {
    private val TAG = "SpotyFa"
    private val NOTIFICATION_CHANNEL = "com.spotyfa.app/notification"
    private val STORY_VIDEO_CHANNEL = "com.spotyfa.app/story_video"
    private val MEDIA_FILES_CHANNEL = "com.spotyfa.app/media_files"
    private val CHANNEL_ID = "com.spotyfa.app.channel.audio"
    private val CHANNEL_NAME = "SpotyFa Music Playback"
    private val CHANNEL_DESCRIPTION = "Background music playback and lock-screen controls"
    private val DELETE_REQUEST_CODE = 47021

    private val mainHandler = Handler(Looper.getMainLooper())
    private val videoExportExecutor = Executors.newSingleThreadExecutor()
    private val galleryExecutor = Executors.newSingleThreadExecutor()
    private val transferExecutor = Executors.newSingleThreadExecutor()
    @Volatile
    private var activeVideoCancel: AtomicBoolean? = null
    private var pendingDeleteResult: MethodChannel.Result? = null
    private var pendingDeleteUri: Uri? = null
    private var pendingDeleteNeedsRetry = false

    override fun configureFlutterEngine(flutterEngine: io.flutter.embedding.engine.FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NOTIFICATION_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "createNotificationChannel") {
                createNotificationChannel()
                result.success(true)
            } else {
                result.notImplemented()
            }
        }

        val storyVideoChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            STORY_VIDEO_CHANNEL
        )
        storyVideoChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "exportStoryVideo" -> handleExportStoryVideo(storyVideoChannel, call, result)
                "cancelStoryVideoExport" -> {
                    activeVideoCancel?.set(true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MEDIA_FILES_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "deleteAudioFile" -> handleDeleteAudioFile(call, result)
                "saveMediaToGallery" -> handleSaveMediaToGallery(call, result)
                "resolveAudioFileForTransfer" -> handleResolveAudioFileForTransfer(call, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun handleDeleteAudioFile(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val rawUri = args?.get("uri") as? String
        if (rawUri.isNullOrBlank()) {
            result.error("INVALID_ARGS", "Missing audio file URI.", null)
            return
        }
        if (pendingDeleteResult != null) {
            result.error("BUSY", "Another delete request is already running.", null)
            return
        }
        val uri = try {
            Uri.parse(rawUri)
        } catch (_: Throwable) {
            result.error("INVALID_ARGS", "Invalid audio file URI.", null)
            return
        }
        if (!uri.scheme.equals("content", ignoreCase = true)) {
            result.error("UNSUPPORTED_URI", "Only MediaStore content URIs are supported.", null)
            return
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val directCount = try {
                    contentResolver.delete(uri, null, null)
                } catch (_: SecurityException) {
                    -1
                }
                if (directCount > 0 || (directCount == 0 && !mediaStoreItemExists(uri))) {
                    result.success(mapOf("status" to "deleted"))
                    return
                }
                val deleteRequest = MediaStore.createDeleteRequest(contentResolver, listOf(uri))
                pendingDeleteResult = result
                pendingDeleteUri = uri
                pendingDeleteNeedsRetry = false
                startIntentSenderForResult(
                    deleteRequest.intentSender,
                    DELETE_REQUEST_CODE,
                    null,
                    0,
                    0,
                    0
                )
                return
            }

            if (Build.VERSION.SDK_INT == Build.VERSION_CODES.Q) {
                try {
                    val deletedCount = contentResolver.delete(uri, null, null)
                    if (deletedCount > 0 || !mediaStoreItemExists(uri)) {
                        result.success(mapOf("status" to "deleted"))
                        return
                    }
                    result.error("DELETE_FAILED", "The audio file could not be deleted.", null)
                } catch (security: SecurityException) {
                    val intentSender = recoverableActionIntentSender(security)
                    if (intentSender == null) {
                        result.error(
                            "DELETE_FAILED",
                            security.message ?: "The audio file could not be deleted.",
                            null
                        )
                        return
                    }
                    pendingDeleteResult = result
                    pendingDeleteUri = uri
                    pendingDeleteNeedsRetry = true
                    startIntentSenderForResult(
                        intentSender,
                        DELETE_REQUEST_CODE,
                        null,
                        0,
                        0,
                        0
                    )
                }
                return
            }

            val legacyCount = contentResolver.delete(uri, null, null)
            if (legacyCount > 0 || !mediaStoreItemExists(uri)) {
                result.success(mapOf("status" to "deleted"))
            } else {
                result.error("DELETE_FAILED", "The audio file could not be deleted.", null)
            }
        } catch (error: Throwable) {
            result.error(
                "DELETE_FAILED",
                error.message ?: "The audio file could not be deleted.",
                null
            )
        }
    }

    private fun recoverableActionIntentSender(error: SecurityException): IntentSender? {
        return try {
            val userAction = error.javaClass.getMethod("getUserAction").invoke(error)
            val actionIntent = userAction?.javaClass
                ?.getMethod("getActionIntent")
                ?.invoke(userAction) as? android.app.PendingIntent
            actionIntent?.intentSender
        } catch (_: Throwable) {
            null
        }
    }

    private fun mediaStoreItemExists(uri: Uri): Boolean {
        return try {
            contentResolver.query(
                uri,
                arrayOf(MediaStore.MediaColumns._ID),
                null,
                null,
                null
            )?.use { cursor -> cursor.moveToFirst() } ?: false
        } catch (_: Throwable) {
            true
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == DELETE_REQUEST_CODE) {
            val result = pendingDeleteResult
            val uri = pendingDeleteUri
            val needsRetry = pendingDeleteNeedsRetry
            pendingDeleteResult = null
            pendingDeleteUri = null
            pendingDeleteNeedsRetry = false
            if (result == null || uri == null) return
            if (resultCode != Activity.RESULT_OK) {
                result.success(mapOf("status" to "cancelled"))
                return
            }
            galleryExecutor.execute {
                val deleted = try {
                    if (needsRetry) {
                        val count = runCatching {
                            contentResolver.delete(uri, null, null)
                        }.getOrDefault(0)
                        count > 0 || !mediaStoreItemExists(uri)
                    } else {
                        if (!mediaStoreItemExists(uri)) {
                            true
                        } else {
                            val count = runCatching {
                                contentResolver.delete(uri, null, null)
                            }.getOrDefault(0)
                            count > 0 || !mediaStoreItemExists(uri)
                        }
                    }
                } catch (_: Throwable) {
                    false
                }
                mainHandler.post {
                    runCatching {
                        if (deleted) {
                            result.success(mapOf("status" to "deleted"))
                        } else {
                            result.error(
                                "DELETE_FAILED",
                                "The audio file could not be deleted.",
                                null
                            )
                        }
                    }
                }
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun handleSaveMediaToGallery(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val filePath = args?.get("filePath") as? String
        val mimeType = args?.get("mimeType") as? String
        val isVideo = args?.get("isVideo") as? Boolean ?: false
        val rawName = args?.get("displayName") as? String
        if (filePath.isNullOrBlank()) {
            Log.e(TAG, "saveMediaToGallery failed at validate: missing filePath")
            result.error("INVALID_ARGS", "Missing media file path.", null)
            return
        }
        val sourceFile = File(filePath)
        if (!sourceFile.exists() || sourceFile.length() <= 0L) {
            Log.e(TAG, "saveMediaToGallery failed at validate: source file missing or empty")
            result.error("INVALID_FILE", "The exported media file is missing or empty.", null)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q && !hasLegacyWritePermission()) {
            Log.w(TAG, "saveMediaToGallery requires legacy storage permission")
            result.error(
                "PERMISSION_REQUIRED",
                "Storage permission is required to save to Gallery.",
                null
            )
            return
        }
        val resolvedMime = mimeType?.takeIf { it.isNotBlank() }
            ?: if (isVideo) "video/mp4" else "image/png"
        val fallbackName = if (isVideo) "spotyfa_story.mp4" else "spotyfa_story.png"
        val safeName = (rawName ?: fallbackName)
            .replace('/', '_')
            .replace('\\', '_')
            .ifBlank { fallbackName }
        val sourceLength = sourceFile.length()

        try {
            galleryExecutor.execute {
                var insertedUri: Uri? = null
                var stage = "prepare"
                try {
                    val resolver = applicationContext.contentResolver
                    val collection = if (isVideo) {
                        MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                    } else {
                        MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                    }
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, safeName)
                        put(MediaStore.MediaColumns.MIME_TYPE, resolvedMime)
                    }
                    var legacyTargetPath: String? = null
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        val relativePath = if (isVideo) {
                            "${Environment.DIRECTORY_MOVIES}/SpotyFa"
                        } else {
                            "${Environment.DIRECTORY_PICTURES}/SpotyFa"
                        }
                        values.put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                        values.put(MediaStore.MediaColumns.IS_PENDING, 1)
                    } else {
                        val baseDir = if (isVideo) {
                            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES)
                        } else {
                            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
                        }
                        val targetDir = File(baseDir, "SpotyFa")
                        if (!targetDir.exists() && !targetDir.mkdirs()) {
                            throw MediaOperationException(
                                "GALLERY_DIRECTORY_FAILED",
                                "Could not create the Gallery directory."
                            )
                        }
                        val targetFile = File(targetDir, safeName)
                        legacyTargetPath = targetFile.absolutePath
                        values.put(MediaStore.MediaColumns.DATA, legacyTargetPath)
                    }

                    stage = "insert"
                    val uri = resolver.insert(collection, values)
                        ?: throw MediaOperationException(
                            "GALLERY_INSERT_FAILED",
                            "Could not create a Gallery entry."
                        )
                    insertedUri = uri

                    stage = "write"
                    val output = resolver.openOutputStream(uri)
                        ?: throw MediaOperationException(
                            "GALLERY_WRITE_FAILED",
                            "Could not open Gallery output stream."
                        )
                    output.use { stream ->
                        FileInputStream(sourceFile).use { input ->
                            input.copyTo(stream)
                        }
                        stream.flush()
                    }
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                        val savedPath = legacyTargetPath
                        val savedFile = savedPath?.let { File(it) }
                        if (savedFile == null || !savedFile.exists() || savedFile.length() != sourceLength) {
                            throw MediaOperationException(
                                "GALLERY_COMMIT_FAILED",
                                "The media file was not written completely."
                            )
                        }
                    }

                    stage = "commit"
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        val completed = ContentValues().apply {
                            put(MediaStore.MediaColumns.IS_PENDING, 0)
                        }
                        val updated = resolver.update(uri, completed, null, null)
                        if (updated <= 0) {
                            throw MediaOperationException(
                                "GALLERY_COMMIT_FAILED",
                                "Could not finalize the Gallery entry."
                            )
                        }
                    } else {
                        val savedPath = legacyTargetPath
                        if (savedPath != null) {
                            MediaScannerConnection.scanFile(
                                applicationContext,
                                arrayOf(savedPath),
                                arrayOf(resolvedMime),
                                null
                            )
                        }
                    }

                    Log.i(TAG, "saveMediaToGallery completed (video=$isVideo, mime=$resolvedMime)")
                    mainHandler.post {
                        runCatching {
                            result.success(
                                mapOf(
                                    "status" to "saved",
                                    "uri" to uri.toString(),
                                    "displayName" to safeName
                                )
                            )
                        }
                    }
                } catch (error: Throwable) {
                    val failedUri = insertedUri
                    if (failedUri != null) {
                        runCatching {
                            applicationContext.contentResolver.delete(failedUri, null, null)
                        }
                    }
                    val errorCode = when (error) {
                        is MediaOperationException -> error.code
                        else -> when (stage) {
                            "insert" -> "GALLERY_INSERT_FAILED"
                            "write" -> "GALLERY_WRITE_FAILED"
                            "commit" -> "GALLERY_COMMIT_FAILED"
                            else -> "SAVE_FAILED"
                        }
                    }
                    val message = error.message ?: "Could not save file to Gallery."
                    Log.e(
                        TAG,
                        "saveMediaToGallery failed at stage=$stage (video=$isVideo, mime=$resolvedMime): $errorCode",
                        error
                    )
                    mainHandler.post {
                        runCatching {
                            result.error(errorCode, message, null)
                        }
                    }
                }
            }
        } catch (error: Throwable) {
            Log.e(TAG, "saveMediaToGallery failed to schedule task", error)
            result.error("SAVE_FAILED", "Could not start Gallery save.", null)
        }
    }

    private fun handleResolveAudioFileForTransfer(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val rawUri = args?.get("uri") as? String
        val rawName = args?.get("displayName") as? String
        if (rawUri.isNullOrBlank()) {
            result.error("INVALID_ARGS", "Missing audio file URI.", null)
            return
        }
        val uri = try {
            Uri.parse(rawUri)
        } catch (_: Throwable) {
            result.error("INVALID_ARGS", "Invalid audio file URI.", null)
            return
        }
        if (!uri.scheme.equals("content", ignoreCase = true)) {
            result.error("UNSUPPORTED_URI", "Only content URIs require resolution.", null)
            return
        }

        val safeName = (rawName ?: "audio")
            .replace(Regex("[^A-Za-z0-9._-]"), "_")
            .trim('.', '_')
            .ifBlank { "audio" }
        val hash = Integer.toHexString(uri.toString().hashCode())
        val fileName = if (safeName.contains('.')) "${hash}_$safeName" else "${hash}_$safeName.mp3"

        try {
            transferExecutor.execute {
                try {
                    val cacheDir = File(applicationContext.cacheDir, "spotyfa_transfer")
                    if (!cacheDir.exists() && !cacheDir.mkdirs()) {
                        throw MediaOperationException(
                            "CACHE_FAILED",
                            "Could not create transfer cache directory."
                        )
                    }
                    val target = File(cacheDir, fileName)
                    if (!target.exists() || target.length() <= 0L) {
                        val part = File(cacheDir, "$fileName.part")
                        val input = applicationContext.contentResolver.openInputStream(uri)
                            ?: throw MediaOperationException(
                                "FILE_NOT_FOUND",
                                "Could not open audio file for transfer."
                            )
                        input.use { source ->
                            part.outputStream().use { destination ->
                                source.copyTo(destination, 64 * 1024)
                                destination.flush()
                            }
                        }
                        if (part.length() <= 0L) {
                            part.delete()
                            throw MediaOperationException(
                                "COPY_FAILED",
                                "Audio file copy was empty."
                            )
                        }
                        if (target.exists()) target.delete()
                        if (!part.renameTo(target)) {
                            part.delete()
                            throw MediaOperationException(
                                "COPY_FAILED",
                                "Could not finalize transfer cache file."
                            )
                        }
                    }
                    mainHandler.post {
                        runCatching {
                            result.success(target.absolutePath)
                        }
                    }
                } catch (error: Throwable) {
                    Log.e(TAG, "resolveAudioFileForTransfer failed", error)
                    val code = (error as? MediaOperationException)?.code ?: "COPY_FAILED"
                    val message = error.message ?: "Could not read audio file for transfer."
                    mainHandler.post {
                        runCatching {
                            result.error(code, message, null)
                        }
                    }
                }
            }
        } catch (_: Throwable) {
            result.error("COPY_FAILED", "Could not start transfer file resolution.", null)
        }
    }

    private fun hasLegacyWritePermission(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            return checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED
        }
        return true
    }

    private fun parseStoryTimelineMetrics(raw: Any?): StoryTimelineMetrics? {
        val map = raw as? Map<*, *> ?: return null
        val left = (map["left"] as? Number)?.toFloat() ?: return null
        val top = (map["top"] as? Number)?.toFloat() ?: return null
        val width = (map["width"] as? Number)?.toFloat() ?: return null
        val height = (map["height"] as? Number)?.toFloat() ?: return null
        val barHeight = (map["barHeight"] as? Number)?.toFloat() ?: return null
        val gap = (map["gap"] as? Number)?.toFloat() ?: return null
        val fontSize = (map["fontSize"] as? Number)?.toFloat() ?: return null
        if (
            !left.isFinite() || !top.isFinite() ||
            !width.isFinite() || !height.isFinite() ||
            !barHeight.isFinite() || !gap.isFinite() || !fontSize.isFinite() ||
            width <= 0f || height <= 0f || barHeight <= 0f || fontSize <= 0f
        ) {
            return null
        }
        return StoryTimelineMetrics(
            left = left,
            top = top,
            width = width,
            height = height,
            barHeight = barHeight,
            gap = gap,
            fontSize = fontSize,
        )
    }

    private fun handleExportStoryVideo(
        channel: MethodChannel,
        call: MethodCall,
        result: MethodChannel.Result
    ) {
        if (activeVideoCancel != null) {
            result.error("BUSY", "A story video export is already running.", null)
            return
        }
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            result.error("INVALID_ARGS", "Missing story video export arguments.", null)
            return
        }
        val audioUri = args["audioUri"] as? String
        val imagePath = args["imagePath"] as? String
        val outputPath = args["outputPath"] as? String
        if (audioUri.isNullOrBlank() || imagePath.isNullOrBlank() || outputPath.isNullOrBlank()) {
            result.error("INVALID_ARGS", "Incomplete story video export arguments.", null)
            return
        }
        val startMs = (args["startMs"] as? Number)?.toLong() ?: -1L
        val durationMs = (args["durationMs"] as? Number)?.toLong() ?: -1L
        val width = (args["width"] as? Number)?.toInt() ?: 720
        val height = (args["height"] as? Number)?.toInt() ?: 1280
        val fps = (args["fps"] as? Number)?.toInt() ?: 24
        val accentRgb = ((args["accentColor"] as? Number)?.toInt() ?: 0x2DD4BF) and 0xFFFFFF
        val backgroundColors = (args["backgroundColors"] as? List<*>)
            ?.mapNotNull { (it as? Number)?.toInt()?.and(0xFFFFFF) }
            ?.takeIf { it.size >= 3 }
            ?.take(3)
            ?.toIntArray()
            ?: intArrayOf(0x062825, 0x0D4E47, 0x1A1446)
        val isMinimalLines = args["isMinimalLines"] as? Boolean ?: false
        val isAnimated = args["isAnimated"] as? Boolean ?: true
        val totalDurationMs =
            ((args["totalDurationMs"] as? Number)?.toLong() ?: 0L).coerceAtLeast(0L)
        val timelineMetrics = parseStoryTimelineMetrics(args["timelineMetrics"])
        if (startMs < 0L || durationMs <= 0L || durationMs > 60_000L ||
            width <= 0 || height <= 0 || width % 2 != 0 || height % 2 != 0 ||
            width > 1080 || height > 1920 || fps !in 1..60
        ) {
            result.error("INVALID_ARGS", "Invalid story video export parameters.", null)
            return
        }

        val cancelFlag = AtomicBoolean(false)
        activeVideoCancel = cancelFlag
        val appContext = applicationContext
        val params = StoryVideoParams(
            audioUri = Uri.parse(audioUri),
            imagePath = imagePath,
            outputPath = outputPath,
            startMs = startMs,
            durationMs = durationMs,
            width = width,
            height = height,
            fps = fps,
            accentRgb = accentRgb,
            backgroundColors = backgroundColors,
            isMinimalLines = isMinimalLines,
            isAnimated = isAnimated,
            totalDurationMs = totalDurationMs,
            timelineMetrics = timelineMetrics
        )

        videoExportExecutor.execute {
            var lastProgress = -1.0
            var lastProgressAt = 0L
            val progressCallback: (Double) -> Unit = { rawProgress ->
                val progress = rawProgress.coerceIn(0.0, 1.0)
                val now = System.currentTimeMillis()
                if (progress >= 1.0 || progress - lastProgress >= 0.01 || now - lastProgressAt >= 120L) {
                    lastProgress = progress
                    lastProgressAt = now
                    mainHandler.post {
                        runCatching {
                            channel.invokeMethod(
                                "storyVideoProgress",
                                mapOf("progress" to progress)
                            )
                        }
                    }
                }
            }

            try {
                StoryVideoExporter.export(
                    appContext,
                    params,
                    { cancelFlag.get() },
                    progressCallback
                )
                mainHandler.post {
                    if (activeVideoCancel === cancelFlag) {
                        activeVideoCancel = null
                    }
                    if (cancelFlag.get()) {
                        runCatching { File(outputPath).delete() }
                        runCatching {
                            result.success(mapOf("cancelled" to true))
                        }
                    } else {
                        Log.i(TAG, "exportStoryVideo completed")
                        runCatching {
                            result.success(mapOf("cancelled" to false, "path" to outputPath))
                        }
                    }
                }
            } catch (_: StoryVideoCancelledException) {
                Log.d(TAG, "exportStoryVideo cancelled by user")
                runCatching { File(outputPath).delete() }
                mainHandler.post {
                    if (activeVideoCancel === cancelFlag) {
                        activeVideoCancel = null
                    }
                    runCatching {
                        result.success(mapOf("cancelled" to true))
                    }
                }
            } catch (error: Throwable) {
                Log.e(TAG, "exportStoryVideo failed", error)
                runCatching { File(outputPath).delete() }
                val message = error.message ?: "Story video export failed."
                mainHandler.post {
                    if (activeVideoCancel === cancelFlag) {
                        activeVideoCancel = null
                    }
                    runCatching {
                        result.error("EXPORT_FAILED", message, null)
                    }
                }
            }
        }
    }

    override fun onDestroy() {
        activeVideoCancel?.set(true)
        videoExportExecutor.shutdownNow()
        galleryExecutor.shutdownNow()
        transferExecutor.shutdownNow()
        val pending = pendingDeleteResult
        pendingDeleteResult = null
        pendingDeleteUri = null
        runCatching {
            pending?.error("ACTIVITY_DESTROYED", "The activity was closed during deletion.", null)
        }
        super.onDestroy()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = CHANNEL_DESCRIPTION
                // Media playback notification channels should not show badge or make sound
                setShowBadge(false)
                enableLights(false)
                enableVibration(false)
                setSound(null, null)
            }
            
            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.createNotificationChannel(channel)
        }
    }
}
