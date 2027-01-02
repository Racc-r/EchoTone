package com.qikexing.echotone

import android.content.Context
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.projection.MediaProjection
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import java.util.ArrayDeque
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/// H.264 编码器、解码器与帧队列生命周期管理。
///
/// MediaProjection 授权结果、Flutter 纹理 Surface 注册由 Activity/MethodChannel 桥接；
/// 这里只持有 MediaCodec、VirtualDisplay、解码 Surface 与编码/解码线程的释放边界。
/// 所有 codec 访问都串行到对应 HandlerThread，避免停止时仍在 dequeue/queue 导致原生崩溃。
class ScreenMediaCodecController(private val context: Context) {
    interface FrameCallback {
        fun onFrame(frame: EncodedFrame)
        fun onEncoderError(message: String) {}
    }

    interface CaptureCallback {
        fun onCaptureStopped()
    }

    interface DecoderCallback {
        fun onDecoderInputDropped(droppedCount: Int)
        fun onDecoderOutputFormatChanged(width: Int, height: Int) {}
        fun onDecoderError(message: String) {}
    }

    data class EncodedFrame(
        val bytes: ByteArray,
        val width: Int,
        val height: Int,
        val sequence: Int,
        val codecConfig: Boolean = false,
    )

    var frameCallback: FrameCallback? = null
    var captureCallback: CaptureCallback? = null
    var decoderCallback: DecoderCallback? = null

    private var encoder: MediaCodec? = null
    @Volatile private var decoder: MediaCodec? = null
    private val encoderCodecConfigs = mutableListOf<ByteArray>()
    private var virtualDisplay: VirtualDisplay? = null
    private var decoderSurface: Surface? = null
    private var captureSurface: Surface? = null
    private var projection: MediaProjection? = null
    private var projectionCallback: MediaProjection.Callback? = null

    private var encoderThread: HandlerThread? = null
    private var encoderHandler: Handler? = null
    private var decoderThread: HandlerThread? = null
    private var decoderHandler: Handler? = null

    private var frameWidth = 0
    private var frameHeight = 0
    val actualFrameWidth: Int get() = frameWidth
    val actualFrameHeight: Int get() = frameHeight
    private var frameSequence = 0
    private var actualFrameRate = 30

    // 解码输入缓冲短时不可用时先在解码线程内排队。发生积压时不能只丢最旧的 P 帧：
    // 后续 P 帧仍引用已丢失的参考帧，会出现宏块损坏、黑块和闪烁；因此清空 P 帧并
    // 等待下一个 IDR，codec config 始终保留。
    private val pendingDecoderInputs = ArrayDeque<DecoderInput>()
    @Volatile private var awaitingKeyFrame = false
    @Volatile private var decoderOutputCount = 0L
    @Volatile private var decoderLastOutputAtMs = 0L
    @Volatile private var decoderLastError: String? = null

    private class DecoderInput(
        val bytes: ByteArray,
        val codecConfig: Boolean,
    )
    private var droppedDecoderInputs = 0
    private var lastDecoderDropCallbackMs = 0L
    private val maxPendingDecoderInputs = 8

    fun decoderHealth(): Map<String, Any?> = mapOf(
        "active" to (decoder != null),
        "outputCount" to decoderOutputCount,
        "lastOutputAtMs" to decoderLastOutputAtMs,
        "awaitingKeyFrame" to awaitingKeyFrame,
        "error" to decoderLastError,
    )

