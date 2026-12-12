package com.dabeidushu.app

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import java.io.File
import java.io.FileNotFoundException

/**
 * 分享书籍文件时交给对方 App 的只读地址（content://<包名>.share/<文件名>）。
 * 只开放缓存目录下的 share/ 文件夹（Dart 侧见 lib/features/bookshelf/book_files.dart），
 * 不导出（exported=false），对方 App 只能凭分享时临时授予的读权限读这一个文件。
 * 不用 androidx 的 FileProvider：那样要多引一个库，这里只需要读文件、报文件名和大小。
 */
class SharedFileProvider : ContentProvider() {
    override fun onCreate(): Boolean = true

    /** 地址对应的文件；不在 share/ 里（比如 ../ 跳出去）的一律不认 */
    private fun fileOf(uri: Uri): File? {
        val ctx = context ?: return null
        val dir = File(ctx.cacheDir, DIR).canonicalFile
        val name = uri.lastPathSegment ?: return null
        val f = File(dir, name).canonicalFile
        return if (f.parentFile == dir && f.isFile) f else null
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw SecurityException("只读")
        val f = fileOf(uri) ?: throw FileNotFoundException(uri.toString())
        return ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    // 微信、QQ 等靠这里拿到文件名和大小（不然收到的文件名是一串数字）
    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? {
        val f = fileOf(uri) ?: return null
        val wanted = projection ?: arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        val cols = wanted.filter {
            it == OpenableColumns.DISPLAY_NAME || it == OpenableColumns.SIZE
        }.toTypedArray()
        val row = cols.map<String, Any> {
            if (it == OpenableColumns.DISPLAY_NAME) f.name else f.length()
        }.toTypedArray()
        return MatrixCursor(cols, 1).apply { addRow(row) }
    }

    override fun getType(uri: Uri): String {
        val name = uri.lastPathSegment?.lowercase() ?: ""
        return when {
            name.endsWith(".epub") -> "application/epub+zip"
            name.endsWith(".txt") -> "text/plain"
            name.endsWith(".pdf") -> "application/pdf"
            name.endsWith(".zip") -> "application/zip"
            else -> "application/octet-stream"
        }
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ): Int = 0

    companion object {
        const val DIR = "share"

        fun uriFor(packageName: String, file: File): Uri = Uri.Builder()
            .scheme("content")
            .authority("$packageName.share")
            .appendPath(file.name)
            .build()
    }
}
