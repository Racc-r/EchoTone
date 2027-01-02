package com.qikexing.echotone

import android.app.AlertDialog
import android.app.DownloadManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.provider.MediaStore
import android.provider.Settings
import android.telephony.TelephonyManager
import android.graphics.Point
import android.graphics.Rect
import android.util.Base64
import android.view.Surface
import android.view.ViewTreeObserver
import android.view.WindowManager
import android.content.res.Configuration
import android.webkit.MimeTypeMap
import java.io.File
import java.io.PrintWriter
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import androidx.core.app.ActivityCompat
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

class MainActivity : FlutterActivity() {
    private companion object {
        const val BUG_CHANNEL = "com.qikexing.echotone/bug_report"
        const val SERVICE_CHANNEL = "com.qikexing.echotone/service"
        const val DEVICE_CHANNEL = "com.qikexing.echotone/device_info"
        const val NOTIFICATION_CHANNEL = "com.qikexing.echotone/notification"
        const val FILE_CHANNEL = "com.qikexing.echotone/files"
        const val WIFI_CHANNEL = "com.qikexing.echotone/wifi_multicast"
        const val SCREEN_MEDIA_CHANNEL = "com.qikexing.echotone/screen_media"
        const val CONTROL_INJECTION_CHANNEL =
            "com.qikexing.echotone/control_injection"
        const val SYSTEM_GESTURE_CHANNEL =
            "com.qikexing.echotone/system_gesture"
        const val BACK_GESTURE_CHANNEL =
            "com.qikexing.echotone/back_gesture"
        const val APP_INFO_CHANNEL = "com.qikexing.echotone/app_info"
        const val MESSAGE_CHANNEL_ID = "echotone_share_messages"
        const val MESSAGE_NOTIFICATION_ID_BASE = 2002
        const val SYSTEM_CHANNEL_ID = "echotone_system_notifications"
        const val SYSTEM_NOTIFICATION_ID_BASE = 3002
        const val SYSTEM_NOTIFICATION_PERMISSION_REQUEST_CODE = 1005
        const val OPEN_SHARE_EXTRA = "open_share"
        const val OPEN_ROUTE_EXTRA = "open_route"
        const val DIALOG_LOG_LIMIT = 6000
        const val PROJECTION_REQUEST_CODE = 1001
        const val CAPTURE_SERVICE_READY_TIMEOUT_MS = 2_000L
        const val LOCAL_NETWORK_CHANNEL = "com.qikexing.echotone/local_network"
        const val LOCAL_NETWORK_REQUEST_CODE = 1002
        const val PERMISSION_ACCESS_LOCAL_NETWORK =
            "android.permission.ACCESS_LOCAL_NETWORK"
        const val NAVIGATION_MODE_GESTURE = 2
    }

    private data class PendingSystemNotification(
        val id: String?,
        val title: String?,
        val body: String?,
        val routePath: String?,
    )

    private var messageNotificationId = 0
    private var systemNotificationId = 0
    private var pendingSystemNotification: PendingSystemNotification? = null
    private var pendingOpenRoute: String? = null
    private var notificationChannel: MethodChannel? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var fullscreenWifiLock: WifiManager.WifiLock? = null
    private val screenMediaCodec = ScreenMediaCodecController(this)
    private lateinit var flutterEngine: FlutterEngine
    private var screenMediaChannel: MethodChannel? = null
    private var decoderTextureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var pendingProjection: MediaProjection? = null
    private var projectionResultCode = 0
    private var projectionData: Intent? = null
    private var captureStartInProgress = false
    private var pendingProjectionResult: MethodChannel.Result? = null
    private var pendingLocalNetworkResult: MethodChannel.Result? = null
    private var fullscreenGestureExclusionEnabled = false
    private var gestureExclusionListenerRegistered = false
    private val gestureExclusionLayoutListener =
        ViewTreeObserver.OnGlobalLayoutListener {
            updateSystemGestureExclusionRects()
        }

