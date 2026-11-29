package com.dabeidushu.app

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors

/**
 * PDF 简化版：用安卓系统自带的 PdfRenderer 打开 PDF、把一页画成图片，不引入第三方库。
 * Dart 侧见 lib/platform/pdf_channel.dart。
 *
 * - open(path) → {id, widths, heights}（每页大小，单位是 PDF 的点）；有密码 → 错误 "password"，坏文件 → "broken"
 * - render(id, page, width) → {width, height, pixels}（RGBA，白底）
 * - renderRegion(id, page, width, l, t, r, b) → 同上，只画页面上的一块（l、t、r、b 是 0–1 的比例）：
 *   卡片阅读放大看一块时比整页渲染再裁清楚、省内存
 * - close(id)
 *
 * PdfRenderer 同一时间只能打开一页，渲染都放在同一个后台线程里排队做，不卡界面。
 */
class PdfChannel(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "dabeidushu/pdf")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val docs = HashMap<Int, Pair<ParcelFileDescriptor, PdfRenderer>>()
    private var nextId = 1

    init {
        channel.setMethodCallHandler { call, result ->
            fun done(block: () -> Any?) {
                worker.execute {
                    try {
                        val v = block()
                        main.post { result.success(v) }
                    } catch (e: SecurityException) {
                        main.post { result.error("password", e.message, null) }
                    } catch (e: Throwable) {
                        main.post { result.error("broken", e.message, null) }
                    }
                }
            }
            when (call.method) {
                "open" -> {
                    val path = call.argument<String>("path") ?: return@setMethodCallHandler result.error("broken", "no path", null)
                    done { open(path) }
                }
                "render" -> {
                    val id = call.argument<Int>("id") ?: 0
                    val page = call.argument<Int>("page") ?: 0
                    val width = call.argument<Int>("width") ?: 1080
                    done { render(id, page, width) }
                }
                "renderRegion" -> {
                    val id = call.argument<Int>("id") ?: 0
                    val page = call.argument<Int>("page") ?: 0
                    val width = call.argument<Int>("width") ?: 1080
                    val l = call.argument<Double>("l") ?: 0.0
                    val t = call.argument<Double>("t") ?: 0.0
                    val r = call.argument<Double>("r") ?: 1.0
                    val b = call.argument<Double>("b") ?: 1.0
                    done { renderRegion(id, page, width, l, t, r, b) }
                }
                "close" -> {
                    val id = call.argument<Int>("id") ?: 0
                    done { close(id); null }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun open(path: String): Map<String, Any> {
        val fd = ParcelFileDescriptor.open(File(path), ParcelFileDescriptor.MODE_READ_ONLY)
        val renderer = try {
            PdfRenderer(fd)
        } catch (e: Throwable) {
            fd.close()
            throw e
        }
        val widths = ArrayList<Int>(renderer.pageCount)
        val heights = ArrayList<Int>(renderer.pageCount)
        for (i in 0 until renderer.pageCount) {
            renderer.openPage(i).use {
                widths.add(it.width)
                heights.add(it.height)
            }
        }
        val id = nextId++
        docs[id] = fd to renderer
        return mapOf("id" to id, "widths" to widths, "heights" to heights)
    }

    private fun render(id: Int, index: Int, width: Int): Map<String, Any> {
        val renderer = docs[id]?.second ?: throw IllegalStateException("closed")
        renderer.openPage(index).use { page ->
            val w = width.coerceIn(16, 4096)
            val h = (w.toLong() * page.height / page.width.coerceAtLeast(1)).toInt().coerceIn(16, 8192)
            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            bitmap.eraseColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            // ARGB_8888 在内存里的字节顺序就是 R、G、B、A
            val buffer = ByteBuffer.allocate(bitmap.byteCount)
            bitmap.copyPixelsToBuffer(buffer)
            bitmap.recycle()
            return mapOf("width" to w, "height" to h, "pixels" to buffer.array())
        }
    }

    private fun renderRegion(
        id: Int, index: Int, width: Int,
        l: Double, t: Double, r: Double, b: Double,
    ): Map<String, Any> {
        val renderer = docs[id]?.second ?: throw IllegalStateException("closed")
        renderer.openPage(index).use { page ->
            val pw = page.width.toDouble()
            val ph = page.height.toDouble()
            val rw = ((r - l) * pw).coerceAtLeast(1.0)
            val rh = ((b - t) * ph).coerceAtLeast(1.0)
            val w = width.coerceIn(16, 4096)
            val scale = w / rw
            val h = (rh * scale).toInt().coerceIn(16, 8192)
            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            bitmap.eraseColor(Color.WHITE)
            // 页面坐标（点）→ 位图像素：先把这一块的左上角挪到原点，再放大
            val matrix = Matrix()
            matrix.postTranslate((-l * pw).toFloat(), (-t * ph).toFloat())
            matrix.postScale(scale.toFloat(), scale.toFloat())
            page.render(bitmap, null, matrix, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            val buffer = ByteBuffer.allocate(bitmap.byteCount)
            bitmap.copyPixelsToBuffer(buffer)
            bitmap.recycle()
            return mapOf("width" to w, "height" to h, "pixels" to buffer.array())
        }
    }

    private fun close(id: Int) {
        val (fd, renderer) = docs.remove(id) ?: return
        renderer.close()
        fd.close()
    }

    fun dispose() {
        worker.execute {
            for (id in docs.keys.toList()) close(id)
        }
        worker.shutdown()
    }
}
