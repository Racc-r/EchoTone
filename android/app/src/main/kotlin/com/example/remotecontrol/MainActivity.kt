package com.example.remotecontrol

import android.app.AlertDialog
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.provider.Settings
import android.telephony.TelephonyManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private companion object {
        const val BUG_CHANNEL = "com.example.remotecontrol/bug_report"
        const val SERVICE_CHANNEL = "com.example.remotecontrol/service"
        const val DEVICE_CHANNEL = "com.example.remotecontrol/device_info"
        const val NOTIFICATION_CHANNEL = "com.example.remotecontrol/notification"
        const val WIFI_CHANNEL = "com.example.remotecontrol/wifi_multicast"
        const val SCREEN_MEDIA_CHANNEL = "com.example.remotecontrol/screen_media"
        const val MESSAGE_CHANNEL_ID = "echotone_share_messages"
        const val MESSAGE_NOTIFICATION_ID_BASE = 2002
        const val OPEN_SHARE_EXTRA = "open_share"
        const val DIALOG_LOG_LIMIT = 6000
    }

    private var messageNotificationId = 0
    private var multicastLock: WifiManager.MulticastLock? = null
    private val screenMediaCodec = ScreenMediaCodecController(this)

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)

        MethodChannel(engine.dartExecutor.binaryMessenger, BUG_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "showFeedback" -> {
                    val title = call.argument<String>("title") ?: "遇到问题？"
                    val message = call.argument<String>("message").orEmpty()
                    val logs = call.argument<String>("logs").orEmpty()
                    runOnUiThread { showFeedbackDialog(title, message, logs) }
                    result.success(true)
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

        MethodChannel(engine.dartExecutor.binaryMessenger, SERVICE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startService" -> {
                    val intent = Intent(this, RemoteControlService::class.java).apply {
                        action = RemoteControlService.ACTION_START
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(true)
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

        MethodChannel(engine.dartExecutor.binaryMessenger, NOTIFICATION_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "showShareMessage" -> {
                    showShareMessage(
                        peer = call.argument<String>("peer"),
                        preview = call.argument<String>("preview"),
                    )
                    result.success(true)
                }
                "initialOpenShare" -> {
                    result.success(intent?.getBooleanExtra(OPEN_SHARE_EXTRA, false) == true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(engine.dartExecutor.binaryMessenger, SCREEN_MEDIA_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startCapture" -> {
                    val width = call.argument<Int>("width") ?: 1280
                    val height = call.argument<Int>("height") ?: 720
                    val fps = call.argument<Int>("fps") ?: 30
                    val bitrate = call.argument<Int>("bitrate") ?: 4_000_000
                    screenMediaCodec.prepareEncoder(width, height, fps, bitrate)
                    result.success(true)
                }
                "stopCapture" -> {
                    screenMediaCodec.stopEncoder()
                    result.success(true)
                }
                "prepareDecoder" -> result.success(true)
                "releaseDecoder" -> {
                    screenMediaCodec.releaseDecoder()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ensureNotificationChannel()
        ensureShareMessageChannel()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // Flutter 界面继续依据最新尺寸重建布局；这里保留原生生命周期钩子，供后续独占资源焦点切换使用。
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(RemoteControlService.CHANNEL_ID) == null) {
            val channel = NotificationChannel(
                RemoteControlService.CHANNEL_ID,
                "同频 EchoTone 后台分享",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "保持局域网分享与远程连接的后台状态提示"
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
            ClipData.newPlainText("同频 EchoTone 运行日志", logs)
        )
    }

    private fun shareLogs(logs: String) {
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_SUBJECT, "同频 EchoTone 问题反馈")
            putExtra(Intent.EXTRA_TEXT, logs)
        }
        startActivity(Intent.createChooser(intent, "反馈运行日志"))
    }
}