    private val projectionManager: MediaProjectionManager by lazy {
        getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        flutterEngine = engine

        screenMediaCodec.frameCallback = object : ScreenMediaCodecController.FrameCallback {
            override fun onFrame(frame: ScreenMediaCodecController.EncodedFrame) {
                runOnUiThread {
                    screenMediaChannel?.invokeMethod(
                        "onEncoderFrame",
                        mapOf(
                            "payload" to Base64.encodeToString(frame.bytes, Base64.NO_WRAP),
                            "width" to frame.width,
                            "height" to frame.height,
                            "sequence" to frame.sequence,
                            "codecConfig" to frame.codecConfig,
                        ),
                    )
                }
            }

            override fun onEncoderError(message: String) {
                runOnUiThread {
                    screenMediaChannel?.invokeMethod("onEncoderError", message)
                }
            }
        }
        screenMediaCodec.captureCallback =
            object : ScreenMediaCodecController.CaptureCallback {
                override fun onCaptureStopped() {
                    runOnUiThread {
                        screenMediaChannel?.invokeMethod("onCaptureStopped", null)
                    }
                }
            }
        screenMediaCodec.decoderCallback =
            object : ScreenMediaCodecController.DecoderCallback {
                override fun onDecoderInputDropped(droppedCount: Int) {
                    runOnUiThread {
                        screenMediaChannel?.invokeMethod(
                            "onDecoderInputDropped",
                            droppedCount,
                        )
                    }
                }

                override fun onDecoderOutputFormatChanged(
                    width: Int,
                    height: Int,
                ) {
                    runOnUiThread {
                        screenMediaChannel?.invokeMethod(
                            "onDecoderOutputFormatChanged",
                            mapOf("width" to width, "height" to height),
                        )
                    }
                }

                override fun onDecoderError(message: String) {
                    runOnUiThread {
                        screenMediaChannel?.invokeMethod("onDecoderError", message)
                    }
                }
            }

        MethodChannel(engine.dartExecutor.binaryMessenger, BUG_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "showFeedback" -> {
                    val title = call.argument<String>("title") ?: "遇到问题？"
                    val message = call.argument<String>("message").orEmpty()
                    val logs = call.argument<String>("logs").orEmpty()
                    runOnUiThread { showFeedbackDialog(title, message, logs) }
                    result.success(true)
                }
                "copyLogs" -> {
                    val logs = call.argument<String>("logs").orEmpty()
                    runOnUiThread { copyLogs(logs) }
                    result.success(true)
                }
                "consumeNativeCrashLogs" -> {
                    result.success(consumeNativeCrashLogs())
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(engine.dartExecutor.binaryMessenger, DEVICE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getIdentity" -> {
                    val androidId = Settings.Secure.getString(
                        contentResolver,
                        Settings.Secure.ANDROID_ID
                    ).orEmpty()
                    val telephony = getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
                    val imei = try {
                        telephony?.deviceId.orEmpty()
                    } catch (_: SecurityException) {
                        ""
                    }
                    result.success(mapOf(
                        "model" to Build.MODEL,
                        "androidId" to androidId,
                        "imei" to imei
                    ))
                }
                "getPlatformInfo" -> {
                    result.success(mapOf(
                        "sdkInt" to Build.VERSION.SDK_INT,
                        "release" to Build.VERSION.RELEASE.orEmpty()
                    ))
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(engine.dartExecutor.binaryMessenger, WIFI_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "acquire" -> {
                    val wifi = getSystemService(Context.WIFI_SERVICE) as WifiManager
                    multicastLock = wifi.createMulticastLock("echotone_share_discovery")
                    multicastLock?.acquire()
                    result.success(true)
                }
                "release" -> {
                    multicastLock?.release()
                    multicastLock = null
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(engine.dartExecutor.binaryMessenger, LOCAL_NETWORK_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkPermission" -> {
                    val granted = ActivityCompat.checkSelfPermission(
                        this,
                        PERMISSION_ACCESS_LOCAL_NETWORK,
                    ) == PackageManager.PERMISSION_GRANTED
                    result.success(granted)
                }
                "requestPermission" -> {
                    pendingLocalNetworkResult = result
                    ActivityCompat.requestPermissions(
                        this,
                        arrayOf(PERMISSION_ACCESS_LOCAL_NETWORK),
                        LOCAL_NETWORK_REQUEST_CODE,
                    )
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(engine.dartExecutor.binaryMessenger, SERVICE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startService" -> {
                    val intent = Intent(this, RemoteControlService::class.java).apply {
                        action = RemoteControlService.ACTION_START
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(true)
                    } catch (error: Throwable) {
                        result.error("SERVICE_START_FAILED", error.message, null)
                    }
                }
                "stopService" -> {
                    val intent = Intent(this, RemoteControlService::class.java).apply {
                        action = RemoteControlService.ACTION_STOP
                    }
                    startService(intent)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, NOTIFICATION_CHANNEL)
        notificationChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "showShareMessage" -> {
                    showShareMessage(
                        peer = call.argument<String>("peer"),
                        preview = call.argument<String>("preview"),
                    )
                    result.success(true)
                }
                "showSystemNotification" -> {
                    showSystemNotification(
                        id = call.argument<String>("id"),
                        title = call.argument<String>("title"),
                        body = call.argument<String>("body"),
                        routePath = call.argument<String>("routePath"),
                    )
                    result.success(true)
                }
                "initialOpenShare" -> {
                    result.success(intent?.getBooleanExtra(OPEN_SHARE_EXTRA, false) == true)
                }
                "consumeOpenRoute" -> {
                    result.success(consumeOpenRoute())
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(engine.dartExecutor.binaryMessenger, FILE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToDownloads" -> saveFileToDownloads(call, result)
                    "openDownloads" -> openSystemDownloads(result)
                    else -> result.notImplemented()
                }
            }

        MethodChannel(engine.dartExecutor.binaryMessenger, CONTROL_INJECTION_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAccessibilityEnabled" -> result.success(
                        RemoteControlAccessibilityService.instance?.isReady() == true
                    )
                    "openAccessibilitySettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(true)
                    }
                    "inject" -> handleControlInjection(call, result)
                    else -> result.notImplemented()
                }
            }

        MethodChannel(engine.dartExecutor.binaryMessenger, SYSTEM_GESTURE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setFullscreenControl" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            result.success(setFullscreenControl(enabled))
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(engine.dartExecutor.binaryMessenger, BACK_GESTURE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getNavigationMode" -> result.success(readNavigationMode())
                    else -> result.notImplemented()
                }
            }

        MethodChannel(engine.dartExecutor.binaryMessenger, APP_INFO_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "restartApp" -> {
                        result.success(true)
                        runOnUiThread {
                            val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                            }
                            if (launchIntent != null) {
                                startActivity(launchIntent)
                            }
                            finishAffinity()
                            Runtime.getRuntime().exit(0)
                        }
                    }
                    "getAppInfo" -> {
                        try {
                            val packageInfo =
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                    packageManager.getPackageInfo(
                                        packageName,
                                        PackageManager.PackageInfoFlags.of(0),
                                    )
                                } else {
                                    @Suppress("DEPRECATION")
                                    packageManager.getPackageInfo(packageName, 0)
                                }
                            result.success(
                                mapOf(
                                    "packageName" to packageName,
                                    "versionName" to packageInfo.versionName,
                                    "versionCode" to
                                        PackageInfoCompat.getLongVersionCode(packageInfo).toInt(),
                                ),
                            )
                        } catch (error: Exception) {
                            result.error("APP_INFO_FAILED", error.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        screenMediaChannel = MethodChannel(
            engine.dartExecutor.binaryMessenger,
            SCREEN_MEDIA_CHANNEL,
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestProjection" -> {
                        pendingProjectionResult = result
                        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            projectionManager.createScreenCaptureIntent(
                                MediaProjectionConfig.createConfigForDefaultDisplay(),
                            )
                        } else {
                            projectionManager.createScreenCaptureIntent()
                        }
        startActivityForResult(intent, PROJECTION_REQUEST_CODE)
                    }
                    "startCapture" -> startCapture(call, result)
                    "stopCapture" -> try {
                        screenMediaCodec.stopEncoder()
                        runCatching { pendingProjection?.stop() }
                        pendingProjection = null
                        // MediaProjection 停止后，把前台服务从采集类型切回普通后台保活类型，
                        // 避免系统因仍以 mediaProjection 类型运行而回收进程。
                        runCatching {
                            val keepAliveIntent =
                                Intent(this@MainActivity, RemoteControlService::class.java).apply {
                                    action = RemoteControlService.ACTION_START
                                }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(keepAliveIntent)
                            } else {
                                startService(keepAliveIntent)
                            }
                        }
                        result.success(true)
                    } catch (error: Throwable) {
                        result.error("SCREEN_CAPTURE_STOP_FAILED", error.message, null)
                    }
                    "createDecoderTexture" -> try {
                        val entry = decoderTextureEntry
                            ?: flutterEngine.renderer.createSurfaceTexture()
                        decoderTextureEntry = entry
                        result.success(entry.id())
                    } catch (error: Exception) {
                        result.error("DECODER_TEXTURE_FAILED", error.message, null)
                    }
                    "prepareDecoder" -> try {
                        val width = call.argument<Int>("width") ?: 1280
                        val height = call.argument<Int>("height") ?: 720
                        val surface = decoderTextureEntry?.surfaceTexture()?.let { Surface(it) }
                        screenMediaCodec.prepareDecoder(width, height, surface)
                        result.success(true)
                    } catch (error: Exception) {
                        result.error("DECODER_PREPARE_FAILED", error.message, null)
                    }
                    "decodeFrame" -> try {
                        val payload = call.argument<String>("payload").orEmpty()
                        val codecConfig = call.argument<Boolean>("codecConfig") ?: false
                        screenMediaCodec.decodeFrame(
                            Base64.decode(payload, Base64.NO_WRAP),
                            codecConfig,
                        )
                        result.success(true)
                    } catch (error: Exception) {
                        result.error("DECODE_FRAME_FAILED", error.message, null)
                    }
                    "decoderHealth" -> try {
                        result.success(screenMediaCodec.decoderHealth())
                    } catch (error: Exception) {
                        result.error("DECODER_HEALTH_FAILED", error.message, null)
                    }
                    "requestSyncFrame" -> try {
                        screenMediaCodec.requestSyncFrame()
                        result.success(true)
                    } catch (error: Exception) {
                        result.error("REQUEST_SYNC_FRAME_FAILED", error.message, null)
                    }
                    "markDecoderWaitingForKeyFrame" -> {
                        screenMediaCodec.markWaitingForKeyFrame()
                        result.success(true)
                    }
                    "releaseDecoder" -> try {
                        screenMediaCodec.releaseDecoder()
                        result.success(true)
                    } catch (error: Throwable) {
                        result.error("DECODER_RELEASE_FAILED", error.message, null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?,
    ) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PROJECTION_REQUEST_CODE) return

        projectionResultCode = resultCode
        projectionData = data
        pendingProjection = null
        pendingProjectionResult?.success(resultCode == RESULT_OK && data != null)
        pendingProjectionResult = null
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == LOCAL_NETWORK_REQUEST_CODE) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingLocalNetworkResult?.success(granted)
            pendingLocalNetworkResult = null
            return
        }
        if (requestCode == SYSTEM_NOTIFICATION_PERMISSION_REQUEST_CODE) {
            val pending = pendingSystemNotification
            pendingSystemNotification = null
            if (
                grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED &&
                pending != null
            ) {
                showSystemNotification(
                    id = pending.id,
                    title = pending.title,
                    body = pending.body,
                    routePath = pending.routePath,
                )
            }
        }
    }

    private fun saveFileToDownloads(
        call: io.flutter.plugin.common.MethodCall,
        result: MethodChannel.Result,
    ) {
        val sourcePath = call.argument<String>("sourcePath")
        val requestedName = call.argument<String>("fileName")?.trim().orEmpty()
        if (sourcePath.isNullOrBlank() || requestedName.isBlank()) {
            result.error("INVALID_FILE", "文件路径或名称为空", null)
            return
        }
        val source = File(sourcePath)
        if (!source.exists() || !source.isFile) {
            result.error("FILE_NOT_FOUND", "原文件不存在或已被清理", null)
            return
        }

        Thread {
            try {
                val response = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val resolver = contentResolver
                    val relativePath =
                        "${Environment.DIRECTORY_DOWNLOADS}/EchoTone"
                    val fileName =
                        uniqueMediaStoreName(resolver, requestedName, relativePath)
                    val mimeType = guessMimeType(fileName)
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                        put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                        put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                        put(MediaStore.MediaColumns.IS_PENDING, 1)
                    }
                    val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
                    val uri = resolver.insert(collection, values)
                        ?: throw java.io.IOException("无法创建下载文件记录")
                    try {
                        resolver.openOutputStream(uri)?.use { output ->
                            source.inputStream().use { input -> input.copyTo(output) }
                        } ?: throw java.io.IOException("无法写入下载文件")
                        values.clear()
                        values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                        resolver.update(uri, values, null, null)
                    } catch (error: Exception) {
                        resolver.delete(uri, null, null)
                        throw error
                    }
                    val absolutePath = File(
                        Environment.getExternalStorageDirectory(),
                        "$relativePath/$fileName",
                    ).absolutePath
                    mapOf(
                        "fileName" to fileName,
                        "relativePath" to "$relativePath/$fileName",
                        "absolutePath" to absolutePath,
                        "uri" to uri.toString(),
                    )
                } else {
                    if (checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE)
                        != PackageManager.PERMISSION_GRANTED
                    ) {
                        throw SecurityException("PERMISSION_DENIED")
                    }
                    val downloadDir = File(
                        Environment.getExternalStoragePublicDirectory(
                            Environment.DIRECTORY_DOWNLOADS,
                        ),
                        "EchoTone",
                    )
                    downloadDir.mkdirs()
                    val target = uniqueLegacyFile(downloadDir, requestedName)
                    source.inputStream().use { input ->
                        target.outputStream().use { output -> input.copyTo(output) }
                    }
                    val mimeType = guessMimeType(target.name)
                    MediaScannerConnection.scanFile(
                        this,
                        arrayOf(target.absolutePath),
                        arrayOf(mimeType),
                        null,
                    )
                    mapOf(
                        "fileName" to target.name,
                        "relativePath" to
                            "${Environment.DIRECTORY_DOWNLOADS}/EchoTone/${target.name}",
                        "absolutePath" to target.absolutePath,
                        "uri" to target.toURI().toString(),
                    )
                }
                runOnUiThread { result.success(response) }
            } catch (error: SecurityException) {
                runOnUiThread {
                    result.error("PERMISSION_DENIED", "需要存储权限才能保存到下载目录", null)
                }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error(
                        "SAVE_FAILED",
                        error.message ?: "保存文件到下载目录失败",
                        null,
                    )
                }
            }
        }.start()
    }

    private fun uniqueMediaStoreName(
        resolver: android.content.ContentResolver,
        baseName: String,
        relativePath: String,
    ): String {
        val (stem, extension) = splitFileName(baseName)
        var candidate = baseName
        var index = 1
        while (mediaStoreNameExists(resolver, candidate, relativePath)) {
            candidate = "$stem ($index)$extension"
            index++
        }
        return candidate
    }

    private fun mediaStoreNameExists(
        resolver: android.content.ContentResolver,
        fileName: String,
        relativePath: String,
    ): Boolean {
        val selection =
            "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND ${MediaStore.MediaColumns.RELATIVE_PATH} = ?"
        resolver.query(
            MediaStore.Downloads.EXTERNAL_CONTENT_URI,
            arrayOf(MediaStore.MediaColumns._ID),
            selection,
            arrayOf(fileName, relativePath),
            null,
        )?.use { cursor ->
            return cursor.moveToFirst()
        }
        return false
    }

    private fun uniqueLegacyFile(directory: File, baseName: String): File {
        val (stem, extension) = splitFileName(baseName)
        var target = File(directory, baseName)
        var index = 1
        while (target.exists()) {
            target = File(directory, "$stem ($index)$extension")
            index++
        }
        return target
    }

    private fun splitFileName(fileName: String): Pair<String, String> {
        val dot = fileName.lastIndexOf('.')
        return if (dot <= 0) {
            fileName to ""
        } else {
            fileName.substring(0, dot) to fileName.substring(dot)
        }
    }

    private fun guessMimeType(fileName: String): String {
        val extension = fileName.substringAfterLast('.', "").lowercase()
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
            ?: java.net.URLConnection.guessContentTypeFromName(fileName)
            ?: "application/octet-stream"
    }

    private fun openSystemDownloads(result: MethodChannel.Result) {
        try {
            val intent = Intent(DownloadManager.ACTION_VIEW_DOWNLOADS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            result.success(true)
        } catch (error: Exception) {
            result.error("NO_DOWNLOADS_UI", "系统下载管理页面不可用", null)
        }
    }

    private fun realDisplaySize(): Pair<Int, Int> {
        val windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val point = Point()
        val display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            getDisplay()
        } else {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay
        }
        @Suppress("DEPRECATION")
        display?.getRealSize(point)
        return point.x to point.y
    }

    private fun handleControlInjection(
        call: io.flutter.plugin.common.MethodCall,
        result: io.flutter.plugin.common.MethodChannel.Result,
    ) {
        val service = RemoteControlAccessibilityService.instance
        if (service == null || !service.isReady()) {
            result.error("ACCESSIBILITY_DISABLED", "无障碍服务未开启", null)
            return
        }
        val action = call.argument<String>("action") ?: "tap"
        val eventTimestampMs = call.argument<Number>("timestampMs")?.toLong()
        val unitX = (call.argument<Number>("x")?.toFloat() ?: 0f).coerceIn(0f, 1f)
        val unitY = (call.argument<Number>("y")?.toFloat() ?: 0f).coerceIn(0f, 1f)

        // 投屏采集的是整块显示内容，注入坐标必须按完整显示区域换算；
        // 不能使用宿主 Activity 的窗口尺寸，否则分屏/系统栏会导致幅度和位置偏移。
        val (rawWidth, rawHeight) = realDisplaySize()
        val width = rawWidth.coerceAtLeast(1).toFloat()
        val height = rawHeight.coerceAtLeast(1).toFloat()
        val x = unitX * width
        val y = unitY * height

        when (action) {
            "down" -> service.beginControlStroke(x, y, eventTimestampMs)
            "tap" -> service.dispatchTap(x, y, 120)
            "move" -> {
                val previous = call.argument<Map<String, Any?>>("previous")
                val fromX = ((previous?.get("x") as? Number)?.toFloat())?.times(width)
                val fromY = ((previous?.get("y") as? Number)?.toFloat())?.times(height)
                service.continueControlStroke(
                    x,
                    y,
                    eventTimestampMs,
                    fromX = fromX,
                    fromY = fromY,
                )
            }
            "up" -> service.finishControlStroke(x, y, eventTimestampMs)
            "cancel" -> service.cancelControlStroke()
            else -> service.dispatchTap(x, y, 120)
        }
        result.success(true)
    }

    private fun captureScreenSize(
        fallbackWidth: Int,
        fallbackHeight: Int,
    ): Pair<Int, Int> {
        val (rawWidth, rawHeight) = realDisplaySize()

        if (rawWidth <= 0 || rawHeight <= 0) {
            return if (fallbackWidth > 0 && fallbackHeight > 0) {
                fallbackWidth to fallbackHeight
            } else {
                1280 to 720
            }
        }

        // 用户要求自动适配机型最高显示分辨率：优先使用真实物理显示尺寸，
        // 只做 H.264 兼容性更好的 16 像素向下对齐；若编码器不支持该尺寸，
        // ScreenMediaCodecController 会在 configure 失败后逐级缩小兜底。
        val alignedWidth = rawWidth - rawWidth % 16
        val alignedHeight = rawHeight - rawHeight % 16
        val width = if (alignedWidth >= 16) alignedWidth else rawWidth - rawWidth % 2
        val height = if (alignedHeight >= 16) alignedHeight else rawHeight - rawHeight % 2
        return width.coerceAtLeast(2) to height.coerceAtLeast(2)
    }

    private fun startCapture(
        call: io.flutter.plugin.common.MethodCall,
        result: MethodChannel.Result,
    ) {
        if (captureStartInProgress) {
            result.error(
                "SCREEN_CAPTURE_IN_PROGRESS",
                "屏幕采集正在启动，请稍候",
                null,
            )
            return
        }

        val requestedWidth = call.argument<Int>("width") ?: 1280
        val requestedHeight = call.argument<Int>("height") ?: 720
        val (captureWidth, captureHeight) =
            captureScreenSize(requestedWidth, requestedHeight)
        val fps = call.argument<Int>("fps") ?: 30
        // 高分辨率屏幕按像素量动态补足码率，同时限制上限，避免弱 Wi-Fi 下码率
        // 过高导致 TCP 排队、丢帧和关键帧风暴。
        val adaptiveBitrate = (captureWidth.toLong() * captureHeight * fps * 0.08f)
            .toLong()
            .coerceIn(16_000_000L, 20_000_000L)
        val requestedBitrate = call.argument<Int>("bitrate") ?: 16_000_000
        val bitrate = maxOf(requestedBitrate.toLong(), adaptiveBitrate).toInt()
        val resultCode = projectionResultCode
        val data = projectionData
        val existingProjection = pendingProjection

        if (
            existingProjection == null &&
            (resultCode != RESULT_OK || data == null)
        ) {
            result.error("SCREEN_CAPTURE_DENIED", "屏幕采集授权无效或已取消", null)
            return
        }
        val safeData = data

        captureStartInProgress = true
        val readyLatch = RemoteControlService.prepareCaptureReady()
        startProjectionService()

        Thread {
            val serviceReady =
                RemoteControlService.awaitCaptureReady(CAPTURE_SERVICE_READY_TIMEOUT_MS)
            runOnUiThread {
                try {
                    if (!serviceReady) {
                        throw IllegalStateException("采集前台服务启动超时，请重试")
                    }

                    val projection = existingProjection
                        ?: projectionManager.getMediaProjection(
                            resultCode,
                            requireNotNull(safeData),
                        )
                    if (projection == null) {
                        throw IllegalStateException("无法获取屏幕采集授权")
                    }
                    pendingProjection = projection
                    screenMediaCodec.prepareEncoder(
                        captureWidth,
                        captureHeight,
                        fps,
                        bitrate,
                    )
                    screenMediaCodec.attachProjection(projection)
                    result.success(
                        mapOf(
                            "width" to screenMediaCodec.actualFrameWidth,
                            "height" to screenMediaCodec.actualFrameHeight,
                        ),
                    )
                } catch (error: Exception) {
                    pendingProjection = null
                    result.error(
                        "SCREEN_CAPTURE_FAILED",
                        error.message ?: "屏幕采集启动失败",
                        null,
                    )
                } finally {
                    captureStartInProgress = false
                    RemoteControlService.clearCaptureReady(readyLatch)
                }
            }
        }.start()
    }

    private fun startProjectionService() {
        val intent = Intent(this, RemoteControlService::class.java).apply {
            action = RemoteControlService.ACTION_CAPTURE
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        installNativeCrashHandler()
        ensureNotificationChannel()
        ensureShareMessageChannel()
        ensureSystemNotificationChannel()
        pendingOpenRoute = intent?.getStringExtra(OPEN_ROUTE_EXTRA)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val route = intent.getStringExtra(OPEN_ROUTE_EXTRA)
        if (!route.isNullOrBlank()) {
            pendingOpenRoute = route
            notificationChannel?.invokeMethod("onOpenRoute", route)
        }
    }

    private fun consumeOpenRoute(): String? {
        val route = pendingOpenRoute
        pendingOpenRoute = null
        intent?.removeExtra(OPEN_ROUTE_EXTRA)
        return route
    }

    private fun installNativeCrashHandler() {
        val defaultHandler = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            try {
                val crashDir = File(filesDir, "echotone_logs").apply { mkdirs() }
                val crashFile = File(
                    crashDir,
                    "native_crash_${System.currentTimeMillis()}.txt",
                )
                crashFile.writer().use { writer ->
                    writer.write("time=${System.currentTimeMillis()}\n")
                    writer.write("thread=${thread.name}\n")
                    writer.write("device=${Build.MANUFACTURER} ${Build.MODEL}\n")
                    writer.write("android=${Build.VERSION.RELEASE} (${Build.VERSION.SDK_INT})\n")
                    throwable.printStackTrace(PrintWriter(writer))
                }
            } catch (_: Exception) {
                // 崩溃日志写入失败时仍交给系统默认处理器。
            }
            defaultHandler?.uncaughtException(thread, throwable)
        }
    }

    private fun consumeNativeCrashLogs(): String {
        return try {
            val crashDir = File(filesDir, "echotone_logs")
            val files = crashDir.listFiles { file ->
                file.isFile && file.name.startsWith("native_crash_")
            }
                ?.sortedByDescending { it.lastModified() }
                ?.take(3)
                .orEmpty()
            val text = files.mapNotNull { file ->
                runCatching { file.readText() }.getOrNull()
            }.joinToString("\n\n")
            files.forEach { file -> runCatching { file.delete() } }
            text
        } catch (_: Exception) {
            ""
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // Flutter 界面继续依据最新尺寸重建布局；尺寸变化后重新申请边缘手势排除区域。
        updateSystemGestureExclusionRects()
    }

    override fun onResume() {
        super.onResume()
        updateSystemGestureExclusionRects()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) updateSystemGestureExclusionRects()
    }

    override fun onDestroy() {
        if (gestureExclusionListenerRegistered) {
            runCatching {
                window.decorView.viewTreeObserver
                    .removeOnGlobalLayoutListener(gestureExclusionLayoutListener)
            }
            gestureExclusionListenerRegistered = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            runCatching { window.setSystemGestureExclusionRects(emptyList()) }
        }
        runCatching {
            fullscreenWifiLock?.takeIf { it.isHeld }?.release()
            fullscreenWifiLock = null
        }
        super.onDestroy()
    }

    private fun setFullscreenControl(enabled: Boolean): Boolean {
        fullscreenGestureExclusionEnabled = enabled
        runCatching {
            if (enabled) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
        runCatching {
            val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            if (enabled) {
                val lock = fullscreenWifiLock ?: wifiManager.createWifiLock(
                    WifiManager.WIFI_MODE_FULL_HIGH_PERF,
                    "echotone:fullscreen-screen",
                ).apply { setReferenceCounted(false) }
                fullscreenWifiLock = lock
                if (!lock.isHeld) lock.acquire()
            } else {
                fullscreenWifiLock?.takeIf { it.isHeld }?.release()
                fullscreenWifiLock = null
            }
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return !enabled

        val viewTreeObserver = window.decorView.viewTreeObserver
        if (enabled) {
            if (!gestureExclusionListenerRegistered) {
                viewTreeObserver.addOnGlobalLayoutListener(
                    gestureExclusionLayoutListener,
                )
                gestureExclusionListenerRegistered = true
            }
            updateSystemGestureExclusionRects()
        } else {
            if (gestureExclusionListenerRegistered) {
                runCatching {
                    viewTreeObserver.removeOnGlobalLayoutListener(
                        gestureExclusionLayoutListener,
                    )
                }
                gestureExclusionListenerRegistered = false
            }
            runCatching { window.setSystemGestureExclusionRects(emptyList()) }
        }
        return true
    }

    private fun readNavigationMode(): Map<String, Any?> {
        var navigationMode = -1
        try {
            navigationMode = Settings.Secure.getInt(
                contentResolver,
                "navigation_mode",
                -1,
            )
        } catch (_: Throwable) {
            // 部分 ROM 不暴露该安全设置，使用 MIUI/HyperOS 手势导航开关兜底。
        }

        var gestureNavigation = navigationMode == NAVIGATION_MODE_GESTURE
        if (navigationMode < 0) {
            val miuiGestureEnabled = try {
                Settings.Global.getInt(
                    contentResolver,
                    "force_fsg_nav_bar",
                    0,
                )
            } catch (_: Throwable) {
                0
            }
            gestureNavigation = miuiGestureEnabled == 1
        }

        return mapOf(
            "navigationMode" to navigationMode,
            "gestureNavigation" to gestureNavigation,
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    private fun updateSystemGestureExclusionRects() {
        if (!fullscreenGestureExclusionEnabled ||
            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return
        }
        val view = window.decorView
        val width = view.width
        val height = view.height
        if (width <= 0 || height <= 0) return

        val density = resources.displayMetrics.density
        val edgeSize = (200 * density).toInt()
            .coerceAtMost(min(width, height) / 2)
        val rects = listOf(
            Rect(0, 0, width, edgeSize),
            Rect(0, height - edgeSize, width, height),
            Rect(0, 0, edgeSize, height),
            Rect(width - edgeSize, 0, width, height),
        )
        runCatching { window.setSystemGestureExclusionRects(rects) }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(RemoteControlService.CHANNEL_ID) == null) {
            val channel = NotificationChannel(
                RemoteControlService.CHANNEL_ID,
                "EchoTone 局域网连接保活",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "保持局域网控制、分享、消息与文件传输连接的后台状态提示"
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }
    }

    private fun ensureShareMessageChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(MESSAGE_CHANNEL_ID) != null) return

        val channel = NotificationChannel(
            MESSAGE_CHANNEL_ID,
            "分享消息通知",
            NotificationManager.IMPORTANCE_DEFAULT
        ).apply {
            description = "局域网分享收到的文本或文件消息通知"
        }
        manager.createNotificationChannel(channel)
    }

    private fun ensureSystemNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(SYSTEM_CHANNEL_ID) != null) return

        val channel = NotificationChannel(
            SYSTEM_CHANNEL_ID,
            "EchoTone 系统通知",
            NotificationManager.IMPORTANCE_DEFAULT
        ).apply {
            description = "反馈处理进度、官方公告和软件内系统通知的手机系统提醒"
        }
        manager.createNotificationChannel(channel)
    }

    private fun showSystemNotification(
        id: String?,
        title: String?,
        body: String?,
        routePath: String?,
    ) {
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ActivityCompat.checkSelfPermission(
                this,
                android.Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            pendingSystemNotification =
                PendingSystemNotification(id, title, body, routePath)
            ActivityCompat.requestPermissions(
                this,
                arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
                SYSTEM_NOTIFICATION_PERMISSION_REQUEST_CODE,
            )
            return
        }
        ensureSystemNotificationChannel()
        val manager = getSystemService(NotificationManager::class.java)
        val safeTitle = title?.takeIf { it.isNotBlank() } ?: "EchoTone 系统通知"
        val safeBody = body?.takeIf { it.isNotBlank() } ?: "您有一条新的系统通知"
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            if (!routePath.isNullOrBlank()) putExtra(OPEN_ROUTE_EXTRA, routePath)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val requestCode = ((id ?: safeTitle).hashCode() and 0x7fffffff) % 100000
        val contentIntent = launchIntent?.let {
            PendingIntent.getActivity(
                this,
                requestCode,
                it,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
        }

        val notification = Notification.Builder(this, SYSTEM_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_echotone)
            .setContentTitle(safeTitle)
            .setContentText(safeBody)
            .setStyle(Notification.BigTextStyle().bigText(safeBody))
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_EVENT)
            .setPriority(Notification.PRIORITY_DEFAULT)
            .setContentIntent(contentIntent)
            .build()

        manager.notify(SYSTEM_NOTIFICATION_ID_BASE + systemNotificationId++, notification)
    }

    private fun showShareMessage(peer: String?, preview: String?) {
        ensureShareMessageChannel()
        val manager = getSystemService(NotificationManager::class.java)
        val safePeer = peer?.takeIf { it.isNotBlank() } ?: "局域网设备"
        val safePreview = preview?.takeIf { it.isNotBlank() } ?: "收到一条分享消息"

        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            putExtra(OPEN_SHARE_EXTRA, true)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val contentIntent = launchIntent?.let {
            PendingIntent.getActivity(
                this,
                0,
                it,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
        }

        val notification = Notification.Builder(this, MESSAGE_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_echotone)
            .setContentTitle("来自 $safePeer 的分享消息")
            .setContentText(safePreview)
            .setStyle(Notification.BigTextStyle().bigText(safePreview))
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setPriority(Notification.PRIORITY_DEFAULT)
            .setContentIntent(contentIntent)
            .build()

        manager.notify(MESSAGE_NOTIFICATION_ID_BASE + messageNotificationId++, notification)
    }

    private fun showFeedbackDialog(title: String, message: String, logs: String) {
        val visibleMessage = buildString {
            if (message.isNotBlank()) {
                append(message)
                append("\n\n")
            }
            append(logs.takeLast(DIALOG_LOG_LIMIT))
        }

        AlertDialog.Builder(this)
            .setTitle(title)
            .setMessage(visibleMessage)
            .setPositiveButton("反馈") { _, _ -> shareLogs(logs) }
            .setNeutralButton("复制日志") { _, _ -> copyLogs(logs) }
            .setNegativeButton("关闭", null)
            .show()
    }

    private fun copyLogs(logs: String) {
        val clipboard = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
        clipboard.setPrimaryClip(
            ClipData.newPlainText("EchoTone 运行日志", logs)
        )
    }

    private fun shareLogs(logs: String) {
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_SUBJECT, "EchoTone 问题反馈")
            putExtra(Intent.EXTRA_TEXT, logs)
        }
        startActivity(Intent.createChooser(intent, "反馈运行日志"))
    }
}
