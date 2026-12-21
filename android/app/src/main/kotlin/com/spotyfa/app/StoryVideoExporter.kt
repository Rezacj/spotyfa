package com.spotyfa.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.net.Uri
import android.os.Build
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.roundToLong
import kotlin.math.sin

internal class StoryVideoCancelledException : Exception("Story video export cancelled")

internal data class StoryTimelineMetrics(
    val left: Float,
    val top: Float,
    val width: Float,
    val height: Float,
    val barHeight: Float,
    val gap: Float,
    val fontSize: Float,
)

internal data class StoryVideoParams(
    val audioUri: Uri,
    val imagePath: String,
    val outputPath: String,
    val startMs: Long,
    val durationMs: Long,
    val width: Int,
    val height: Int,
    val fps: Int,
    val accentRgb: Int,
    val backgroundColors: IntArray,
    val isMinimalLines: Boolean,
    val isAnimated: Boolean,
    val totalDurationMs: Long,
    val timelineMetrics: StoryTimelineMetrics?,
)

private data class PcmData(
    val data: ByteArray,
    val sampleRate: Int,
    val channels: Int,
)

private data class EncodedChunk(
    val data: ByteArray,
    val presentationTimeUs: Long,
    val flags: Int,
)

private data class EncodedTrack(
    val format: MediaFormat,
    val chunks: List<EncodedChunk>,
)

private data class TimedChunk(
    val trackIndex: Int,
    val chunk: EncodedChunk,
)

private data class AvcEncoderChoice(
    val codecName: String?,
    val colorFormat: Int,
)

private class YuvScratch {
    var frameBuffer: ByteArray = ByteArray(0)
    var yRow: ByteArray = ByteArray(0)
    var uRow: ByteArray = ByteArray(0)
    var vRow: ByteArray = ByteArray(0)
}

internal object StoryVideoExporter {
    private const val MAX_DURATION_MS = 60_000L
    private const val AUDIO_BIT_RATE = 128_000
    private const val VIDEO_BIT_RATE = 3_000_000
    private const val MAX_IDLE_LOOPS = 3000

    @Throws(Exception::class)
    fun export(
        context: Context,
        params: StoryVideoParams,
        isCancelled: () -> Boolean,
        onProgress: (Double) -> Unit,
    ) {
        validateParams(params)
        val outputFile = File(params.outputPath)
        outputFile.parentFile?.mkdirs()
        if (outputFile.exists()) {
            outputFile.delete()
        }

        try {
            checkCancelled(isCancelled)
            if (!File(params.imagePath).exists()) {
                throw IllegalStateException("Story preview image is missing.")
            }
            onProgress(0.01)

            val pcm = decodeAudioPcm(context, params, isCancelled)
            onProgress(0.05)

            val encodedAudio = encodeAudioAac(pcm, isCancelled) { fraction ->
                onProgress(0.05 + fraction * 0.25)
            }
            checkCancelled(isCancelled)
            onProgress(0.30)

            val encodedVideo = encodeVideo(params, isCancelled) { fraction ->
                onProgress(0.30 + fraction * 0.68)
            }
            checkCancelled(isCancelled)
            onProgress(0.98)

            muxTracks(encodedAudio, encodedVideo, params.outputPath, isCancelled)
            checkCancelled(isCancelled)
            onProgress(1.0)
        } catch (error: Throwable) {
            try {
                if (outputFile.exists()) {
                    outputFile.delete()
                }
            } catch (_: Throwable) {
                // Best-effort cleanup only.
            }
            throw error
        }
    }

    private fun validateParams(params: StoryVideoParams) {
        if (params.durationMs <= 0L || params.durationMs > MAX_DURATION_MS) {
            throw IllegalArgumentException("Invalid story video duration.")
        }
        if (params.startMs < 0L) {
            throw IllegalArgumentException("Invalid story video start position.")
        }
        if (params.width <= 0 || params.height <= 0 ||
            params.width % 2 != 0 || params.height % 2 != 0 ||
            params.width > 1080 || params.height > 1920
        ) {
            throw IllegalArgumentException("Invalid story video resolution.")
        }
        if (params.fps !in 1..60) {
            throw IllegalArgumentException("Invalid story video frame rate.")
        }
    }

    private fun checkCancelled(isCancelled: () -> Boolean) {
        if (isCancelled()) {
            throw StoryVideoCancelledException()
        }
    }

    private fun decodeAudioPcm(
        context: Context,
        params: StoryVideoParams,
        isCancelled: () -> Boolean,
    ): PcmData {
        var extractorToRelease: MediaExtractor? = null
        var decoderToRelease: MediaCodec? = null
        try {
            val uri = params.audioUri
            val extractor = MediaExtractor().also { extractorToRelease = it }
            when (uri.scheme?.lowercase()) {
                "content", "file" -> {
                    extractor.setDataSource(context, uri, null)
                }
                null -> extractor.setDataSource(uri.toString())
                else -> throw IllegalArgumentException("Unsupported audio source.")
            }

            var audioTrackIndex = -1
            var inputFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME)
                if (mime != null && mime.startsWith("audio/")) {
                    audioTrackIndex = i
                    inputFormat = format
                    break
                }
            }
            val selectedFormat = inputFormat
            if (audioTrackIndex < 0 || selectedFormat == null) {
                throw IllegalStateException("No audio track found in this song.")
            }

