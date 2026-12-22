package com.qikexing.echotone

import android.content.Context
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.projection.MediaProjection
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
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
    }

    data class EncodedFrame(
        val bytes: ByteArray,
        val width: Int,
        val height: Int,
        val sequence: Int,
    )

    var frameCallback: FrameCallback? = null

    private var encoder: MediaCodec? = null
    private var decoder: MediaCodec? = null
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
    private var frameSequence = 0

    fun prepareEncoder(
        width: Int,
        height: Int,
        fps: Int,
        bitrate: Int,
    ) {
        stopEncoder()
        frameWidth = width
        frameHeight = height

        val format = MediaFormat.createVideoFormat(
            MediaFormat.MIMETYPE_VIDEO_AVC,
            width,
            height,
        ).apply {
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
            setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface,
            )
        }
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        captureSurface = codec.createInputSurface()
        codec.start()
        encoder = codec

        encoderThread = HandlerThread("echotone-encoder").apply { start() }
        encoderHandler = Handler(encoderThread!!.looper)
        encoderHandler?.post { drainEncoder() }
    }

    fun attachProjection(projection: MediaProjection) {
        val surface = captureSurface ?: return
        this.projection = projection
        val callback = object : MediaProjection.Callback() {
            override fun onStop() {
                stopEncoder()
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

        runCatching { virtualDisplay?.release() }
        virtualDisplay = null

        runCatching { captureSurface?.release() }
        captureSurface = null
    }

    fun prepareDecoder(width: Int, height: Int, surface: Surface?) {
        releaseDecoder()
        if (surface == null) return

        val format = MediaFormat.createVideoFormat(
            MediaFormat.MIMETYPE_VIDEO_AVC,
            width,
            height,
        ).apply {
            setInteger(MediaFormat.KEY_FRAME_RATE, 30)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
        }
        val codec = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        codec.configure(format, surface, null, 0)
        codec.start()
        decoder = codec
        decoderSurface = surface

        decoderThread = HandlerThread("echotone-decoder").apply { start() }
        decoderHandler = Handler(decoderThread!!.looper)
        decoderHandler?.post { drainDecoder() }
    }

    fun decodeFrame(bytes: ByteArray) {
        val handler = decoderHandler ?: return
        handler.post {
            val codec = decoder ?: return@post
            runCatching {
                val inputIndex = codec.dequeueInputBuffer(10_000)
                if (inputIndex < 0) return@post
                val inputBuffer = codec.getInputBuffer(inputIndex) ?: return@post
                inputBuffer.clear()
                inputBuffer.put(bytes)
                codec.queueInputBuffer(
                    inputIndex,
                    0,
                    bytes.size,
                    System.nanoTime() / 1000,
                    0,
                )
            }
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

        runCatching { decoderSurface?.release() }
        decoderSurface = null
    }

    private fun drainEncoder() {
        val codec = encoder ?: return
        val info = MediaCodec.BufferInfo()
        val index = codec.dequeueOutputBuffer(info, 1_000)

        when {
            index == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                encoderHandler?.postDelayed({ drainEncoder() }, 10)
            }
            index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                encoderHandler?.post { drainEncoder() }
            }
            index >= 0 -> {
                val outputBuffer = codec.getOutputBuffer(index)
                if (outputBuffer != null) {
                    val bytes = ByteArray(outputBuffer.remaining())
                    outputBuffer.get(bytes)
                    frameCallback?.onFrame(
                        EncodedFrame(bytes, frameWidth, frameHeight, frameSequence++),
                    )
                }
                codec.releaseOutputBuffer(index, false)
                encoderHandler?.post { drainEncoder() }
            }
        }
    }

    private fun drainDecoder() {
        val codec = decoder ?: return
        val info = MediaCodec.BufferInfo()
        val index = codec.dequeueOutputBuffer(info, 1_000)

        when {
            index == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                decoderHandler?.postDelayed({ drainDecoder() }, 10)
            }
            index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                decoderHandler?.post { drainDecoder() }
            }
            index >= 0 -> {
                // 解码后的帧必须渲染到 decoderSurface；false 只会释放缓冲区，
                // 纹理侧会一直保持黑屏，表现为开启后闪一下但没有画面。
                codec.releaseOutputBuffer(index, true)
                decoderHandler?.post { drainDecoder() }
            }
        }
    }
}
