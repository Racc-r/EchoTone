package com.qikexing.echotone

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.os.Build
import android.view.accessibility.AccessibilityEvent

/// 被控端触摸注入服务。
///
/// 普通应用不能直接向其他窗口投递 MotionEvent；远程点击/滑动通过无障碍服务的
/// `dispatchGesture` 完成。服务本身只承接手势投递，会话与事件协议由 Dart 控制会话处理。
///
/// 坐标由 Dart 侧以 0–1 归一化比例下发；这里按当前屏幕尺寸与方向换算为像素，
/// 不缓存固定分辨率，横屏、旋转与分屏随实时显示区域计算。
class RemoteControlAccessibilityService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: RemoteControlAccessibilityService? = null
            private set

        const val CHANNEL_NAME = "com.qikexing.echotone/control_injection"
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // 本服务不监听界面事件，只负责手势投递。
    }

    override fun onInterrupt() = Unit

    /// 投递一次点击（按下后抬起）。
    fun dispatchTap(x: Float, y: Float, durationMs: Long) {
        val path = Path().apply { moveTo(x, y) }
        val stroke = GestureDescription.StrokeDescription(
            path,
            0,
            durationMs.coerceAtLeast(1),
        )
        dispatchGesture(GestureDescription.Builder().addStroke(stroke).build(), null, null)
    }

    /// 投递一段滑动；`from` 到 `to` 为像素坐标。
    fun dispatchSwipe(
        fromX: Float,
        fromY: Float,
        toX: Float,
        toY: Float,
        durationMs: Long,
    ) {
        val path = Path().apply {
            moveTo(fromX, fromY)
            lineTo(toX, toY)
        }
        val stroke = GestureDescription.StrokeDescription(
            path,
            0,
            durationMs.coerceAtLeast(1),
        )
        dispatchGesture(GestureDescription.Builder().addStroke(stroke).build(), null, null)
    }

    /// 服务是否处于已连接可用状态。
    fun isReady(): Boolean = instance != null

    @Suppress("unused")
    private fun apiGuard(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
}