            extractor.selectTrack(audioTrackIndex)
            extractor.seekTo(
                params.startMs * 1000L,
                MediaExtractor.SEEK_TO_PREVIOUS_SYNC,
            )

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                try {
                    selectedFormat.setInteger(
                        MediaFormat.KEY_PCM_ENCODING,
                        AudioFormat.ENCODING_PCM_16BIT,
                    )
                } catch (_: Throwable) {
                    // If the decoder rejects the hint, its actual output format
                    // is still detected below.
                }
            }

            val mime = selectedFormat.getString(MediaFormat.KEY_MIME)
                ?: throw IllegalStateException("Audio MIME type is missing.")
            val decoder = MediaCodec.createDecoderByType(mime).also {
                decoderToRelease = it
            }
            decoder.configure(selectedFormat, null, null, 0)
            decoder.start()
            val activeExtractor = extractor
            val activeDecoder = decoder

            var sampleRate = selectedFormat.optInt(MediaFormat.KEY_SAMPLE_RATE, 44100)
            var channelCount = selectedFormat.optInt(MediaFormat.KEY_CHANNEL_COUNT, 2)
            var pcmEncoding = AudioFormat.ENCODING_PCM_16BIT

            val clipStartUs = params.startMs * 1000L
            val clipEndUs = (params.startMs + params.durationMs) * 1000L
            val stopFeedUs = clipEndUs + 250_000L
            val pcmOut = ByteArrayOutputStream()
            val bufferInfo = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var idleLoops = 0

            while (!outputDone) {
                checkCancelled(isCancelled)
                var progressed = false

                if (!inputDone) {
                    val inputIndex = activeDecoder.dequeueInputBuffer(10_000L)
                    if (inputIndex >= 0) {
                        progressed = true
                        val inputBuffer = activeDecoder.getInputBuffer(inputIndex)
                            ?: throw IllegalStateException("Audio decoder input buffer unavailable.")
                        val sampleSize = activeExtractor.readSampleData(inputBuffer, 0)
                        if (sampleSize < 0) {
                            activeDecoder.queueInputBuffer(
                                inputIndex,
                                0,
                                0,
                                0L,
                                MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                            )
                            inputDone = true
                        } else {
                            val sampleTimeUs = activeExtractor.sampleTime
                            if (sampleTimeUs > stopFeedUs) {
                                activeDecoder.queueInputBuffer(
                                    inputIndex,
                                    0,
                                    0,
                                    0L,
                                    MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                                )
                                inputDone = true
                            } else {
                                activeDecoder.queueInputBuffer(
                                    inputIndex,
                                    0,
                                    sampleSize,
                                    sampleTimeUs,
                                    0,
                                )
                                activeExtractor.advance()
                            }
                        }
                    }
                }

                val outputIndex = activeDecoder.dequeueOutputBuffer(
                    bufferInfo,
                    if (inputDone) 20_000L else 5_000L,
                )
                when {
                    outputIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        progressed = true
                        val outputFormat = activeDecoder.outputFormat
                        sampleRate = outputFormat.optInt(
                            MediaFormat.KEY_SAMPLE_RATE,
                            sampleRate,
                        )
                        channelCount = outputFormat.optInt(
                            MediaFormat.KEY_CHANNEL_COUNT,
                            channelCount,
                        )
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                            pcmEncoding = outputFormat.optInt(
                                MediaFormat.KEY_PCM_ENCODING,
                                pcmEncoding,
                            )
                        }
                    }
                    outputIndex >= 0 -> {
                        progressed = true
                        val outputBuffer = activeDecoder.getOutputBuffer(outputIndex)
                        if (outputBuffer != null && bufferInfo.size > 0) {
                            appendTrimmedPcm(
                                pcmOut,
                                outputBuffer,
                                bufferInfo,
                                sampleRate,
                                channelCount,
                                pcmEncoding,
                                clipStartUs,
                                clipEndUs,
                            )
                        }
                        activeDecoder.releaseOutputBuffer(outputIndex, false)
                        if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            outputDone = true
                        }
                    }
                }

                if (!progressed) {
                    idleLoops++
                    if (idleLoops > MAX_IDLE_LOOPS) {
                        throw IllegalStateException("Audio decoding stalled.")
                    }
                } else {
                    idleLoops = 0
                }
            }

            val finalChannels = if (channelCount == 1) 1 else 2
            val targetFrames = params.durationMs * sampleRate / 1000L
            val targetBytesLong = targetFrames * finalChannels * 2L
            if (targetBytesLong <= 0L || targetBytesLong > Int.MAX_VALUE) {
                throw IllegalStateException("Decoded audio size is out of range.")
            }
            val targetBytes = targetBytesLong.toInt()
            val decodedBytes = pcmOut.toByteArray()
            if (decodedBytes.isEmpty()) {
                throw IllegalStateException("No audio was decoded for the selected segment.")
            }

            val finalBytes = when {
                decodedBytes.size == targetBytes -> decodedBytes
                decodedBytes.size > targetBytes -> decodedBytes.copyOf(targetBytes)
                else -> {
                    val padded = ByteArray(targetBytes)
                    System.arraycopy(decodedBytes, 0, padded, 0, decodedBytes.size)
                    padded
                }
            }
            return PcmData(finalBytes, sampleRate, finalChannels)
        } finally {
            decoderToRelease?.let { codec ->
                runCatching { codec.stop() }
                runCatching { codec.release() }
            }
            extractorToRelease?.let { extract ->
                runCatching { extract.release() }
            }
        }
    }

    private fun appendTrimmedPcm(
        pcmOut: ByteArrayOutputStream,
        sourceBuffer: ByteBuffer,
        info: MediaCodec.BufferInfo,
        sampleRate: Int,
        channelCount: Int,
        pcmEncoding: Int,
        clipStartUs: Long,
        clipEndUs: Long,
    ) {
        val bytesPerSample = when (pcmEncoding) {
            AudioFormat.ENCODING_PCM_16BIT -> 2
            AudioFormat.ENCODING_PCM_FLOAT -> 4
            else -> throw IllegalStateException(
                "Unsupported PCM encoding: $pcmEncoding",
            )
        }
        val frameBytes = channelCount * bytesPerSample
        if (frameBytes <= 0 || sampleRate <= 0) return
        val frameCount = info.size / frameBytes
        if (frameCount <= 0) return

        val bufferStartFrame = (
            info.presentationTimeUs.toDouble() * sampleRate / 1_000_000.0
            ).roundToLong()
        val clipStartFrame = (
            clipStartUs.toDouble() * sampleRate / 1_000_000.0
            ).roundToLong()
        val clipEndFrame = (
            clipEndUs.toDouble() * sampleRate / 1_000_000.0
            ).roundToLong()

        val keepStartFrame = max(bufferStartFrame, clipStartFrame)
        val keepEndFrame = min(bufferStartFrame + frameCount, clipEndFrame)
        if (keepEndFrame <= keepStartFrame) return

        val firstLocalFrame = (keepStartFrame - bufferStartFrame).toInt()
        val framesToKeep = (keepEndFrame - keepStartFrame).toInt()
        val outputChannels = if (channelCount == 1) 1 else 2
        val outputFrameBytes = outputChannels * 2
        val chunk = ByteArray(framesToKeep * outputFrameBytes)
        if (pcmEncoding == AudioFormat.ENCODING_PCM_16BIT && channelCount in 1..2) {
            // Common path: 16-bit mono/stereo PCM is already in the output layout,
            // so copy the trimmed byte range in one operation instead of per frame.
            val source = sourceBuffer.duplicate()
            source.position(info.offset + firstLocalFrame * frameBytes)
            source.get(chunk, 0, chunk.size)
            pcmOut.write(chunk)
            return
        }
        val buffer = sourceBuffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)

        for (frame in 0 until framesToKeep) {
            val sourceFrame = firstLocalFrame + frame
            val frameOffset = info.offset + sourceFrame * frameBytes
            if (outputChannels == 1) {
                val mono = if (channelCount == 1) {
                    readPcmSample(buffer, frameOffset, pcmEncoding)
                } else {
                    var sum = 0
                    for (channel in 0 until channelCount) {
                        sum += readPcmSample(
                            buffer,
                            frameOffset + channel * bytesPerSample,
                            pcmEncoding,
                        )
                    }
                    sum / channelCount
                }
                writePcm16(chunk, frame * outputFrameBytes, mono)
            } else {
                var left: Int
                var right: Int
                if (channelCount <= 2) {
                    left = readPcmSample(buffer, frameOffset, pcmEncoding)
                    right = if (channelCount == 2) {
                        readPcmSample(
                            buffer,
                            frameOffset + bytesPerSample,
                            pcmEncoding,
                        )
                    } else {
                        left
                    }
                } else {
                    var sumLeft = 0
                    var sumRight = 0
                    var countLeft = 0
                    var countRight = 0
                    for (channel in 0 until channelCount) {
                        val value = readPcmSample(
                            buffer,
                            frameOffset + channel * bytesPerSample,
                            pcmEncoding,
                        )
                        if (channel % 2 == 0) {
                            sumLeft += value
                            countLeft++
                        } else {
                            sumRight += value
                            countRight++
                        }
                    }
                    left = if (countLeft > 0) sumLeft / countLeft else 0
                    right = if (countRight > 0) sumRight / countRight else left
                }
                left = left.coerceIn(-32768, 32767)
                right = right.coerceIn(-32768, 32767)
                writePcm16(chunk, frame * outputFrameBytes, left)
                writePcm16(chunk, frame * outputFrameBytes + 2, right)
            }
        }
        pcmOut.write(chunk)
    }

    private fun readPcmSample(
        buffer: ByteBuffer,
        offset: Int,
        pcmEncoding: Int,
    ): Int {
        return when (pcmEncoding) {
            AudioFormat.ENCODING_PCM_16BIT -> buffer.getShort(offset).toInt()
            AudioFormat.ENCODING_PCM_FLOAT -> {
                val value = buffer.getFloat(offset)
                (value * 32767.0f).roundToInt().coerceIn(-32768, 32767)
            }
            else -> throw IllegalStateException("Unsupported PCM encoding: $pcmEncoding")
        }
    }

    private fun writePcm16(target: ByteArray, offset: Int, value: Int) {
        target[offset] = (value and 0xFF).toByte()
        target[offset + 1] = ((value shr 8) and 0xFF).toByte()
    }

    private fun encodeAudioAac(
        pcm: PcmData,
        isCancelled: () -> Boolean,
        onProgress: (Double) -> Unit,
    ): EncodedTrack {
        val frameBytes = pcm.channels * 2
        val totalFrames = pcm.data.size / frameBytes
        if (totalFrames <= 0) {
            throw IllegalStateException("Decoded audio is empty.")
        }

        val format = MediaFormat.createAudioFormat(
            MediaFormat.MIMETYPE_AUDIO_AAC,
            pcm.sampleRate,
            pcm.channels,
        ).apply {
            setInteger(
                MediaFormat.KEY_AAC_PROFILE,
                MediaCodecInfo.CodecProfileLevel.AACObjectLC,
            )
            setInteger(MediaFormat.KEY_BIT_RATE, AUDIO_BIT_RATE)
            setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
        }

        var encoderToRelease: MediaCodec? = null
        try {
            val encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC).also {
                encoderToRelease = it
            }
            encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            encoder.start()

            val chunks = mutableListOf<EncodedChunk>()
            val info = MediaCodec.BufferInfo()
            var outputFormat: MediaFormat? = null
            var framesFed = 0L
            var inputDone = false
            var outputDone = false
            var idleLoops = 0
            var lastPts = Long.MIN_VALUE
            val inputChunkFrames = 1024

            while (!outputDone) {
                checkCancelled(isCancelled)
                var progressed = false

                if (!inputDone) {
                    val inputIndex = encoder.dequeueInputBuffer(10_000L)
                    if (inputIndex >= 0) {
                        progressed = true
                        val inputBuffer = encoder.getInputBuffer(inputIndex)
                            ?: throw IllegalStateException("Audio encoder input buffer unavailable.")
                        inputBuffer.clear()
                        if (framesFed >= totalFrames) {
                            encoder.queueInputBuffer(
                                inputIndex,
                                0,
                                0,
                                framesFed * 1_000_000L / pcm.sampleRate,
                                MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                            )
                            inputDone = true
                        } else {
                            val framesToSend = min(
                                inputChunkFrames.toLong(),
                                totalFrames - framesFed,
                            ).toInt()
                            val byteCount = framesToSend * frameBytes
                            val sourceOffset = (framesFed * frameBytes).toInt()
                            inputBuffer.put(pcm.data, sourceOffset, byteCount)
                            val ptsUs = framesFed * 1_000_000L / pcm.sampleRate
                            encoder.queueInputBuffer(
                                inputIndex,
                                0,
                                byteCount,
                                ptsUs,
                                0,
                            )
                            framesFed += framesToSend
                            onProgress(framesFed.toDouble() / totalFrames)
                        }
                    }
                }

                val outputIndex = encoder.dequeueOutputBuffer(info, 5_000L)
                when {
                    outputIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        progressed = true
                        outputFormat = encoder.outputFormat
                    }
                    outputIndex >= 0 -> {
                        progressed = true
                        if (outputFormat == null) {
                            outputFormat = encoder.outputFormat
                        }
                        if ((info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 &&
                            info.size > 0
                        ) {
                            val outputBuffer = encoder.getOutputBuffer(outputIndex)
                                ?: throw IllegalStateException(
                                    "Audio encoder output buffer unavailable.",
                                )
                            val data = ByteArray(info.size)
                            outputBuffer.position(info.offset)
                            outputBuffer.get(data, 0, info.size)
                            // Preserve the encoder's original timeline. Some
                            // AAC encoders emit negative priming timestamps that
                            // are shifted back to zero when muxing.
                            var ptsUs = info.presentationTimeUs
                            if (ptsUs <= lastPts) {
                                ptsUs = lastPts + 1
                            }
                            lastPts = ptsUs
                            chunks.add(EncodedChunk(data, ptsUs, 0))
                        }
                        encoder.releaseOutputBuffer(outputIndex, false)
                        if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            outputDone = true
                        }
                    }
                }

                if (!progressed) {
                    idleLoops++
                    if (idleLoops > MAX_IDLE_LOOPS) {
                        throw IllegalStateException("Audio encoding stalled.")
                    }
                } else {
                    idleLoops = 0
                }
            }

            val finalFormat = outputFormat
                ?: throw IllegalStateException("Audio encoder did not return a format.")
            if (chunks.isEmpty()) {
                throw IllegalStateException("Audio encoder produced no samples.")
            }
            return EncodedTrack(finalFormat, chunks)
        } finally {
            encoderToRelease?.let { codec ->
                runCatching { codec.stop() }
                runCatching { codec.release() }
            }
        }
    }

    private fun encodeVideo(
        params: StoryVideoParams,
        isCancelled: () -> Boolean,
        onProgress: (Double) -> Unit,
    ): EncodedTrack {
        val decoded = BitmapFactory.decodeFile(
            params.imagePath,
            BitmapFactory.Options().apply {
                inPreferredConfig = Bitmap.Config.ARGB_8888
                inScaled = false
            },
        ) ?: throw IllegalStateException("Could not decode the story preview image.")
        var sourceBitmapForCleanup: Bitmap? = null
        var frameBitmapForCleanup: Bitmap? = null
        var glow1ForCleanup: Bitmap? = null
        var glow2ForCleanup: Bitmap? = null
        var glow3ForCleanup: Bitmap? = null
        var encoderToRelease: MediaCodec? = null
        try {
            val sourceBitmap = if (
                decoded.width == params.width && decoded.height == params.height
            ) {
                decoded
            } else {
                val scaled = Bitmap.createScaledBitmap(
                    decoded,
                    params.width,
                    params.height,
                    true,
                )
                if (scaled !== decoded) {
                    decoded.recycle()
                }
                scaled
            }
            sourceBitmapForCleanup = sourceBitmap
            val frameBitmap = Bitmap.createBitmap(
                params.width,
                params.height,
                Bitmap.Config.ARGB_8888,
            )
            frameBitmapForCleanup = frameBitmap

            val rawColors = intArrayOf(
                params.backgroundColors.getOrElse(0) { 0x062825 } and 0xFFFFFF,
                params.backgroundColors.getOrElse(1) { 0x0D4E47 } and 0xFFFFFF,
                params.backgroundColors.getOrElse(2) { 0x1A1446 } and 0xFFFFFF,
            )
            val palette = intArrayOf(
                opaqueColor(rawColors[0]),
                opaqueColor(rawColors[1]),
                opaqueColor(rawColors[2]),
            )
            val accentRgb = params.accentRgb and 0xFFFFFF
            val secondaryRgb = lerpRgb(rawColors[1], accentRgb, 0.35)
            val tertiaryRgb = lerpRgb(rawColors[2], accentRgb, 0.55)
            val minimal = params.isMinimalLines
            // Pre-render the three soft radial orb glows once. Drawing these
            // sprites per frame mirrors the Flutter backdrop painter while
            // avoiding large radial shader evaluation on every video frame.
            val glow1Sprite = createGlowSprite(
                rgb = accentRgb,
                centerAlpha = alphaByte(if (minimal) 0.16 else 0.62),
                midAlpha = alphaByte(if (minimal) 0.06 else 0.24),
                midStop = 0.45f,
            )
            glow1ForCleanup = glow1Sprite
            val glow2Sprite = createGlowSprite(
                rgb = secondaryRgb,
                centerAlpha = alphaByte(if (minimal) 0.14 else 0.62),
                midAlpha = alphaByte(if (minimal) 0.05 else 0.22),
                midStop = 0.48f,
            )
            glow2ForCleanup = glow2Sprite
            val glow3Sprite = createGlowSprite(
                rgb = tertiaryRgb,
                centerAlpha = alphaByte(if (minimal) 0.12 else 0.46),
                midAlpha = alphaByte(if (minimal) 0.04 else 0.16),
                midStop = 0.50f,
            )
            glow3ForCleanup = glow3Sprite

            val encoderChoice = selectAvcEncoder()
            val colorFormat = encoderChoice.colorFormat
            val format = MediaFormat.createVideoFormat(
                MediaFormat.MIMETYPE_VIDEO_AVC,
                params.width,
                params.height,
            ).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, colorFormat)
                setInteger(MediaFormat.KEY_BIT_RATE, VIDEO_BIT_RATE)
                setInteger(MediaFormat.KEY_FRAME_RATE, params.fps)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            }

            val encoder = createAvcEncoder(encoderChoice).also {
                encoderToRelease = it
            }
            encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            encoder.start()

            val canvas = Canvas(frameBitmap)
            val pixels = IntArray(params.width * params.height)
            val bitmapPaint = Paint(Paint.FILTER_BITMAP_FLAG)
            val drawRect = RectF()
            val yuvScratch = YuvScratch()
            val basePaint = Paint(Paint.ANTI_ALIAS_FLAG)
            val shapePaint = Paint(Paint.ANTI_ALIAS_FLAG)
            val particlePaint = Paint(Paint.ANTI_ALIAS_FLAG)
            val linePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = params.width / 340f
                color = Color.argb(alphaByte(0.05), 255, 255, 255)
            }
            val vignettePaint = Paint().apply {
                shader = LinearGradient(
                    params.width / 2f,
                    0f,
                    params.width / 2f,
                    params.height.toFloat(),
                    intArrayOf(
                        Color.argb(alphaByte(0.28), 0, 0, 0),
                        Color.TRANSPARENT,
                        Color.argb(alphaByte(0.42), 0, 0, 0),
                    ),
                    floatArrayOf(0f, 0.5f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(alphaByte(0.82), 255, 255, 255)
                textAlign = Paint.Align.CENTER
                typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            }
            val totalFrames = max(
                1,
                ((params.durationMs * params.fps + 999L) / 1000L).toInt(),
            )
            val chunks = mutableListOf<EncodedChunk>()
            val info = MediaCodec.BufferInfo()
            var outputFormat: MediaFormat? = null
            var framesSubmitted = 0
            var inputDone = false
            var outputDone = false
            var idleLoops = 0
            var lastPts = Long.MIN_VALUE
            val frameInputBytes = params.width * params.height * 3 / 2

            while (!outputDone) {
                checkCancelled(isCancelled)
                var progressed = false

                if (!inputDone) {
                    val inputIndex = encoder.dequeueInputBuffer(10_000L)
                    if (inputIndex >= 0) {
                        progressed = true
                        if (framesSubmitted >= totalFrames) {
                            encoder.queueInputBuffer(
                                inputIndex,
                                0,
                                0,
                                framesSubmitted * 1_000_000L / params.fps,
                                MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                            )
                            inputDone = true
                        } else {
                            val frameIndex = framesSubmitted
                            renderVideoFrame(
                                canvas = canvas,
                                params = params,
                                foreground = sourceBitmap,
                                glow1 = glow1Sprite,
                                glow2 = glow2Sprite,
                                glow3 = glow3Sprite,
                                frameIndex = frameIndex,
                                fps = params.fps,
                                palette = palette,
                                accentRgb = accentRgb,
                                bitmapPaint = bitmapPaint,
                                drawRect = drawRect,
                                basePaint = basePaint,
                                shapePaint = shapePaint,
                                particlePaint = particlePaint,
                                linePaint = linePaint,
                                vignettePaint = vignettePaint,
                                textPaint = textPaint,
                            )
                            frameBitmap.getPixels(
                                pixels,
                                0,
                                params.width,
                                0,
                                0,
                                params.width,
                                params.height,
                            )
                            fillVideoInput(
                                encoder = encoder,
                                inputIndex = inputIndex,
                                pixels = pixels,
                                width = params.width,
                                height = params.height,
                                colorFormat = colorFormat,
                                scratch = yuvScratch,
                            )
                            val ptsUs = frameIndex * 1_000_000L / params.fps
                            encoder.queueInputBuffer(
                                inputIndex,
                                0,
                                frameInputBytes,
                                ptsUs,
                                0,
                            )
                            framesSubmitted++
                            onProgress(framesSubmitted.toDouble() / totalFrames)
                        }
                    }
                }

                val outputIndex = encoder.dequeueOutputBuffer(info, 5_000L)
                when {
                    outputIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        progressed = true
                        outputFormat = encoder.outputFormat
                    }
                    outputIndex >= 0 -> {
                        progressed = true
                        if (outputFormat == null) {
                            outputFormat = encoder.outputFormat
                        }
                        if ((info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 &&
                            info.size > 0
                        ) {
                            val outputBuffer = encoder.getOutputBuffer(outputIndex)
                                ?: throw IllegalStateException(
                                    "Video encoder output buffer unavailable.",
                                )
                            val data = ByteArray(info.size)
                            outputBuffer.position(info.offset)
                            outputBuffer.get(data, 0, info.size)
                            var ptsUs = info.presentationTimeUs
                            if (ptsUs <= lastPts) {
                                ptsUs = lastPts + 1
                            }
                            lastPts = ptsUs
                            val flags = if (
                                (info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0
                            ) {
                                MediaCodec.BUFFER_FLAG_KEY_FRAME
                            } else {
                                0
                            }
                            chunks.add(EncodedChunk(data, ptsUs, flags))
                        }
                        encoder.releaseOutputBuffer(outputIndex, false)
                        if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            outputDone = true
                        }
                    }
                }

                if (!progressed) {
                    idleLoops++
                    if (idleLoops > MAX_IDLE_LOOPS) {
                        throw IllegalStateException("Video encoding stalled.")
                    }
                } else {
                    idleLoops = 0
                }
            }

            val finalFormat = outputFormat
                ?: throw IllegalStateException("Video encoder did not return a format.")
            if (chunks.isEmpty()) {
                throw IllegalStateException("Video encoder produced no frames.")
            }
            if (chunks.none { (it.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0 }) {
                chunks[0] = chunks[0].copy(flags = MediaCodec.BUFFER_FLAG_KEY_FRAME)
            }
            return EncodedTrack(finalFormat, chunks)
        } finally {
            encoderToRelease?.let { codec ->
                runCatching { codec.stop() }
                runCatching { codec.release() }
            }
            glow1ForCleanup?.recycle()
            glow2ForCleanup?.recycle()
            glow3ForCleanup?.recycle()
            frameBitmapForCleanup?.recycle()
            sourceBitmapForCleanup?.recycle()
        }
    }

    private fun opaqueColor(rgb: Int): Int =
        Color.rgb(Color.red(rgb), Color.green(rgb), Color.blue(rgb))

    private fun withAlpha(rgb: Int, alpha: Int): Int =
        Color.argb(alpha, Color.red(rgb), Color.green(rgb), Color.blue(rgb))

    private fun alphaByte(alpha: Double): Int =
        (alpha * 255.0).roundToInt().coerceIn(0, 255)

    private fun lerpRgb(from: Int, to: Int, amount: Double): Int {
        val red = (Color.red(from) + (Color.red(to) - Color.red(from)) * amount)
            .roundToInt()
            .coerceIn(0, 255)
        val green = (Color.green(from) + (Color.green(to) - Color.green(from)) * amount)
            .roundToInt()
            .coerceIn(0, 255)
        val blue = (Color.blue(from) + (Color.blue(to) - Color.blue(from)) * amount)
            .roundToInt()
            .coerceIn(0, 255)
        return Color.rgb(red, green, blue)
    }

    private fun formatStoryTime(milliseconds: Long): String {
        val safeMs = if (milliseconds <= 0L) 0L else milliseconds
        val totalSeconds = safeMs / 1000L
        val hours = totalSeconds / 3600L
        val minutes = (totalSeconds % 3600L) / 60L
        val seconds = totalSeconds % 60L
        val secondsText = seconds.toString().padStart(2, '0')
        return if (hours > 0L) {
            val minutesText = minutes.toString().padStart(2, '0')
            "$hours:$minutesText:$secondsText"
        } else {
            "$minutes:$secondsText"
        }
    }

    private fun createGlowSprite(
        rgb: Int,
        centerAlpha: Int,
        midAlpha: Int,
        midStop: Float,
    ): Bitmap {
        val red = Color.red(rgb)
        val green = Color.green(rgb)
        val blue = Color.blue(rgb)
        val spriteSize = 256
        val sprite = Bitmap.createBitmap(spriteSize, spriteSize, Bitmap.Config.ARGB_8888)
        val spriteCanvas = Canvas(sprite)
        val radius = spriteSize / 2f
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(
                radius,
                radius,
                radius,
                intArrayOf(
                    Color.argb(centerAlpha, red, green, blue),
                    Color.argb(midAlpha, red, green, blue),
                    Color.argb(0, red, green, blue),
                ),
                floatArrayOf(0f, midStop, 1f),
                Shader.TileMode.CLAMP,
            )
        }
        spriteCanvas.drawCircle(radius, radius, radius, paint)
        return sprite
    }

    private fun renderVideoFrame(
        canvas: Canvas,
        params: StoryVideoParams,
        foreground: Bitmap,
        glow1: Bitmap,
        glow2: Bitmap,
        glow3: Bitmap,
        frameIndex: Int,
        fps: Int,
        palette: IntArray,
        accentRgb: Int,
        bitmapPaint: Paint,
        drawRect: RectF,
        basePaint: Paint,
        shapePaint: Paint,
        particlePaint: Paint,
        linePaint: Paint,
        vignettePaint: Paint,
        textPaint: Paint,
    ) {
        val w = params.width.toFloat()
        val h = params.height.toFloat()
        val frameSeconds = frameIndex.toDouble() / fps.toDouble()
        val timeParam = if (params.isAnimated) frameSeconds / 10.0 else 0.2
        val phase = timeParam * 2.0 * PI
        val pulse = 0.5 + 0.5 * sin(phase * 2.0)

        canvas.drawColor(Color.BLACK)

        // Animated gradient base matching the Flutter _StoryBackdropPainter.
        val drift = 0.25 * sin(phase)
        basePaint.shader = LinearGradient(
            (w * (drift * 0.5)).toFloat(),
            0f,
            (w * (1.0 - drift * 0.5)).toFloat(),
            h,
            palette,
            floatArrayOf(0f, 0.5f, 1f),
            Shader.TileMode.CLAMP,
        )
        canvas.drawRect(0f, 0f, w, h, basePaint)

        // Orb 1 (accent).
        val orb1X = (w * (0.50 + 0.34 * cos(phase))).toFloat()
        val orb1Y = (h * (0.24 + 0.11 * sin(phase))).toFloat()
        val orb1Radius = (w * (0.86 + 0.10 * pulse)).toFloat()
        drawRect.set(
            orb1X - orb1Radius,
            orb1Y - orb1Radius,
            orb1X + orb1Radius,
            orb1Y + orb1Radius,
        )
        canvas.drawBitmap(glow1, null, drawRect, bitmapPaint)

        // Orb 2 (secondary).
        val orb2X = (w * (0.50 + 0.36 * sin(phase + 0.9))).toFloat()
        val orb2Y = (h * (0.58 + 0.16 * cos(phase + 0.4))).toFloat()
        val orb2Radius = (w * (0.78 + 0.12 * (1.0 - pulse))).toFloat()
        drawRect.set(
            orb2X - orb2Radius,
            orb2Y - orb2Radius,
            orb2X + orb2Radius,
            orb2Y + orb2Radius,
        )
        canvas.drawBitmap(glow2, null, drawRect, bitmapPaint)

        // Orb 3 (tertiary).
        val orb3X = (w * (0.50 + 0.28 * cos(phase * 2.0 + 1.4))).toFloat()
        val orb3Y = (h * (0.80 + 0.08 * sin(phase * 2.0))).toFloat()
        val orb3Radius = (w * (0.54 + 0.06 * pulse)).toFloat()
        drawRect.set(
            orb3X - orb3Radius,
            orb3Y - orb3Radius,
            orb3X + orb3Radius,
            orb3Y + orb3Radius,
        )
        canvas.drawBitmap(glow3, null, drawRect, bitmapPaint)

        val patternScale = w / 340f
        if (!params.isMinimalLines) {
            for (i in 0 until 12) {
                val baseX = ((i * 37 + 13) % 100) / 100.0
                val baseY = ((i * 53 + 29) % 100) / 100.0
                val driftProgress =
                    ((phase / (2.0 * PI) + i * 0.11) % 1.0 + 1.0) % 1.0
                val x = (w * (baseX + 0.045 * sin(phase + i * 0.8))).toFloat()
                val rawY = baseY - driftProgress * 0.40
                val normalizedY = ((rawY % 1.0) + 1.0) % 1.0
                val y = (h * normalizedY).toFloat()
                val alpha = 0.14 + 0.20 * ((i % 3) / 2.0)
                particlePaint.color = withAlpha(accentRgb, alphaByte(alpha))
                canvas.drawCircle(
                    x,
                    y,
                    (1.4 + (i % 3) * 0.8).toFloat() * patternScale,
                    particlePaint,
                )
            }
        }

        if (params.isMinimalLines) {
            val lineSpacing = 28f * patternScale
            var x = -h
            while (x < w + h) {
                canvas.drawLine(x, 0f, x - h * 0.35f, h, linePaint)
                x += lineSpacing
            }
        }

        // Static dark vignette over the animated backdrop, matching the
        // Flutter stack order (background -> vignette -> foreground).
        canvas.drawRect(0f, 0f, w, h, vignettePaint)

        // Stationary transparent foreground (logo, artwork, title, artist).
        drawRect.set(0f, 0f, w, h)
        canvas.drawBitmap(foreground, null, drawRect, bitmapPaint)

        // Dynamic timeline and current playback timestamp drawn per frame so
        // they advance with the exported MP4's audio timeline.
        val metrics = params.timelineMetrics
        val totalMs = params.totalDurationMs
        if (metrics != null && totalMs > 0L) {
            val leftPx = metrics.left * w
            val topPx = metrics.top * w
            val widthPx = metrics.width * w
            val barHeightPx = metrics.barHeight * w
            val gapPx = metrics.gap * w
            val fontSizePx = metrics.fontSize * w
            val cornerRadius = barHeightPx / 2f

            shapePaint.style = Paint.Style.FILL
            shapePaint.color = Color.argb(alphaByte(0.22), 255, 255, 255)
            drawRect.set(leftPx, topPx, leftPx + widthPx, topPx + barHeightPx)
            canvas.drawRoundRect(drawRect, cornerRadius, cornerRadius, shapePaint)

            val startFraction = (
                params.startMs.toDouble() / totalMs.toDouble()
            ).coerceIn(0.0, 1.0)
            val endMs = (params.startMs + params.durationMs).coerceAtMost(totalMs)
            val endFraction = (
                endMs.toDouble() / totalMs.toDouble()
            ).coerceIn(0.0, 1.0)
            val rangeLeft = leftPx + widthPx * startFraction.toFloat()
            val rangeRight = leftPx + widthPx * endFraction.toFloat()
            if (rangeRight > rangeLeft) {
                shapePaint.color = opaqueColor(accentRgb)
                drawRect.set(rangeLeft, topPx, rangeRight, topPx + barHeightPx)
                canvas.drawRoundRect(drawRect, cornerRadius, cornerRadius, shapePaint)
            }

            val elapsedMs = (frameIndex.toLong() * 1000L) / fps.toLong()
            val currentMs = (params.startMs + elapsedMs)
                .coerceAtMost(endMs)
                .coerceAtLeast(params.startMs)
            val currentFraction = (
                currentMs.toDouble() / totalMs.toDouble()
            ).coerceIn(0.0, 1.0)
            val playheadWidth = barHeightPx / 2f
            val playheadHeight = barHeightPx * 2f
            val playheadCenterX = leftPx + widthPx * currentFraction.toFloat()
            val maxPlayheadLeft = max(leftPx, leftPx + widthPx - playheadWidth)
            val playheadLeft = (playheadCenterX - playheadWidth / 2f)
                .coerceIn(leftPx, maxPlayheadLeft)
            val trackCenterY = topPx + barHeightPx / 2f
            shapePaint.color = Color.WHITE
            drawRect.set(
                playheadLeft,
                trackCenterY - playheadHeight / 2f,
                playheadLeft + playheadWidth,
                trackCenterY + playheadHeight / 2f,
            )
            canvas.drawRoundRect(
                drawRect,
                playheadWidth / 2f,
                playheadWidth / 2f,
                shapePaint,
            )

            textPaint.textSize = fontSizePx
            val textBaseline = topPx + barHeightPx + gapPx - textPaint.fontMetrics.top
            canvas.drawText(
                formatStoryTime(currentMs),
                leftPx + widthPx / 2f,
                textBaseline,
                textPaint,
            )
        }
    }

    private fun selectAvcEncoder(): AvcEncoderChoice {
        val preferredFormats = intArrayOf(
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible,
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420SemiPlanar,
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420PackedSemiPlanar,
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Planar,
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420PackedPlanar,
        )
        try {
            val codecList = MediaCodecList(MediaCodecList.REGULAR_CODECS)
            for (info in codecList.codecInfos) {
                if (!info.isEncoder) continue
                val supportsAvc = info.supportedTypes.any {
                    it.equals(MediaFormat.MIMETYPE_VIDEO_AVC, ignoreCase = true)
                }
                if (!supportsAvc) continue
                val formats = try {
                    info.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC)
                        .colorFormats
                        .toSet()
                } catch (_: Throwable) {
                    emptySet<Int>()
                }
                if (formats.isEmpty()) continue
                for (format in preferredFormats) {
                    if (formats.contains(format)) {
                        return AvcEncoderChoice(info.name, format)
                    }
                }
            }
        } catch (_: Throwable) {
            // Fall back to the platform default AVC encoder below.
        }
        return AvcEncoderChoice(
            null,
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible,
        )
    }

    private fun createAvcEncoder(choice: AvcEncoderChoice): MediaCodec {
        val codecName = choice.codecName
        if (codecName != null) {
            try {
                return MediaCodec.createByCodecName(codecName)
            } catch (_: Throwable) {
                // Fall through to the platform default encoder.
            }
        }
        return MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
    }

    private fun fillVideoInput(
        encoder: MediaCodec,
        inputIndex: Int,
        pixels: IntArray,
        width: Int,
        height: Int,
        colorFormat: Int,
        scratch: YuvScratch,
    ) {
        when (colorFormat) {
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible -> {
                fillFlexibleYuvInput(
                    encoder = encoder,
                    inputIndex = inputIndex,
                    pixels = pixels,
                    width = width,
                    height = height,
                    scratch = scratch,
                )
            }
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420SemiPlanar -> {
                fillPackedSemiPlanarInput(
                    encoder = encoder,
                    inputIndex = inputIndex,
                    pixels = pixels,
                    width = width,
                    height = height,
                    swapUv = false,
                    scratch = scratch,
                )
            }
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420PackedSemiPlanar -> {
                fillPackedSemiPlanarInput(
                    encoder = encoder,
                    inputIndex = inputIndex,
                    pixels = pixels,
                    width = width,
                    height = height,
                    swapUv = true,
                    scratch = scratch,
                )
            }
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Planar,
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420PackedPlanar -> {
                fillPlanarYuvInput(
                    encoder = encoder,
                    inputIndex = inputIndex,
                    pixels = pixels,
                    width = width,
                    height = height,
                    scratch = scratch,
                )
            }
            else -> throw IllegalStateException(
                "Unsupported YUV420 color format: $colorFormat",
            )
        }
    }

    private fun fillPackedSemiPlanarInput(
        encoder: MediaCodec,
        inputIndex: Int,
        pixels: IntArray,
        width: Int,
        height: Int,
        swapUv: Boolean,
        scratch: YuvScratch,
    ) {
        val ySize = width * height
        val frameSize = ySize * 3 / 2
        if (scratch.frameBuffer.size != frameSize) {
            scratch.frameBuffer = ByteArray(frameSize)
        }
        val output = scratch.frameBuffer
        for (i in 0 until ySize) {
            val color = pixels[i]
            val red = (color shr 16) and 0xFF
            val green = (color shr 8) and 0xFF
            val blue = color and 0xFF
            output[i] = (((66 * red + 129 * green + 25 * blue + 128) shr 8) + 16)
                .toByte()
        }
        val uvWidth = width / 2
        val uvHeight = height / 2
        var uvIndex = ySize
        for (row in 0 until uvHeight) {
            val pixelRowOffset = row * 2 * width
            for (col in 0 until uvWidth) {
                val color = pixels[pixelRowOffset + col * 2]
                val red = (color shr 16) and 0xFF
                val green = (color shr 8) and 0xFF
                val blue = color and 0xFF
                val u = (((-38 * red - 74 * green + 112 * blue + 128) shr 8) + 128)
                    .coerceIn(0, 255)
                    .toByte()
                val v = (((112 * red - 94 * green - 18 * blue + 128) shr 8) + 128)
                    .coerceIn(0, 255)
                    .toByte()
                if (swapUv) {
                    output[uvIndex++] = v
                    output[uvIndex++] = u
                } else {
                    output[uvIndex++] = u
                    output[uvIndex++] = v
                }
            }
        }
        val inputBuffer = encoder.getInputBuffer(inputIndex)
            ?: throw IllegalStateException("Video encoder input buffer unavailable.")
        inputBuffer.clear()
        if (inputBuffer.capacity() < output.size) {
            throw IllegalStateException("Video encoder input buffer is too small.")
        }
        inputBuffer.put(output)
    }

    private fun fillPlanarYuvInput(
        encoder: MediaCodec,
        inputIndex: Int,
        pixels: IntArray,
        width: Int,
        height: Int,
        scratch: YuvScratch,
    ) {
        val ySize = width * height
        val uvWidth = width / 2
        val uvHeight = height / 2
        val chromaSize = uvWidth * uvHeight
        val frameSize = ySize + chromaSize * 2
        if (scratch.frameBuffer.size != frameSize) {
            scratch.frameBuffer = ByteArray(frameSize)
        }
        val output = scratch.frameBuffer
        for (i in 0 until ySize) {
            val color = pixels[i]
            val red = (color shr 16) and 0xFF
            val green = (color shr 8) and 0xFF
            val blue = color and 0xFF
            output[i] = (((66 * red + 129 * green + 25 * blue + 128) shr 8) + 16)
                .toByte()
        }
        val uBase = ySize
        val vBase = ySize + chromaSize
        var chromaIndex = 0
        for (row in 0 until uvHeight) {
            val pixelRowOffset = row * 2 * width
            for (col in 0 until uvWidth) {
                val color = pixels[pixelRowOffset + col * 2]
                val red = (color shr 16) and 0xFF
                val green = (color shr 8) and 0xFF
                val blue = color and 0xFF
                val u = (((-38 * red - 74 * green + 112 * blue + 128) shr 8) + 128)
                    .coerceIn(0, 255)
                    .toByte()
                val v = (((112 * red - 94 * green - 18 * blue + 128) shr 8) + 128)
                    .coerceIn(0, 255)
                    .toByte()
                output[uBase + chromaIndex] = u
                output[vBase + chromaIndex] = v
                chromaIndex++
            }
        }
        val inputBuffer = encoder.getInputBuffer(inputIndex)
            ?: throw IllegalStateException("Video encoder input buffer unavailable.")
        inputBuffer.clear()
        if (inputBuffer.capacity() < output.size) {
            throw IllegalStateException("Video encoder input buffer is too small.")
        }
        inputBuffer.put(output)
    }

    private fun fillFlexibleYuvInput(
        encoder: MediaCodec,
        inputIndex: Int,
        pixels: IntArray,
        width: Int,
        height: Int,
        scratch: YuvScratch,
    ) {
        val image = encoder.getInputImage(inputIndex)
            ?: throw IllegalStateException(
                "Video encoder does not expose a raw YUV input buffer.",
            )
        val planes = image.planes
        if (planes.size < 3) {
            throw IllegalStateException("Video encoder input image has invalid planes.")
        }
        val yPlane = planes[0]
        val uPlane = planes[1]
        val vPlane = planes[2]
        val yBuffer = yPlane.buffer
        val uBuffer = uPlane.buffer
        val vBuffer = vPlane.buffer
        val yRowStride = yPlane.rowStride
        val yPixelStride = yPlane.pixelStride
        val uRowStride = uPlane.rowStride
        val uPixelStride = uPlane.pixelStride
        val vRowStride = vPlane.rowStride
        val vPixelStride = vPlane.pixelStride

        if (yPixelStride == 1) {
            if (scratch.yRow.size != width) scratch.yRow = ByteArray(width)
            val yRow = scratch.yRow
            for (row in 0 until height) {
                val pixelRowOffset = row * width
                for (col in 0 until width) {
                    val color = pixels[pixelRowOffset + col]
                    val red = (color shr 16) and 0xFF
                    val green = (color shr 8) and 0xFF
                    val blue = color and 0xFF
                    yRow[col] = (((66 * red + 129 * green + 25 * blue + 128) shr 8) + 16)
                        .toByte()
                }
                yBuffer.position(row * yRowStride)
                yBuffer.put(yRow, 0, width)
            }
        } else {
            for (row in 0 until height) {
                val pixelRowOffset = row * width
                val yRowOffset = row * yRowStride
                for (col in 0 until width) {
                    val color = pixels[pixelRowOffset + col]
                    val red = (color shr 16) and 0xFF
                    val green = (color shr 8) and 0xFF
                    val blue = color and 0xFF
                    val y = ((66 * red + 129 * green + 25 * blue + 128) shr 8) + 16
                    yBuffer.put(yRowOffset + col * yPixelStride, y.toByte())
                }
            }
        }

        val uvWidth = width / 2
        val uvHeight = height / 2
        if (uPixelStride == 1 && vPixelStride == 1) {
            if (scratch.uRow.size != uvWidth) {
                scratch.uRow = ByteArray(uvWidth)
                scratch.vRow = ByteArray(uvWidth)
            }
            val uRow = scratch.uRow
            val vRow = scratch.vRow
            for (row in 0 until uvHeight) {
                val pixelRowOffset = row * 2 * width
                for (col in 0 until uvWidth) {
                    val color = pixels[pixelRowOffset + col * 2]
                    val red = (color shr 16) and 0xFF
                    val green = (color shr 8) and 0xFF
                    val blue = color and 0xFF
                    val u = ((-38 * red - 74 * green + 112 * blue + 128) shr 8) + 128
                    val v = ((112 * red - 94 * green - 18 * blue + 128) shr 8) + 128
                    uRow[col] = u.coerceIn(0, 255).toByte()
                    vRow[col] = v.coerceIn(0, 255).toByte()
                }
                uBuffer.position(row * uRowStride)
                uBuffer.put(uRow, 0, uvWidth)
                vBuffer.position(row * vRowStride)
                vBuffer.put(vRow, 0, uvWidth)
            }
        } else {
            for (row in 0 until uvHeight) {
                val pixelRowOffset = row * 2 * width
                val uRowOffset = row * uRowStride
                val vRowOffset = row * vRowStride
                for (col in 0 until uvWidth) {
                    val color = pixels[pixelRowOffset + col * 2]
                    val red = (color shr 16) and 0xFF
                    val green = (color shr 8) and 0xFF
                    val blue = color and 0xFF
                    val u = ((-38 * red - 74 * green + 112 * blue + 128) shr 8) + 128
                    val v = ((112 * red - 94 * green - 18 * blue + 128) shr 8) + 128
                    uBuffer.put(
                        uRowOffset + col * uPixelStride,
                        u.coerceIn(0, 255).toByte(),
                    )
                    vBuffer.put(
                        vRowOffset + col * vPixelStride,
                        v.coerceIn(0, 255).toByte(),
                    )
                }
            }
        }
    }

    private fun muxTracks(
        audio: EncodedTrack,
        video: EncodedTrack,
        outputPath: String,
        isCancelled: () -> Boolean,
    ) {
        val muxer = MediaMuxer(
            outputPath,
            MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4,
        )
        try {
            val audioTrackIndex = muxer.addTrack(audio.format)
            val videoTrackIndex = muxer.addTrack(video.format)
            muxer.start()

            val allChunks = ArrayList<TimedChunk>(
                audio.chunks.size + video.chunks.size,
            )
            // Normalize each track to start at zero while preserving its
            // internal timestamps. This keeps synchronization intact even if
            // an encoder reports negative priming timestamps.
            val audioBasePts = audio.chunks.first().presentationTimeUs
            val videoBasePts = video.chunks.first().presentationTimeUs
            audio.chunks.forEach { chunk ->
                val normalized = chunk.copy(
                    presentationTimeUs = max(
                        0L,
                        chunk.presentationTimeUs - audioBasePts,
                    ),
                )
                allChunks.add(TimedChunk(audioTrackIndex, normalized))
            }
            video.chunks.forEach { chunk ->
                val normalized = chunk.copy(
                    presentationTimeUs = max(
                        0L,
                        chunk.presentationTimeUs - videoBasePts,
                    ),
                )
                allChunks.add(TimedChunk(videoTrackIndex, normalized))
            }
            allChunks.sortWith(
                compareBy<TimedChunk> { it.chunk.presentationTimeUs }
                    .thenBy { it.trackIndex },
            )

            val lastWrittenPts = HashMap<Int, Long>()
            val maxChunkSize = maxOf(
                1,
                maxOf(
                    audio.chunks.maxOfOrNull { it.data.size } ?: 0,
                    video.chunks.maxOfOrNull { it.data.size } ?: 0,
                ),
            )
            val muxBuffer = ByteBuffer.allocateDirect(maxChunkSize)
            val bufferInfo = MediaCodec.BufferInfo()
            for (timedChunk in allChunks) {
                checkCancelled(isCancelled)
                val chunk = timedChunk.chunk
                val previous = lastWrittenPts[timedChunk.trackIndex] ?: -1L
                var ptsUs = chunk.presentationTimeUs
                if (ptsUs <= previous) {
                    ptsUs = previous + 1
                }
                lastWrittenPts[timedChunk.trackIndex] = ptsUs

                muxBuffer.clear()
                muxBuffer.put(chunk.data)
                muxBuffer.flip()
                bufferInfo.set(0, chunk.data.size, ptsUs, chunk.flags)
                muxer.writeSampleData(
                    timedChunk.trackIndex,
                    muxBuffer,
                    bufferInfo,
                )
            }
            muxer.stop()
        } finally {
            runCatching { muxer.release() }
        }
    }

    private fun MediaFormat.optInt(key: String, fallback: Int): Int {
        if (!containsKey(key)) return fallback
        return try {
            getInteger(key)
        } catch (_: Throwable) {
            fallback
        }
    }
}
