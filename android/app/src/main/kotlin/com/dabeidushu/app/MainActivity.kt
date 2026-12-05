package com.dabeidushu.app

import android.content.Intent
import android.os.Bundle
import android.os.StatFs
import android.view.KeyEvent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// 继承 AudioServiceActivity：听书的后台播放服务（audio_service）需要和界面共用同一个 FlutterEngine。
class MainActivity : AudioServiceActivity() {
    private var importChannel: ImportChannel? = null
    private var readerChannel: ReaderChannel? = null
    private var shareChannel: ShareChannel? = null
    private var pdfChannel: PdfChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // 平台信息通道（Dart 侧见 lib/platform/platform_info.dart）
        MethodChannel(messenger, "dabeidushu/platform").setMethodCallHandler { call, result ->
            when (call.method) {
                // 存储还剩多少空间（导入前检查）
                "freeSpace" -> {
                    val path = call.arguments as? String ?: filesDir.path
                    try {
                        result.success(StatFs(path).availableBytes)
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                // 系统现在用多粗的字（HyperOS"字体粗细"、"粗体文字"），App 的字跟着走
                "systemFontWeight" -> result.success(SystemFontWeight.detect(this))
                else -> result.notImplemented()
            }
        }
        // 书籍导入通道（Dart 侧见 lib/platform/import_channel.dart）
        importChannel = ImportChannel(this, messenger)
        // 阅读页通道：音量键翻页、屏幕常亮、电量、刷新率实验
        readerChannel = ReaderChannel(this, messenger)
        // 保存和分享：笔记卡片存相册、笔记导出 Markdown
        shareChannel = ShareChannel(this, messenger)
        // PDF 简化版：系统自带的 PdfRenderer 渲染页面
        pdfChannel?.dispose()
        pdfChannel = PdfChannel(messenger)
    }

    override fun onDestroy() {
        pdfChannel?.dispose()
        pdfChannel = null
        super.onDestroy()
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (readerChannel?.onKey(event) == true) return true
        return super.dispatchKeyEvent(event)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        preferHighestRefreshRate()
        // 从最近任务恢复时，系统会把当初的"用其他应用打开"再投递一次，不能重复导入
        val fromHistory = (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (savedInstanceState == null && !fromHistory) importChannel?.handleIntent(intent)
    }

    // 请求屏幕最高刷新率（比如 120 Hz），翻页动画才能跟上。
    // 只选同分辨率的模式；系统设置里如果把刷新率锁在 60 Hz，以系统设置为准。
    private fun preferHighestRefreshRate() {
        @Suppress("DEPRECATION")
        val display = windowManager.defaultDisplay
        val current = display.mode
        val best = display.supportedModes
            .filter { it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight }
            .maxByOrNull { it.refreshRate } ?: return
        val attrs = window.attributes
        attrs.preferredDisplayModeId = best.modeId
        attrs.preferredRefreshRate = best.refreshRate
        window.attributes = attrs
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        importChannel?.handleIntent(intent)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (importChannel?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (importChannel?.onRequestPermissionsResult(requestCode) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
