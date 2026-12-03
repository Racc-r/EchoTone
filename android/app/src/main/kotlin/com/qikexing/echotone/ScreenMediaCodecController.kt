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

/// H.264 编码器、解码器与帧队列生命周期管理。
///
/// MediaProjection 授权结果、Flutter 纹理 Surface 注册由 Activity/MethodChannel 桥接；
/// 这里只持有 MediaCodec、VirtualDisplay、解码 Surface 与编码/解码线程的释放边界。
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
        projectionCallback?.let { callback ->
            projection?.unregisterCallback(callback)
        }
        projectionCallback = null
        projection = null

        encoderHandler?.removeCallbacksAndMessages(null)
        encoderThread?.quitSafely()
        encoderThread = null
        encoderHandler = null

        virtualDisplay?.release()
        virtualDisplay = null
        encoder?.stop()
        encoder?.release()
        encoder = null
        captureSurface?.release()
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
        val codec = decoder ?: return
        val inputIndex = codec.dequeueInputBuffer(10_000)
        if (inputIndex < 0) return
        val inputBuffer = codec.getInputBuffer(inputIndex) ?: return
        inputBuffer.put(bytes)
        codec.queueInputBuffer(
            inputIndex,
            0,
            bytes.size,
            System.nanoTime() / 1000,
            0,
        )
    }

    fun releaseDecoder() {
        decoderHandler?.removeCallbacksAndMessages(null)
        decoderThread?.quitSafely()
        decoderThread = null
        decoderHandler = null

        decoder?.stop()
        decoder?.release()
        decoder = null
        decoderSurface?.release()
        decoderSurface = null
    }

    private fun drainEncoder() {
        val codec = encoder ?: return
        val info = MediaCodec.BufferInfo()
        val index = codec.dequeueOutputBuffer(info, 10_000)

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
        val index = codec.dequeueOutputBuffer(info, 10_000)

        when {
            index == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                decoderHandler?.postDelayed({ drainDecoder() }, 10)
            }
            index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                decoderHandler?.post { drainDecoder() }
            }
            index >= 0 -> {
                codec.releaseOutputBuffer(index, false)
                decoderHandler?.post { drainDecoder() }
            }
        }
    }
}
