package com.dabeidushu.app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.content.Context
import android.os.BatteryManager
import android.os.Build
import android.view.KeyEvent
import android.view.Surface
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * 阅读页用到的安卓功能（Dart 侧见 lib/platform/reader_platform.dart）：
 * 音量键翻页、屏幕常亮、电量、刷新率实验。
 */
class ReaderChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "dabeidushu/reader")

    /** 阅读页打开并且设置里开了音量键翻页时为 true */
    private var volumePaging = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setKeepScreenOn" -> {
                    if (call.arguments == true) {
                        activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                "setVolumePaging" -> {
                    volumePaging = call.arguments == true
                    result.success(null)
                }
                "battery" -> {
                    val bm = activity.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
                    result.success(
                        mapOf(
                            "level" to bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY),
                            "charging" to bm.isCharging,
                        )
                    )
                }
                "setFrameRateMode" -> result.success(applyFrameRateMode((call.arguments as? Int) ?: 0))
                // 听书引导：打开本应用的设置页（省电策略、自启动在这里），或者系统的"文字转语音"设置
                "openAppSettings" -> result.success(
                    openSettings(
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                            .setData(Uri.fromParts("package", activity.packageName, null))
                    )
                )
                "openTtsSettings" -> result.success(
                    openSettings(Intent("com.android.settings.TTS_SETTINGS"))
                        || openSettings(Intent(Settings.ACTION_SETTINGS))
                )
                else -> result.notImplemented()
            }
        }
    }

    /**
     * 音量键：阅读页开着音量键翻页时，按下发给 Dart 翻页，并吃掉按键（不调音量）。
     * 返回 true 表示已处理。长按会连续收到按下事件，连续翻页。
     */
    fun onKey(event: KeyEvent): Boolean {
        if (!volumePaging) return false
        val dir = when (event.keyCode) {
            KeyEvent.KEYCODE_VOLUME_DOWN -> 1
            KeyEvent.KEYCODE_VOLUME_UP -> -1
            else -> return false
        }
        if (event.action == KeyEvent.ACTION_DOWN) channel.invokeMethod("volumeKey", dir)
        return true
    }

    /**
     * 请求高刷新率的几种方式（不同厂商的系统对 120 Hz 的处理不一样，保留几种以便对比）：
     * 0 = 只用启动时的 preferredDisplayModeId（默认；从 2 切回 0 时重启 App 才完全恢复）
     * 1 = 另外对 Flutter 的 SurfaceView 调 Surface.setFrameRate（安卓 11+）
     * 2 = 另外对 Flutter 的视图调 View.setRequestedFrameRate（安卓 15+）
     * 返回实际做了什么（调试用）。
     */
    private fun applyFrameRateMode(mode: Int): String {
        @Suppress("DEPRECATION")
        val display = activity.windowManager.defaultDisplay
        val max = display.supportedModes.maxOfOrNull { it.refreshRate } ?: display.refreshRate
        val surfaceView = findSurfaceView(activity.window.decorView)
        val done = mutableListOf<String>()
        when (mode) {
            1 -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && surfaceView != null) {
                val surface = surfaceView.holder.surface
                if (surface.isValid) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        surface.setFrameRate(max, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT, Surface.CHANGE_FRAME_RATE_ALWAYS)
                    } else {
                        surface.setFrameRate(max, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT)
                    }
                    done.add("Surface.setFrameRate(${max.toInt()})")
                }
            }
            2 -> if (Build.VERSION.SDK_INT >= 35) {
                surfaceView?.setRequestedFrameRate(max)
                (surfaceView?.parent as? View)?.setRequestedFrameRate(max)
                done.add("View.setRequestedFrameRate(${max.toInt()})")
            }
            else -> {
                // 恢复：Surface 的帧率请求设为"无偏好"（0）；View 的请求不动，重启 App 后完全恢复
                val surface = surfaceView?.holder?.surface
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && surface != null && surface.isValid) {
                    surface.setFrameRate(0f, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT)
                }
            }
        }
        if (surfaceView == null) done.add("没找到 SurfaceView")
        return if (done.isEmpty()) "只用 preferredDisplayModeId（安卓 ${Build.VERSION.SDK_INT}）" else done.joinToString("；")
    }

    private fun findSurfaceView(v: View): SurfaceView? {
        if (v is SurfaceView) return v
        if (v is ViewGroup) {
            for (i in 0 until v.childCount) {
                findSurfaceView(v.getChildAt(i))?.let { return it }
            }
        }
        return null
    }

    /// 打开系统设置页；手机上没有这一页时返回 false。
    private fun openSettings(intent: Intent): Boolean = try {
        activity.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (e: ActivityNotFoundException) {
        false
    } catch (e: SecurityException) {
        false
    }
}
