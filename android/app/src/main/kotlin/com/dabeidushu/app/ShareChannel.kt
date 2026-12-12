package com.dabeidushu.app

import android.annotation.TargetApi
import android.app.Activity
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 保存和分享（Dart 侧见 lib/platform/share_channel.dart）：
 * 笔记卡片图片存进相册（图片/大备读书），笔记导出的 Markdown 存进下载（下载/大备读书），
 * 再用系统分享发给微信等 App。用系统的 MediaStore，安卓 10 及以上不需要存储权限；更早的系统返回 null。
 * 书架里的书：导出时复制进用户选的文件夹（writeToFolder），分享时经 SharedFileProvider 直接发（shareFile）。
 */
class ShareChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "dabeidushu/share")

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "save" -> {
                        val path = call.argument<String>("path")!!
                        val name = call.argument<String>("name")!!
                        val mime = call.argument<String>("mime") ?: "application/octet-stream"
                        val image = call.argument<Boolean>("image") ?: false
                        if (Build.VERSION.SDK_INT < 29) {
                            result.success(null)
                        } else {
                            // 备份文件可能有几百 MB：在后台线程里复制，不卡界面
                            Thread {
                                val uri = try {
                                    save(path, name, mime, image)
                                } catch (e: Exception) {
                                    null
                                }
                                activity.runOnUiThread { result.success(uri?.toString()) }
                            }.start()
                        }
                    }
                    // 用浏览器打开下载地址（检查更新发现新版本时）；只接受 https
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        val ok = url.startsWith("https://") && try {
                            activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                            true
                        } catch (e: Exception) {
                            false
                        }
                        result.success(ok)
                    }
                    "share" -> {
                        val uri = Uri.parse(call.argument<String>("uri")!!)
                        val mime = call.argument<String>("mime") ?: "*/*"
                        val title = call.argument<String>("title") ?: ""
                        send(uri, mime, title)
                        result.success(true)
                    }
                    // 分享书籍：文件在缓存目录的 share/ 里，经 SharedFileProvider 给对方 App 一个只读地址
                    "shareFile" -> {
                        val file = File(call.argument<String>("path")!!)
                        val mime = call.argument<String>("mime") ?: "*/*"
                        val title = call.argument<String>("title") ?: ""
                        val shareDir = File(activity.cacheDir, SharedFileProvider.DIR).canonicalFile
                        if (file.canonicalFile.parentFile != shareDir || !file.isFile) {
                            result.error("bad_path", "文件不在分享文件夹里", null)
                        } else {
                            send(SharedFileProvider.uriFor(activity.packageName, file), mime, title)
                            result.success(true)
                        }
                    }
                    // 导出书籍：复制进用户用文件夹选择器选的文件夹，返回复制成功了几个
                    "writeToFolder" -> {
                        val tree = Uri.parse(call.argument<String>("tree")!!)
                        val files = call.argument<List<Map<String, String>>>("files") ?: emptyList()
                        Thread {
                            val n = writeToFolder(tree, files)
                            activity.runOnUiThread { result.success(n) }
                        }.start()
                    }
                    // 翻译：交给手机里能"处理文字"的应用（翻译软件），没有时试试系统的"翻译"
                    "translate" -> {
                        val text = call.argument<String>("text")!!
                        val title = call.argument<String>("title") ?: ""
                        val pm = activity.packageManager
                        val process = Intent(Intent.ACTION_PROCESS_TEXT).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_PROCESS_TEXT, text)
                            putExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, true)
                        }
                        @Suppress("DEPRECATION")
                        val handlers = pm.queryIntentActivities(process, 0)
                            .filter { it.activityInfo.packageName != activity.packageName }
                        if (handlers.isNotEmpty()) {
                            activity.startActivity(Intent.createChooser(process, title))
                            result.success(true)
                        } else {
                            val translate = Intent("android.intent.action.TRANSLATE").apply {
                                putExtra(Intent.EXTRA_TEXT, text)
                            }
                            @Suppress("DEPRECATION")
                            if (pm.queryIntentActivities(translate, 0).isNotEmpty()) {
                                activity.startActivity(translate)
                                result.success(true)
                            } else {
                                result.success(false)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("failed", e.message, null)
            }
        }
    }

    /** 系统分享面板 */
    private fun send(uri: Uri, mime: String, title: String) {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            // 读文件的权限要随着分享面板一起交给对方 App（ClipData 才能带过去）
            clipData = ClipData.newRawUri("", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(send, title).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        activity.startActivity(chooser)
    }

    /**
     * 把文件复制进文件夹选择器选的文件夹（ACTION_OPEN_DOCUMENT_TREE 给的地址），返回成功了几个。
     * 某一个失败（空间不够、文件夹不让写）时删掉写了一半的那个，接着复制下一个。
     */
    private fun writeToFolder(tree: Uri, files: List<Map<String, String>>): Int {
        val resolver = activity.contentResolver
        val parent = try {
            DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        } catch (e: Exception) {
            return 0
        }
        var n = 0
        for (f in files) {
            val path = f["path"] ?: continue
            val name = f["name"] ?: continue
            val mime = f["mime"] ?: "application/octet-stream"
            var doc: Uri? = null
            try {
                doc = DocumentsContract.createDocument(resolver, parent, mime, name) ?: continue
                resolver.openOutputStream(doc)?.use { out ->
                    File(path).inputStream().use { input -> input.copyTo(out, 1 shl 16) }
                } ?: throw java.io.IOException("打不开输出流")
                n++
            } catch (e: Exception) {
                if (doc != null) {
                    try {
                        DocumentsContract.deleteDocument(resolver, doc)
                    } catch (ignored: Exception) {
                    }
                }
            }
        }
        return n
    }

    /** 存进 图片/大备读书 或 下载/大备读书，返回 content:// 地址 */
    @TargetApi(29)
    private fun save(path: String, name: String, mime: String, image: Boolean): Uri? {
        val resolver = activity.contentResolver
        val collection = if (image) {
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        } else {
            MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        }
        val dir = if (image) Environment.DIRECTORY_PICTURES else Environment.DIRECTORY_DOWNLOADS
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, "$dir/大备读书")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(collection, values) ?: return null
        try {
            resolver.openOutputStream(uri)?.use { out ->
                File(path).inputStream().use { input -> input.copyTo(out, 1 shl 16) }
            } ?: throw java.io.IOException("打不开输出流")
        } catch (e: Exception) {
            // 写到一半失败（空间不够等）：删掉这个没写完的文件
            resolver.delete(uri, null, null)
            throw e
        }
        val done = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
        resolver.update(uri, done, null, null)
        return uri
    }
}
