package com.qikexing.echotone

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/// 前台服务骨架：承载屏幕采集、MediaCodec 帧缓冲与后台连接保活。
/// MediaProjection 授权桥接、编码码流 Socket 发送与解码纹理渲染在后续版本接入；当前维持服务生命周期与状态通知。
class RemoteControlService : Service() {
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null

    companion object {
        const val CHANNEL_ID = "echotone_remote_control"
        const val NOTIFICATION_ID = 1001
        const val ACTION_START = "com.qikexing.echotone.action.START"
        const val ACTION_STOP = "com.qikexing.echotone.action.STOP"
        const val ACTION_CAPTURE = "com.qikexing.echotone.action.CAPTURE"

        private val captureReadyLock = Any()

        @Volatile
        private var captureReadyLatch: CountDownLatch? = null

        fun prepareCaptureReady(): CountDownLatch = synchronized(captureReadyLock) {
            CountDownLatch(1).also { latch ->
                captureReadyLatch = latch
            }
        }

        fun awaitCaptureReady(timeoutMs: Long): Boolean {
            val latch = synchronized(captureReadyLock) { captureReadyLatch }
                ?: return false
            return try {
                latch.await(timeoutMs, TimeUnit.MILLISECONDS)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
                false
            }
        }

        fun clearCaptureReady(latch: CountDownLatch) {
            synchronized(captureReadyLock) {
                if (captureReadyLatch === latch) {
                    captureReadyLatch = null
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }

        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val foregroundType = if (intent?.action == ACTION_CAPTURE) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            } else {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            }
            startForeground(NOTIFICATION_ID, notification, foregroundType)
            if (intent?.action == ACTION_CAPTURE) {
                captureReadyLatch?.countDown()
            }
        } else {
            startForeground(NOTIFICATION_ID, notification)
            if (intent?.action == ACTION_CAPTURE) {
                captureReadyLatch?.countDown()
            }
        }
        acquireWifiLock()
        acquireWakeLock()
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        releaseWakeLock()
        releaseWifiLock()
        super.onDestroy()
    }

    private fun acquireWifiLock() {
        if (wifiLock?.isHeld == true) return
        val wifiManager = getSystemService(WIFI_SERVICE) as WifiManager
        wifiLock = wifiManager.createWifiLock(
            WifiManager.WIFI_MODE_FULL_HIGH_PERF,
            "echotone:lan-share"
        ).apply { setReferenceCounted(false) }
        wifiLock?.acquire()
    }

    private fun releaseWifiLock() {
        wifiLock?.takeIf { it.isHeld }?.release()
        wifiLock = null
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val powerManager = getSystemService(POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "echotone:lan-keepalive"
        ).apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseWakeLock() {
        wakeLock?.takeIf { it.isHeld }?.release()
        wakeLock = null
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        val existing = manager.getNotificationChannel(CHANNEL_ID)
        if (existing != null) return

        val channel = NotificationChannel(
            CHANNEL_ID,
            "EchoTone 局域网连接保活",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "保持局域网控制、分享、消息与文件传输连接的后台状态提示"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val contentIntent = if (launchIntent == null) {
            null
        } else {
            PendingIntent.getActivity(
                this,
                0,
                launchIntent,
                PendingIntent.FLAG_IMMUTABLE
            )
        }
        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_echotone)
            .setContentTitle("EchoTone 正在保持局域网连接")
            .setContentText("局域网控制、分享、消息与文件传输会话运行中")
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setPriority(Notification.PRIORITY_LOW)
            .setContentIntent(contentIntent)
            .build()
    }
}
