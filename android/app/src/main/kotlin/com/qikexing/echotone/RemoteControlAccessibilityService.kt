package com.qikexing.echotone

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.os.Build
import android.os.SystemClock
import android.util.Log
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
        private const val TAG = "EchoToneControlInjection"
    }

    private var activeStroke: GestureDescription.StrokeDescription? = null
    private var activeStrokeToken = 0L
    private var gestureStartUptimeMs = 0L
    private var lastScheduledEndMs = 0L
    private var lastEventEpochMs = 0L
    private var lastX = 0f
    private var lastY = 0f
    private var fallbackTapDispatched = false
    private var fallbackSwipeDispatched = false

    private val continuousStrokeSupported =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O

    private fun createStrokeCallback(token: Long): GestureResultCallback {
        return object : GestureResultCallback() {
            override fun onCancelled(gestureDescription: GestureDescription?) {
                // 连续笔画的中间段可能被系统回调取消；只有当前 token 仍是
                // 活动笔画时才清理，避免把后续 continueStroke 误判为失效。
                if (activeStrokeToken == token) {
                    activeStroke = null
                }
            }
        }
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

    /// 开始一次连续拖动。后续 move/up 会通过 continueStroke 接到同一条笔画上，
    /// 避免每个移动事件都被系统识别成一次独立点击或滑动。
    fun beginControlStroke(x: Float, y: Float, eventTimestampMs: Long?) {
        lastX = x
        lastY = y
        lastEventEpochMs = eventTimestampMs ?: System.currentTimeMillis()

        fallbackTapDispatched = false
        fallbackSwipeDispatched = false

        if (!continuousStrokeSupported) {
            dispatchTap(x, y, 120)
            fallbackTapDispatched = true
            return
        }

        val now = SystemClock.uptimeMillis()
        gestureStartUptimeMs = now
        lastScheduledEndMs = 1L
        val path = Path().apply { moveTo(x, y) }
        val stroke = GestureDescription.StrokeDescription(path, 0L, 1L, true)
        val token = ++activeStrokeToken
        activeStroke = stroke

        val dispatched = runCatching {
            dispatchGesture(
                GestureDescription.Builder().addStroke(stroke).build(),
                createStrokeCallback(token),
                null,
            )
        }.getOrElse { error ->
            Log.w(TAG, "开始连续触控笔画失败，回退为独立点击", error)
            false
        }
        if (!dispatched) {
            if (activeStrokeToken == token) activeStroke = null
            dispatchTap(x, y, 120)
            fallbackTapDispatched = true
        }
    }

    /// 延续当前拖动到新的坐标。
    fun continueControlStroke(
        x: Float,
        y: Float,
        eventTimestampMs: Long?,
        fromX: Float? = null,
        fromY: Float? = null,
    ) {
        val previous = activeStroke
        if (!continuousStrokeSupported || previous == null) {
            dispatchSwipe(fromX ?: lastX, fromY ?: lastY, x, y, 80)
            fallbackSwipeDispatched = true
            lastX = x
            lastY = y
            return
        }

        // continueStroke 的 startTime 相对于本次新 gesture 的投递时间，而不是
        // 最初按下的时间。按剩余排队时间计算，避免拖动越久越延迟。
        val elapsed = (SystemClock.uptimeMillis() - gestureStartUptimeMs).coerceAtLeast(0L)
        val start = (lastScheduledEndMs - elapsed).coerceAtLeast(0L)
        val eventNow = eventTimestampMs ?: System.currentTimeMillis()
        val duration = (eventNow - lastEventEpochMs).coerceIn(8L, 48L)
        lastEventEpochMs = eventNow

        // continueStroke 要求新路径起点与上一段终点一致，因此连续笔画必须
        // 使用服务内记录的最后坐标；协议中的 previous 仅用于无活动笔画时的回退。
        val path = Path().apply {
            moveTo(lastX, lastY)
            lineTo(x, y)
        }
        val nextStroke = previous.continueStroke(path, start, duration, true)
        val token = ++activeStrokeToken
        // 必须把活动笔画推进到最新的 continuation；否则后续移动都会从
        // 最初的笔画分叉，导致拖动丢段/幅度不对应。
        activeStroke = nextStroke

        val dispatched = runCatching {
            dispatchGesture(
                GestureDescription.Builder().addStroke(nextStroke).build(),
                createStrokeCallback(token),
                null,
            )
        }.getOrElse { error ->
            Log.w(TAG, "延续连续触控笔画失败，回退为独立滑动", error)
            false
        }
        if (!dispatched) {
            if (activeStrokeToken == token) activeStroke = null
            dispatchSwipe(lastX, lastY, x, y, 80)
            fallbackSwipeDispatched = true
        }

        lastScheduledEndMs = elapsed + start + duration
        lastX = x
        lastY = y
    }

    /// 结束当前连续拖动。
    fun finishControlStroke(x: Float, y: Float, eventTimestampMs: Long?) {
        val previous = activeStroke
        if (!continuousStrokeSupported || previous == null) {
            if (!fallbackTapDispatched && !fallbackSwipeDispatched) {
                dispatchTap(x, y, 60)
            }
            fallbackTapDispatched = false
            fallbackSwipeDispatched = false
            lastX = x
            lastY = y
            return
        }

        val elapsed = (SystemClock.uptimeMillis() - gestureStartUptimeMs).coerceAtLeast(0L)
        val start = (lastScheduledEndMs - elapsed).coerceAtLeast(0L)
        val eventNow = eventTimestampMs ?: System.currentTimeMillis()
        val duration = (eventNow - lastEventEpochMs).coerceIn(16L, 80L)

        val path = Path().apply {
            moveTo(lastX, lastY)
            lineTo(x, y)
        }
        val finalStroke = previous.continueStroke(path, start, duration, false)
        val token = ++activeStrokeToken
        activeStroke = null

        val dispatched = runCatching {
            dispatchGesture(
                GestureDescription.Builder().addStroke(finalStroke).build(),
                createStrokeCallback(token),
                null,
            )
        }.getOrElse { error ->
            Log.w(TAG, "结束连续触控笔画失败，回退为独立点击", error)
            false
        }
        if (!dispatched) {
            dispatchTap(x, y, 60)
        }

        lastScheduledEndMs = elapsed + start + duration
        lastX = x
        lastY = y
        fallbackTapDispatched = false
        fallbackSwipeDispatched = false
    }

    fun cancelControlStroke() {
        activeStrokeToken++
        activeStroke = null
        fallbackTapDispatched = false
        fallbackSwipeDispatched = false
    }

    /// 服务是否处于已连接可用状态。
    fun isReady(): Boolean = instance != null

    @Suppress("unused")
    private fun apiGuard(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
}
