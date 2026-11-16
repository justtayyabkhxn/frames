package dev.frames.app

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "frames/save").setMethodCallHandler { call, result ->
            val key = call.argument<String>("key")!!
            thread {
                try {
                    when (call.method) {
                        "share" -> share(call.argument<List<Map<String, String>>>("items")!!, key)
                        else -> save(call.argument<String>("url")!!, key, call.argument<String>("name")!!)
                    }
                    runOnUiThread { result.success(null) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("save", e.message, null) }
                }
            }
        }
    }

    private fun open(url: String, key: String): HttpURLConnection {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.setRequestProperty("x-api-key", key)
        conn.connectTimeout = 15_000
        conn.readTimeout = 60_000
        if (conn.responseCode != 200) throw IOException("Frames answered ${conn.responseCode}")
        return conn
    }

    private fun mimeOf(conn: HttpURLConnection) = conn.contentType?.substringBefore(';') ?: "image/jpeg"

    // HEIC, RAW and the like arrive as Frames' JPEG
    private fun fileName(name: String, mime: String) =
        if (mime == "image/jpeg" && !name.lowercase().matches(Regex(".*\\.jpe?g$"))) "$name.jpg" else name

    /** Streams the original from Frames into the gallery (Pictures/Frames or Movies/Frames). No permission needed. */
    private fun save(url: String, key: String, name: String) {
        val conn = open(url, key)
        val mime = mimeOf(conn)
        val video = mime.startsWith("video/")
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, fileName(name, mime))
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(
                MediaStore.MediaColumns.RELATIVE_PATH,
                (if (video) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES) + "/Frames",
            )
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val collection = if (video) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val uri = contentResolver.insert(collection, values) ?: throw IOException("Could not create the file")
        try {
            conn.inputStream.use { input ->
                (contentResolver.openOutputStream(uri) ?: throw IOException("Could not write the file")).use { input.copyTo(it) }
            }
            contentResolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            contentResolver.delete(uri, null, null)
            throw e
        } finally {
            conn.disconnect()
        }
    }

    /** Downloads the originals into the app's cache and opens Android's share sheet. */
    private fun share(items: List<Map<String, String>>, key: String) {
        val dir = File(cacheDir, "share").apply {
            deleteRecursively()
            mkdirs()
        }
        val uris = ArrayList<Uri>()
        var type = ""
        for (item in items) {
            val conn = open(item["url"]!!, key)
            val mime = mimeOf(conn)
            type = if (type == "" || type == mime) mime else "*/*"
            val file = File(dir, fileName(item["name"]!!, mime))
            try {
                conn.inputStream.use { input -> file.outputStream().use { input.copyTo(it) } }
            } finally {
                conn.disconnect()
            }
            uris.add(FileProvider.getUriForFile(this, "$packageName.files", file))
        }
        val send = if (uris.size == 1) {
            Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0])
        } else {
            Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
        }
        send.setType(type).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        runOnUiThread { startActivity(Intent.createChooser(send, null)) }
    }
}
