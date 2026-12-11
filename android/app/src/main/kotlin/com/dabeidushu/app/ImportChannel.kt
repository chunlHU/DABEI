package com.dabeidushu.app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.Inet4Address
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * 书籍导入通道（Dart 侧见 lib/platform/import_channel.dart）。
 *
 * - 系统文件选择器（ACTION_OPEN_DOCUMENT，多选），不需要任何存储权限
 * - 接收"用其他应用打开" / 分享过来的文件（微信、QQ、文件管理器、浏览器下载）
 * - 按字节范围读取（算指纹）、以流的方式复制到 App 私有目录并报告进度
 * - 扫描书籍：用户同意"所有文件访问权限"后由 Dart 直接读手机存储；不同意时选一个文件夹（系统文件夹选择器），
 *   这里把文件夹里的书列出来
 */
class ImportChannel(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "dabeidushu/import")
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val pending = mutableListOf<String>()
    private val cancelled = ConcurrentHashMap.newKeySet<String>()
    private var pickResult: MethodChannel.Result? = null
    /** 选头像图片（我的形象） */
    private var imageResult: MethodChannel.Result? = null
    /** 一次选几张图片（书架语录的轮播背景） */
    private var imagesResult: MethodChannel.Result? = null
    /** 选备份文件（数据与存储 → 从备份恢复） */
    private var backupResult: MethodChannel.Result? = null
    /** 选一个文件夹扫描书籍 */
    private var folderResult: MethodChannel.Result? = null
    /** 申请"所有文件访问权限"（从系统设置页回来时告诉 Dart 结果） */
    private var storageResult: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickFiles" -> pickFiles(result)
            "pickImage" -> pickImage(result)
            "pickImages" -> pickImages(call.argument<Int>("max") ?: 9, result)
            "pickBackup" -> pickBackup(result)
            "pickFont" -> pickFont(result)
            "takePendingUris" -> {
                result.success(pending.toList())
                pending.clear()
            }
            "queryMeta" -> background(result) { queryMeta(Uri.parse(call.argument<String>("uri")!!)) }
            "readRange" -> background(result) {
                readRange(
                    Uri.parse(call.argument<String>("uri")!!),
                    call.argument<Number>("offset")!!.toLong(),
                    call.argument<Int>("length")!!,
                )
            }
            "copyTo" -> background(result) {
                copyTo(
                    Uri.parse(call.argument<String>("uri")!!),
                    call.argument<String>("path")!!,
                    call.argument<String>("taskId")!!,
                )
            }
            "lanAddresses" -> result.success(lanAddresses())
            "onWifi" -> result.success(onWifi())
            "storageAccess" -> result.success(
                mapOf(
                    "granted" to hasStorageAccess(),
                    "root" to Environment.getExternalStorageDirectory().path,
                ),
            )
            "requestStorageAccess" -> requestStorageAccess(result)
            "pickFolder" -> pickFolder(result)
            "listFolder" -> background(result) {
                listFolder(
                    Uri.parse(call.argument<String>("uri")!!),
                    call.argument<List<String>>("extensions")!!.toSet(),
                )
            }
            "cancelCopy" -> {
                cancelled.add(call.argument<String>("taskId")!!)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("import_failed", e.message ?: e.toString(), null) }
            }
        }
    }

    // ---------------- 选择文件 ----------------

    private fun pickFiles(result: MethodChannel.Result) {
        if (pickResult != null) {
            result.error("busy", "文件选择器已经打开", null)
            return
        }
        pickResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                // TXT、EPUB、MOBI / AZW3、PDF；AZW3 多数没有登记类型，按 octet-stream 来。
                // zip 压缩包解开后导入里面的书；RAR / 7z 也让选，选了告诉用户改用 zip
                arrayOf(
                    "text/plain",
                    "application/epub+zip",
                    "application/x-mobipocket-ebook",
                    "application/vnd.amazon.ebook",
                    "application/vnd.amazon.mobi8-ebook",
                    "application/pdf",
                    "application/zip",
                    "application/x-zip-compressed",
                    "application/vnd.rar",
                    "application/x-rar-compressed",
                    "application/x-7z-compressed",
                    "application/octet-stream",
                ),
            )
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        try {
            activity.startActivityForResult(intent, REQUEST_PICK)
        } catch (e: Exception) {
            pickResult = null
            result.error("no_picker", e.message, null)
        }
    }

    /**
     * 选一张图片做头像（我的形象）：安卓 13 起用系统照片选择器，以前的版本用文件选择器，都不需要权限。
     * 返回图片的 content:// 地址，取消时为 null；Dart 侧马上复制到 App 私有目录。
     */
    private fun pickImage(result: MethodChannel.Result) {
        if (imageResult != null) {
            result.error("busy", "图片选择器已经打开", null)
            return
        }
        imageResult = result
        val intent = if (Build.VERSION.SDK_INT >= 33) {
            Intent(MediaStore.ACTION_PICK_IMAGES).apply { type = "image/*" }
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
            }
        }
        try {
            activity.startActivityForResult(intent, REQUEST_IMAGE)
        } catch (e: Exception) {
            imageResult = null
            result.error("no_picker", e.message, null)
        }
    }

    /**
     * 一次选几张图片（最多 [max] 张）：安卓 13 起用系统照片选择器，以前的版本用文件选择器多选，都不需要权限。
     * 返回 content:// 地址的列表（取消时是空列表）；Dart 侧马上复制到 App 私有目录。
     */
    private fun pickImages(max: Int, result: MethodChannel.Result) {
        if (imagesResult != null) {
            result.error("busy", "图片选择器已经打开", null)
            return
        }
        imagesResult = result
        val intent = if (Build.VERSION.SDK_INT >= 33) {
            Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                type = "image/*"
                // 只能填 2 到系统上限之间的数：填 1 时选择器会报错（一张就是单选）
                val limit = minOf(max, MediaStore.getPickImagesMaxLimit())
                if (limit > 1) putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, limit)
            }
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, max > 1)
            }
        }
        try {
            activity.startActivityForResult(intent, REQUEST_IMAGES)
        } catch (e: Exception) {
            imagesResult = null
            result.error("no_picker", e.message, null)
        }
    }

    /**
     * 选一个备份文件（zip，单选）：返回 content:// 地址，取消时为 null。不需要存储权限。
     * 有的文件管理器把 zip 登记成 octet-stream，两种都列出来。
     */
    private fun pickBackup(result: MethodChannel.Result) {
        if (backupResult != null) {
            result.error("busy", "文件选择器已经打开", null)
            return
        }
        backupResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("application/zip", "application/x-zip-compressed", "application/octet-stream"),
            )
        }
        try {
            activity.startActivityForResult(intent, REQUEST_BACKUP)
        } catch (e: Exception) {
            backupResult = null
            result.error("no_picker", e.message, null)
        }
    }

    /**
     * 选一个字体文件（TTF / OTF / TTC，单选）：返回 content:// 地址，取消时为 null。
     * 文件管理器给字体登记的类型五花八门（font/ttf、application/x-font-ttf、octet-stream……），
     * 所以不按类型筛，选回来由 Dart 看文件头判断是不是字体。和选备份共用一个结果槽。
     */
    private fun pickFont(result: MethodChannel.Result) {
        if (backupResult != null) {
            result.error("busy", "文件选择器已经打开", null)
            return
        }
        backupResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        try {
            activity.startActivityForResult(intent, REQUEST_BACKUP)
        } catch (e: Exception) {
            backupResult = null
            result.error("no_picker", e.message, null)
        }
    }

    // ---------------- 扫描书籍 ----------------

    /** 能不能直接读手机存储：安卓 11 起看"所有文件访问权限"，以前看"读取存储"权限 */
    private fun hasStorageAccess(): Boolean =
        if (Build.VERSION.SDK_INT >= 30) {
            Environment.isExternalStorageManager()
        } else {
            activity.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED
        }

    /**
     * 申请读手机存储：安卓 11 起打开系统设置里本 App 的"所有文件访问权限"开关页，用户回来时看开没开；
     * 以前的版本弹系统的权限框。返回是否已经可以读。
     */
    private fun requestStorageAccess(result: MethodChannel.Result) {
        if (hasStorageAccess()) {
            result.success(true)
            return
        }
        if (storageResult != null) {
            result.error("busy", "正在申请", null)
            return
        }
        storageResult = result
        if (Build.VERSION.SDK_INT >= 30) {
            val own = Intent(
                Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                Uri.parse("package:" + activity.packageName),
            )
            try {
                activity.startActivityForResult(own, REQUEST_STORAGE)
            } catch (e: Exception) {
                // 少数系统没有单个应用的开关页：打开总的列表页
                try {
                    activity.startActivityForResult(
                        Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION),
                        REQUEST_STORAGE,
                    )
                } catch (e2: Exception) {
                    storageResult = null
                    result.success(false)
                }
            }
        } else {
            activity.requestPermissions(
                arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE),
                REQUEST_STORAGE,
            )
        }
    }

    /** 由 MainActivity.onRequestPermissionsResult 调用（安卓 10 及以前） */
    fun onRequestPermissionsResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST_STORAGE) return false
        val r = storageResult ?: return true
        storageResult = null
        r.success(hasStorageAccess())
        return true
    }

    /** 选一个文件夹（系统的文件夹选择器），返回它的地址；取消时为 null。不需要存储权限 */
    private fun pickFolder(result: MethodChannel.Result) {
        if (folderResult != null) {
            result.error("busy", "文件夹选择器已经打开", null)
            return
        }
        folderResult = result
        try {
            activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), REQUEST_FOLDER)
        } catch (e: Exception) {
            folderResult = null
            result.error("no_picker", e.message, null)
        }
    }

    /**
     * 列出文件夹（含子文件夹，最多 8 层）里扩展名在 [extensions] 里的文件：地址、名字、大小、修改时间、
     * 在文件夹里的相对路径。隐藏的文件夹（以 . 开头）跳过。
     */
    private fun listFolder(tree: Uri, extensions: Set<String>): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        val resolver = activity.contentResolver
        val cols = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        fun walk(docId: String, rel: String, depth: Int) {
            if (depth > 8 || out.size >= 5000) return
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, docId)
            resolver.query(children, cols, null, null, null)?.use { c ->
                while (c.moveToNext()) {
                    val id = c.getString(0) ?: continue
                    val name = c.getString(1) ?: continue
                    if (name.startsWith(".")) continue
                    val path = if (rel.isEmpty()) name else "$rel/$name"
                    if (c.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) {
                        walk(id, path, depth + 1)
                        continue
                    }
                    val ext = name.substringAfterLast('.', "").lowercase()
                    if (ext !in extensions) continue
                    out.add(
                        mapOf(
                            "uri" to DocumentsContract.buildDocumentUriUsingTree(tree, id).toString(),
                            "name" to name,
                            "path" to path,
                            "size" to (if (c.isNull(3)) -1L else c.getLong(3)),
                            "modified" to (if (c.isNull(4)) 0L else c.getLong(4)),
                        ),
                    )
                }
            }
        }
        walk(DocumentsContract.getTreeDocumentId(tree), "", 0)
        return out
    }

    /** 由 MainActivity.onActivityResult 调用；处理了返回 true。 */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQUEST_STORAGE) {
            val r = storageResult ?: return true
            storageResult = null
            r.success(hasStorageAccess())
            return true
        }
        if (requestCode == REQUEST_FOLDER) {
            val r = folderResult ?: return true
            folderResult = null
            r.success(if (resultCode == Activity.RESULT_OK) data?.data?.toString() else null)
            return true
        }
        if (requestCode == REQUEST_BACKUP) {
            val r = backupResult ?: return true
            backupResult = null
            r.success(if (resultCode == Activity.RESULT_OK) data?.data?.toString() else null)
            return true
        }
        if (requestCode == REQUEST_IMAGE) {
            val r = imageResult ?: return true
            imageResult = null
            r.success(if (resultCode == Activity.RESULT_OK) data?.data?.toString() else null)
            return true
        }
        if (requestCode == REQUEST_IMAGES) {
            val r = imagesResult ?: return true
            imagesResult = null
            val uris = mutableListOf<String>()
            if (resultCode == Activity.RESULT_OK && data != null) {
                data.clipData?.let { clip ->
                    for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri.toString())
                }
                if (uris.isEmpty()) data.data?.let { uris.add(it.toString()) }
            }
            r.success(uris)
            return true
        }
        if (requestCode != REQUEST_PICK) return false
        val result = pickResult ?: return true
        pickResult = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(emptyList<String>())
            return true
        }
        val uris = mutableListOf<String>()
        data.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri.toString())
        }
        if (uris.isEmpty()) data.data?.let { uris.add(it.toString()) }
        result.success(uris)
        return true
    }

    // ---------------- 用其他应用打开 / 分享 ----------------

    /** 由 MainActivity 在 onCreate / onNewIntent 时调用。 */
    fun handleIntent(intent: Intent?) {
        if (intent == null) return
        val uris = mutableListOf<Uri>()
        when (intent.action) {
            Intent.ACTION_VIEW -> intent.data?.let { uris.add(it) }
            Intent.ACTION_SEND -> streamExtra(intent)?.let { uris.add(it) }
            Intent.ACTION_SEND_MULTIPLE -> streamListExtra(intent)?.let { uris.addAll(it) }
        }
        if (uris.isEmpty()) return
        val list = uris.map { it.toString() }
        // Dart 已经在运行（包括 App 退到后台、界面被销毁但引擎还在的情况）就直接交给 Dart；
        // Dart 还没准备好时消息会被引擎暂存，送达失败则放进 pending，等 Dart 启动后来取
        channel.invokeMethod("incomingUris", list, object : MethodChannel.Result {
            override fun success(result: Any?) {}
            override fun error(code: String, message: String?, details: Any?) {
                pending.addAll(list)
            }
            override fun notImplemented() {
                pending.addAll(list)
            }
        })
    }

    @Suppress("DEPRECATION")
    private fun streamExtra(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)

    @Suppress("DEPRECATION")
    private fun streamListExtra(intent: Intent): List<Uri>? =
        if (Build.VERSION.SDK_INT >= 33) intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)

    // ---------------- 读取 ----------------

    private fun queryMeta(uri: Uri): Map<String, Any?> {
        var name: String? = null
        var size = -1L
        val resolver = activity.contentResolver
        if (uri.scheme == "content") {
            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)
                ?.use { c ->
                    if (c.moveToFirst()) {
                        val ni = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        val si = c.getColumnIndex(OpenableColumns.SIZE)
                        if (ni >= 0 && !c.isNull(ni)) name = c.getString(ni)
                        if (si >= 0 && !c.isNull(si)) size = c.getLong(si)
                    }
                }
        }
        if (size < 0) {
            resolver.openFileDescriptor(uri, "r")?.use { size = it.statSize }
        }
        if (name.isNullOrBlank()) name = uri.lastPathSegment?.substringAfterLast('/') ?: "未命名"
        return mapOf("name" to name, "size" to size)
    }

    private fun readRange(uri: Uri, offset: Long, length: Int): ByteArray {
        val resolver = activity.contentResolver
        // 能随机访问就直接定位；不能（少数应用提供的是管道）就顺序跳过
        try {
            resolver.openFileDescriptor(uri, "r")?.use { pfd ->
                FileInputStream(pfd.fileDescriptor).use { fis ->
                    val ch = fis.channel
                    ch.position(offset)
                    val buf = ByteBuffer.allocate(length)
                    while (buf.hasRemaining() && ch.read(buf) > 0) { /* 继续读 */ }
                    return buf.array().copyOf(buf.position())
                }
            }
        } catch (e: Exception) {
            // 落到下面的顺序读取
        }
        resolver.openInputStream(uri)?.use { input ->
            var skipped = 0L
            while (skipped < offset) {
                val s = input.skip(offset - skipped)
                if (s <= 0) break
                skipped += s
            }
            val out = ByteArray(length)
            var n = 0
            while (n < length) {
                val r = input.read(out, n, length - n)
                if (r < 0) break
                n += r
            }
            return out.copyOf(n)
        }
        throw IllegalStateException("无法读取文件")
    }

    private fun copyTo(uri: Uri, path: String, taskId: String): Long {
        cancelled.remove(taskId)
        val dest = File(path)
        dest.parentFile?.mkdirs()
        var copied = 0L
        var lastReport = 0L
        val total = try { queryMeta(uri)["size"] as Long } catch (e: Exception) { -1L }
        val input = activity.contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("无法打开文件")
        input.use { ins ->
            FileOutputStream(dest).use { out ->
                val buf = ByteArray(1 shl 20)
                while (true) {
                    val n = ins.read(buf)
                    if (n < 0) break
                    out.write(buf, 0, n)
                    copied += n
                    if (cancelled.contains(taskId)) throw InterruptedException("已取消")
                    val now = SystemClock.elapsedRealtime()
                    if (now - lastReport >= 100) {
                        lastReport = now
                        val c = copied
                        main.post {
                            channel.invokeMethod(
                                "copyProgress",
                                mapOf("taskId" to taskId, "copied" to c, "total" to total),
                            )
                        }
                    }
                }
                out.fd.sync()
            }
        }
        return copied
    }

    companion object {
        private const val REQUEST_PICK = 4101
        private const val REQUEST_IMAGE = 4102
        private const val REQUEST_BACKUP = 4103
        private const val REQUEST_FOLDER = 4104
        private const val REQUEST_STORAGE = 4105
        private const val REQUEST_IMAGES = 4106
    }

    /**
     * 网盘同步传书籍文件前看一眼：现在上网用的是不是 Wi-Fi（或网线）。
     * 只看系统当前默认的网络，连着 Wi-Fi 但走移动数据（Wi-Fi 没网）时算不是。
     */
    private fun onWifi(): Boolean {
        val cm = activity.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return false
        return try {
            val caps = cm.getNetworkCapabilities(cm.activeNetwork ?: return false) ?: return false
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
        } catch (_: SecurityException) {
            false
        }
    }

    /**
     * Wi-Fi 传书用：手机连着的 Wi-Fi（或网线）网络上的 IPv4 地址。
     * 由系统告诉我们哪个网络是 Wi-Fi，比按网卡名猜可靠（有的手机还有投屏、互联、双 WLAN 用的网卡，
     * 地址也是 192.168 开头，但电脑连不上）。需要 ACCESS_NETWORK_STATE（普通权限，安装时自动授予）。
     */
    @Suppress("DEPRECATION")
    private fun lanAddresses(): List<Map<String, String>> {
        val out = mutableListOf<Map<String, String>>()
        val cm = activity.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return out
        try {
            for (n in cm.allNetworks) {
                val caps = cm.getNetworkCapabilities(n) ?: continue
                val kind = when {
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
                    else -> continue
                }
                val lp = cm.getLinkProperties(n) ?: continue
                for (la in lp.linkAddresses) {
                    val a = la.address
                    if (a is Inet4Address && !a.isLoopbackAddress) {
                        out.add(
                            mapOf(
                                "address" to (a.hostAddress ?: continue),
                                "kind" to kind,
                                "iface" to (lp.interfaceName ?: ""),
                            ),
                        )
                    }
                }
            }
        } catch (_: SecurityException) {
            // 没有权限时交给 Dart 按网卡名找
        }
        return out
    }
}