    fun requestSyncFrame() {
        val handler = encoderHandler ?: return
        handler.post {
            runCatching {
                encoder?.setParameters(
                    android.os.Bundle().apply {
                        putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0)
                    },
                )
            }
        }
    }

    /// 帧序号缺口、发送端丢帧或解码器重建后，主动丢弃尚未送入 MediaCodec 的
    /// P/B 帧，直到下一个 IDR。已经进入 MediaCodec 的连续帧位于缺口之前，
    /// 不需要 flush，避免把正常画面也清空。
    fun markWaitingForKeyFrame() {
        val handler = decoderHandler ?: return
        handler.post {
            if (decoder == null) return@post
            awaitingKeyFrame = true
            val removedCount = pendingDecoderInputs.count { !it.codecConfig }
            if (removedCount > 0) {
                pendingDecoderInputs.removeAll { !it.codecConfig }
                droppedDecoderInputs += removedCount
                decoderCallback?.onDecoderInputDropped(droppedDecoderInputs)
            }
        }
    }

    fun prepareEncoder(
        width: Int,
        height: Int,
        fps: Int,
        bitrate: Int,
    ) {
        stopEncoder()
        var attemptWidth = width
        var attemptHeight = height
        var lastError: Exception? = null

        repeat(4) { attempt ->
            val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
            var activeCodec = codec
            val resolvedFps = resolveSupportedFrameRate(codec, fps)
            actualFrameRate = resolvedFps

            fun buildFormat(includeHighProfile: Boolean): MediaFormat =
                MediaFormat.createVideoFormat(
                    MediaFormat.MIMETYPE_VIDEO_AVC,
                    attemptWidth,
                    attemptHeight,
                ).apply {
                    setInteger(MediaFormat.KEY_FRAME_RATE, resolvedFps)
                    setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
                    setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                    setInteger(
                        MediaFormat.KEY_COLOR_FORMAT,
                        MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface,
                    )
                    setInteger(MediaFormat.KEY_PRIORITY, 0)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        setInteger(
                            MediaFormat.KEY_BITRATE_MODE,
                            MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_CBR,
                        )
                    }
                    if (includeHighProfile) {
                        runCatching {
                            setInteger(
                                MediaFormat.KEY_PROFILE,
                                MediaCodecInfo.CodecProfileLevel.AVCProfileHigh,
                            )
                        }
                    }
                    runCatching { setInteger("low-latency", 1) }
                    runCatching { setInteger("max-b-frames", 0) }
                }

            try {
                try {
                    activeCodec.configure(
                        buildFormat(includeHighProfile = true),
                        null,
                        null,
                        MediaCodec.CONFIGURE_FLAG_ENCODE,
                    )
                } catch (profileError: Exception) {
                    // 少数机型的编码器不接受显式 High Profile；回退到默认 profile。
                    runCatching { activeCodec.release() }
                    activeCodec =
                        MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
                    activeCodec.configure(
                        buildFormat(includeHighProfile = false),
                        null,
                        null,
                        MediaCodec.CONFIGURE_FLAG_ENCODE,
                    )
                }

                configureEncoder(
                    codec = activeCodec,
                    width = attemptWidth,
                    height = attemptHeight,
                )
                return
            } catch (error: Exception) {
                lastError = error
                runCatching { activeCodec.release() }
                if (attemptWidth <= 320 || attemptHeight <= 320) return@repeat
                // 个别机型的真实屏幕尺寸超过编码器能力。保留最高可用分辨率，
                // 而不是让整个投屏启动失败。
                attemptWidth = alignH264Dimension((attemptWidth * 0.85f).toInt())
                attemptHeight = alignH264Dimension((attemptHeight * 0.85f).toInt())
            }
        }
        throw lastError ?: IllegalArgumentException("无法配置屏幕编码器")
    }

    private fun configureEncoder(
        codec: MediaCodec,
        width: Int,
        height: Int,
    ) {
        captureSurface = codec.createInputSurface()
        codec.start()
        encoder = codec
        frameWidth = width
        frameHeight = height
        frameSequence = 0
        encoderCodecConfigs.clear()

        encoderThread = HandlerThread("echotone-encoder").apply { start() }
        encoderHandler = Handler(encoderThread!!.looper)
        encoderHandler?.post { drainEncoder() }
    }

    private fun alignH264Dimension(value: Int): Int {
        val aligned = value - value % 16
        return aligned.coerceAtLeast(2)
    }

    private fun resolveSupportedFrameRate(codec: MediaCodec, requested: Int): Int {
        val target = requested.coerceIn(1, 120)
        return runCatching {
            val capabilities = codec.codecInfo.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC)
            val range = capabilities.videoCapabilities?.supportedFrameRates
            when {
                range == null -> target
                range.upper >= target.toDouble() -> target
                else -> range.upper.toInt().coerceAtLeast(1)
            }
        }.getOrDefault(target)
    }

    fun attachProjection(projection: MediaProjection) {
        val surface = captureSurface ?: return
        this.projection = projection
        val callback = object : MediaProjection.Callback() {
            override fun onStop() {
                stopEncoder()
                captureCallback?.onCaptureStopped()
            }
        }
        projectionCallback = callback
        projection.registerCallback(callback, null)
        val densityDpi = context.resources.displayMetrics.densityDpi
        virtualDisplay = projection.createVirtualDisplay(
            "echotone-screen-capture",
            frameWidth,
            frameHeight,
            densityDpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            surface,
            null,
            null,
        )
    }

    fun startEncoder(
        projection: MediaProjection,
        width: Int,
        height: Int,
        fps: Int,
        bitrate: Int,
    ) {
        prepareEncoder(width, height, fps, bitrate)
        attachProjection(projection)
    }

    fun stopEncoder() {
        val thread = encoderThread
        val handler = encoderHandler
        val projectionToStop = projection
        val callback = projectionCallback

        projection = null
        projectionCallback = null
        runCatching {
            callback?.let { projectionToStop?.unregisterCallback(it) }
        }

        if (handler != null && thread != null) {
            handler.removeCallbacksAndMessages(null)
            val released = CountDownLatch(1)
            handler.post {
                try {
                    releaseEncoderResources()
                } finally {
                    released.countDown()
                }
            }
            try {
                released.await(1_000, TimeUnit.MILLISECONDS)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
            thread.quitSafely()
            try {
                thread.join(500)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
        } else {
            releaseEncoderResources()
        }

        encoderThread = null
        encoderHandler = null
    }

    private fun releaseEncoderResources() {
        // 先停编码器，再释放它的输入 Surface 和 VirtualDisplay，
        // 避免编码线程仍在输出时释放底层 BufferQueue。
        runCatching { encoder?.stop() }
        runCatching { encoder?.release() }
        encoder = null
        encoderCodecConfigs.clear()

        runCatching { virtualDisplay?.release() }
        virtualDisplay = null

        runCatching { captureSurface?.release() }
        captureSurface = null
    }

    fun prepareDecoder(width: Int, height: Int, surface: Surface?) {
        releaseDecoder()
        if (surface == null) return

        var attemptWidth = width
        var attemptHeight = height
        var lastError: Exception? = null

        repeat(4) { attempt ->
            val format = MediaFormat.createVideoFormat(
                MediaFormat.MIMETYPE_VIDEO_AVC,
                attemptWidth,
                attemptHeight,
            ).apply {
                setInteger(MediaFormat.KEY_FRAME_RATE, actualFrameRate)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                setInteger(MediaFormat.KEY_PRIORITY, 0)
                setInteger(
                    MediaFormat.KEY_MAX_INPUT_SIZE,
                    maxOf(2 * 1024 * 1024, attemptWidth * attemptHeight * 2),
                )
                runCatching { setInteger("low-latency", 1) }
            }
            val codec = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
            try {
                codec.configure(format, surface, null, 0)
                codec.start()
                decoder = codec
                decoderSurface = surface
                pendingDecoderInputs.clear()
                // 新解码器没有上一个 IDR 的参考链；在收到 IDR 前丢弃 P/B 帧，
                // 避免重建纹理或分辨率变化后先输出一段花屏/黑块。
                awaitingKeyFrame = true
                droppedDecoderInputs = 0
                lastDecoderDropCallbackMs = 0L
                decoderOutputCount = 0L
                decoderLastOutputAtMs = 0L
                decoderLastError = null

                decoderThread = HandlerThread("echotone-decoder").apply { start() }
                decoderHandler = Handler(decoderThread!!.looper)
                decoderHandler?.post { drainDecoder() }
                return
            } catch (error: Exception) {
                lastError = error
                runCatching { codec.release() }
                if (attemptWidth <= 320 || attemptHeight <= 320) return@repeat
                attemptWidth = alignH264Dimension((attemptWidth * 0.85f).toInt())
                attemptHeight = alignH264Dimension((attemptHeight * 0.85f).toInt())
            }
        }
        throw lastError ?: IllegalArgumentException("无法配置屏幕解码器")
    }

    fun decodeFrame(bytes: ByteArray, codecConfig: Boolean = false) {
        val handler = decoderHandler ?: return
        handler.post {
            try {
            val codec = decoder ?: return@post

            // SPS/PPS 不是参考帧，积压清理时也要保留；新解码器重建后可立即重放。
            if (codecConfig) {
                pendingDecoderInputs.addLast(DecoderInput(bytes, true))
                pumpDecoderInputs(codec)
                return@post
            }

            // 已发生参考帧丢失时，在收到下一个 IDR 前不再送入 P/B 帧，避免解码器
            // 基于残缺参考链输出花屏或黑块。
            if (awaitingKeyFrame) {
                if (!isKeyFrame(bytes)) return@post
                awaitingKeyFrame = false
            }

            val pendingVideoFrames = pendingDecoderInputs.count { !it.codecConfig }
            if (pendingVideoFrames >= maxPendingDecoderInputs) {
                val droppedCount = pendingVideoFrames + 1
                pendingDecoderInputs.removeAll { !it.codecConfig }
                awaitingKeyFrame = true
                droppedDecoderInputs += droppedCount

                val nowMs = System.nanoTime() / 1_000_000L
                if (nowMs - lastDecoderDropCallbackMs > 500L) {
                    lastDecoderDropCallbackMs = nowMs
                    decoderCallback?.onDecoderInputDropped(droppedDecoderInputs)
                }
                return@post
            }

            pendingDecoderInputs.addLast(DecoderInput(bytes, false))
            pumpDecoderInputs(codec)
            } catch (error: Throwable) {
                reportDecoderError(error)
            }
        }
    }

    private fun reportDecoderError(error: Throwable) {
        val message = error.message?.takeIf { it.isNotBlank() } ?: error.toString()
        decoderLastError = message
        decoderCallback?.onDecoderError(message)
    }

    private fun reportEncoderError(error: Throwable) {
        val message = error.message?.takeIf { it.isNotBlank() } ?: error.toString()
        frameCallback?.onEncoderError(message)
    }

    /**
     * 识别 H.264 IDR 访问单元。兼容编码器输出常见的起始码和 4 字节长度前缀两种格式；
     * 遇到第一个 VCL NAL 后即可停止，SPS/PPS/SEI 等非图像 NAL 会继续向后查找。
     */
    private fun isKeyFrame(bytes: ByteArray): Boolean {
        var offset = 0
        var scannedNalUnits = 0
        while (offset < bytes.size && scannedNalUnits < 8) {
            val startCodeLength = when {
                offset + 4 <= bytes.size &&
                    bytes[offset] == 0.toByte() &&
                    bytes[offset + 1] == 0.toByte() &&
                    bytes[offset + 2] == 0.toByte() &&
                    bytes[offset + 3] == 1.toByte() -> 4
                offset + 3 <= bytes.size &&
                    bytes[offset] == 0.toByte() &&
                    bytes[offset + 1] == 0.toByte() &&
                    bytes[offset + 2] == 1.toByte() -> 3
                else -> 0
            }

            if (startCodeLength > 0) {
                val nalIndex = offset + startCodeLength
                if (nalIndex >= bytes.size) return false
                when (val nalType = bytes[nalIndex].toInt() and 0x1F) {
                    5 -> return true
                    1 -> return false
                }
                offset = nalIndex + 1
            } else {
                if (offset + 5 > bytes.size) return false
                val length = ((bytes[offset].toInt() and 0xFF) shl 24) or
                    ((bytes[offset + 1].toInt() and 0xFF) shl 16) or
                    ((bytes[offset + 2].toInt() and 0xFF) shl 8) or
                    (bytes[offset + 3].toInt() and 0xFF)
                if (length <= 0 || offset + 4 + length > bytes.size) return false
                val nalType = bytes[offset + 4].toInt() and 0x1F
                if (nalType == 5) return true
                if (nalType == 1) return false
                offset += 4 + length
            }
            scannedNalUnits++
        }
        return false
    }

    private fun pumpDecoderInputs(codec: MediaCodec) {
        while (pendingDecoderInputs.isNotEmpty()) {
            val inputIndex = codec.dequeueInputBuffer(0)
            if (inputIndex < 0) break
            val input = pendingDecoderInputs.first()
            val bytes = input.bytes
            val inputBuffer = codec.getInputBuffer(inputIndex)
            if (inputBuffer == null) {
                pendingDecoderInputs.removeFirst()
                continue
            }
            inputBuffer.clear()
            inputBuffer.put(bytes)
            val flags = if (input.codecConfig) {
                MediaCodec.BUFFER_FLAG_CODEC_CONFIG
            } else {
                0
            }
            codec.queueInputBuffer(
                inputIndex,
                0,
                bytes.size,
                System.nanoTime() / 1000,
                flags,
            )
            pendingDecoderInputs.removeFirst()
        }
    }

    fun releaseDecoder() {
        val thread = decoderThread
        val handler = decoderHandler

        if (handler != null && thread != null) {
            handler.removeCallbacksAndMessages(null)
            val released = CountDownLatch(1)
            handler.post {
                try {
                    releaseDecoderResources()
                } finally {
                    released.countDown()
                }
            }
            try {
                released.await(1_000, TimeUnit.MILLISECONDS)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
            thread.quitSafely()
            try {
                thread.join(500)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
        } else {
            releaseDecoderResources()
        }

        decoderThread = null
        decoderHandler = null
    }

    private fun releaseDecoderResources() {
        // 解码器停止并释放后，再释放它写入的 Surface，避免输出线程仍在排队帧。
        runCatching { decoder?.stop() }
        runCatching { decoder?.release() }
        decoder = null
        pendingDecoderInputs.clear()
        awaitingKeyFrame = false
        droppedDecoderInputs = 0
        decoderOutputCount = 0L
        decoderLastOutputAtMs = 0L
        decoderLastError = null

        runCatching { decoderSurface?.release() }
        decoderSurface = null
    }

    private fun drainEncoder() {
        val codec = encoder ?: return
        try {
            val info = MediaCodec.BufferInfo()
            val index = codec.dequeueOutputBuffer(info, 1_000)
            when {
                index == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                    encoderHandler?.postDelayed({ drainEncoder() }, 10)
                }
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    runCatching { codec.outputFormat }.getOrNull()
                        ?.let { format -> extractCodecConfigs(format) }
                        ?.forEach { emitCodecConfig(it) }
                    encoderHandler?.post { drainEncoder() }
                }
                index >= 0 -> {
                    val outputBuffer = codec.getOutputBuffer(index)
                    if (outputBuffer != null) {
                        val bytes = ByteArray(outputBuffer.remaining())
                        outputBuffer.get(bytes)
                        val isCodecConfig =
                            info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                        if (isCodecConfig) {
                            emitCodecConfig(bytes)
                        } else {
                            frameCallback?.onFrame(
                                EncodedFrame(
                                    bytes,
                                    frameWidth,
                                    frameHeight,
                                    frameSequence++,
                                    codecConfig = false,
                                ),
                            )
                        }
                    }
                    codec.releaseOutputBuffer(index, false)
                    encoderHandler?.post { drainEncoder() }
                }
                else -> {
                    // INFO_OUTPUT_BUFFERS_CHANGED 或厂商额外负值：继续排空，
                    // 否则编码线程会在这里静默停住，平板端投屏从此无新帧。
                    encoderHandler?.post { drainEncoder() }
                }
            }
        } catch (error: Throwable) {
            reportEncoderError(error)
        }
    }

    private fun emitCodecConfig(bytes: ByteArray) {
        val config = bytes.copyOf()
        if (encoderCodecConfigs.any { it.contentEquals(config) }) return
        encoderCodecConfigs.add(config)
        frameCallback?.onFrame(
            EncodedFrame(
                config,
                frameWidth,
                frameHeight,
                sequence = -1,
                codecConfig = true,
            ),
        )
    }

    private fun extractCodecConfigs(format: MediaFormat): List<ByteArray> {
        return listOf("csd-0", "csd-1").mapNotNull { key ->
            if (!format.containsKey(key)) return@mapNotNull null
            val buffer = format.getByteBuffer(key) ?: return@mapNotNull null
            val bytes = ByteArray(buffer.remaining())
            buffer.get(bytes)
            bytes.takeIf { it.isNotEmpty() }
        }
    }

    private fun drainDecoder() {
        val codec = decoder ?: return
        try {
            pumpDecoderInputs(codec)
            val info = MediaCodec.BufferInfo()
            val index = codec.dequeueOutputBuffer(info, 1_000)
            when {
                index == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                    decoderHandler?.postDelayed({ drainDecoder() }, 2)
                }
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    runCatching { codec.outputFormat }.getOrNull()?.let { format ->
                        val outputWidth = if (format.containsKey(MediaFormat.KEY_WIDTH)) {
                            format.getInteger(MediaFormat.KEY_WIDTH)
                        } else {
                            0
                        }
                        val outputHeight = if (format.containsKey(MediaFormat.KEY_HEIGHT)) {
                            format.getInteger(MediaFormat.KEY_HEIGHT)
                        } else {
                            0
                        }
                        if (outputWidth > 0 && outputHeight > 0) {
                            decoderCallback?.onDecoderOutputFormatChanged(
                                outputWidth,
                                outputHeight,
                            )
                        }
                    }
                    decoderHandler?.post { drainDecoder() }
                }
                index >= 0 -> {
                    // 解码后的帧必须渲染到 decoderSurface；false 只会释放缓冲区，
                    // 纹理侧会一直保持黑屏，表现为开启后闪一下但没有画面。
                    codec.releaseOutputBuffer(index, true)
                    decoderOutputCount += 1
                    decoderLastOutputAtMs = System.currentTimeMillis()
                    decoderHandler?.post { drainDecoder() }
                }
                else -> {
                    // 不能漏掉 INFO_OUTPUT_BUFFERS_CHANGED 等负值，否则输出循环
                    // 会停止：主控端画面冻结，但控制通道和触控仍正常。
                    decoderHandler?.post { drainDecoder() }
                }
            }
        } catch (error: Throwable) {
            reportDecoderError(error)
        }
    }
}
