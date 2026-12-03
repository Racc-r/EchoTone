package com.example.remotecontrol

import android.content.Context
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.projection.MediaProjection
import android.view.Surface
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay

/// H.264 编码器与解码器生命周期管理。
///
/// 采集授权 Intent、Flutter 纹理 Surface 注册由 Activity/MethodChannel 桥接；
/// 这里只持有 MediaCodec、VirtualDisplay 与解码 Surface 的释放边界。
class ScreenMediaCodecController(private val context: Context) {
    private var encoder: MediaCodec? = null
    private var decoder: MediaCodec? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var decoderSurface: Surface? = null
    private var captureSurface: Surface? = null

    fun prepareEncoder(
        width: Int,
        height: Int,
        fps: Int,
        bitrate: Int,
    ) {
        stopEncoder()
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
    }

    fun attachProjection(projection: MediaProjection) {
        val surface = captureSurface ?: return
        val densityDpi = context.resources.displayMetrics.densityDpi
        virtualDisplay = projection.createVirtualDisplay(
            "echotone-screen-capture",
            encoder?.outputFormat?.getInteger(MediaFormat.KEY_WIDTH) ?: 0,
            encoder?.outputFormat?.getInteger(MediaFormat.KEY_HEIGHT) ?: 0,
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
    }

    fun releaseDecoder() {
        decoder?.stop()
        decoder?.release()
        decoder = null
        decoderSurface?.release()
        decoderSurface = null
    }
}
