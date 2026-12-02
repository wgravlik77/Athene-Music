package com.beks.midnight_audio

import android.Manifest
import android.content.ContentResolver
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.util.Size
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var permissionRequest: MethodChannel.Result? = null
    private var sink: EventChannel.EventSink? = null
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var observing = false
    private val artworkDir get() = File(cacheDir, "media-artwork")
    private val observer = object : ContentObserver(main) {
        override fun onChange(selfChange: Boolean) {
            sink?.success(null)
        }
    }

    private val readPermission: String
        get() = if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_AUDIO
        else Manifest.permission.READ_EXTERNAL_STORAGE

    private fun hasPermission() = checkSelfPermission(readPermission) == PackageManager.PERMISSION_GRANTED

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "midnight/media")
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "permission" -> result.success(hasPermission())
                "requestPermission" -> {
                    if (hasPermission()) result.success(true)
                    else if (permissionRequest != null) result.error("permission_pending", "A permission request is active.", null)
                    else {
                        permissionRequest = result
                        requestPermissions(arrayOf(readPermission), REQUEST_AUDIO)
                    }
                }
                "settings" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                    result.success(null)
                }
                "volumes" -> onIo(result) {
                    requirePermission()
                    if (Build.VERSION.SDK_INT >= 29) MediaStore.getExternalVolumeNames(this).sorted()
                    else listOf("external")
                }
                "scan" -> onIo(result) {
                    requirePermission()
                    queryAudio(
                        requireNotNull(call.argument<String>("volume")),
                        call.argument<Number>("after")?.toLong() ?: 0L
                    )
                }
                "artwork" -> onIo(result) {
                    val uri = requireNotNull(call.argument<String>("uri"))
                    val ref = call.argument<String>("reference").orEmpty()
                    val size = (call.argument<Int>("size") ?: 512).coerceIn(64, 1024)
                    getArtwork(Uri.parse(uri), ref, size, call.argument<Number>("version")?.toLong() ?: 0L)
                }
                "inspectImport" -> onIo(result) {
                    importedTrack(requireNotNull(call.argument<String>("path")))
                }
                "cacheSize" -> onIo(result) {
                    artworkDir.listFiles()?.sumOf { it.length() } ?: 0L
                }
                "clearCache" -> onIo(result) {
                    artworkDir.listFiles()?.forEach { it.delete() }
                    null
                }
                else -> result.notImplemented()
            }
        }
        eventChannel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, "midnight/media_changes")
        eventChannel?.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                sink = events
                updateObserver()
            }
            override fun onCancel(arguments: Any?) {
                sink = null
                updateObserver()
            }
        })
    }

    override fun onResume() {
        super.onResume()
        updateObserver()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, results)
        if (requestCode == REQUEST_AUDIO) {
            updateObserver()
            permissionRequest?.success(hasPermission())
            permissionRequest = null
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        permissionRequest?.error("activity_closed", "The activity was closed.", null)
        permissionRequest = null
        sink = null
        updateObserver()
        methodChannel?.setMethodCallHandler(null)
        eventChannel?.setStreamHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        super.onDestroy()
        io.shutdown()
    }

    private fun updateObserver() {
        val shouldObserve = sink != null && hasPermission()
        if (shouldObserve && !observing) {
            contentResolver.registerContentObserver(Uri.parse("content://media"), true, observer)
        } else if (!shouldObserve && observing) {
            contentResolver.unregisterContentObserver(observer)
        }
        observing = shouldObserve
    }

    private fun onIo(result: MethodChannel.Result, operation: () -> Any?) {
        io.execute {
            try {
                val value = operation()
                main.post { result.success(value) }
            } catch (error: Exception) {
                main.post {
                    result.error(
                        if (error is SecurityException) "permission" else "local_media",
                        error.localizedMessage ?: "Local media operation failed.",
                        null
                    )
                }
            }
        }
    }

    private fun requirePermission() {
        if (!hasPermission()) throw SecurityException("Allow audio access to scan device music.")
    }

    private fun queryAudio(volume: String, after: Long): Map<String, Any> {
        val audio = MediaStore.Audio.Media.getContentUri(volume)
        val columns = mutableListOf(
            "_id", "title", "artist", "album", "album_id", "duration", "track", "year",
            "date_added", "date_modified", "_display_name",
            if (Build.VERSION.SDK_INT >= 29) "relative_path" else "_data"
        )
        val selection = "_id > ?" + if (Build.VERSION.SDK_INT >= 30) " AND is_pending = 0 AND is_trashed = 0" else ""
        val cursor = if (Build.VERSION.SDK_INT >= 26) {
            val args = Bundle().apply {
                putString(ContentResolver.QUERY_ARG_SQL_SELECTION, selection)
                putStringArray(ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, arrayOf(after.toString()))
                putString(ContentResolver.QUERY_ARG_SQL_SORT_ORDER, "_id ASC")
                putInt(ContentResolver.QUERY_ARG_LIMIT, PAGE_SIZE)
            }
            if (Build.VERSION.SDK_INT >= 30) columns.add("genre")
            contentResolver.query(audio, columns.toTypedArray(), args, null)
        } else {
            contentResolver.query(audio, columns.toTypedArray(), selection, arrayOf(after.toString()), "_id ASC")
        } ?: error("Android could not open the music index.")
        val rows = ArrayList<Map<String, Any>>(PAGE_SIZE)
        var last = after
        cursor.use {
            val index = columns.associateWith { cursor.getColumnIndex(it) }
            fun string(name: String) = clean(index[name]?.takeIf { it >= 0 }?.let(cursor::getString))
            fun number(name: String) = index[name]?.takeIf { it >= 0 }?.let(cursor::getLong) ?: 0L
            while (rows.size < PAGE_SIZE && cursor.moveToNext()) {
                last = number("_id")
                val albumId = number("album_id")
                val folderPath = if (Build.VERSION.SDK_INT >= 29) string("relative_path")
                else File(string("_data")).parent.orEmpty()
                val folder = folderPath.trim('/').let { if (it.isEmpty()) volume else "$volume/$it" }
                val title = string("title").ifEmpty { string("_display_name").substringBeforeLast('.') }
                rows.add(mapOf(
                    "id" to "android:$volume:$last",
                    "sourceId" to "android",
                    "uri" to ContentUris.withAppendedId(audio, last).toString(),
                    "title" to title.ifEmpty { "Unknown track" },
                    "artist" to string("artist"), "album" to string("album"), "albumId" to "$volume:$albumId",
                    "duration" to number("duration"), "trackNumber" to number("track"), "year" to number("year"),
                    "genre" to string("genre"), "dateAdded" to number("date_added") * 1000,
                    "lastModified" to number("date_modified") * 1000, "folder" to folder,
                    "artwork" to if (albumId == 0L) "" else "content://media/$volume/audio/albums/$albumId"
                ))
            }
        }
        return mapOf("rows" to rows, "after" to last, "done" to (rows.size < PAGE_SIZE))
    }

    private fun clean(value: String?) = value.orEmpty().trim().takeUnless { it == "<unknown>" }.orEmpty()

    private fun getArtwork(uri: Uri, reference: String, size: Int, version: Long): String? {
        if (uri.scheme == ContentResolver.SCHEME_CONTENT && !hasPermission()) return null
        artworkDir.mkdirs()
        val key = hash("$uri:$size:$version".byteInputStream())
        val output = File(artworkDir, "$key.jpg")
        if (output.isFile && output.length() > 0) {
            output.setLastModified(System.currentTimeMillis())
            return output.absolutePath
        }
        val absent = File(artworkDir, "$key.none")
        if (absent.isFile && System.currentTimeMillis() - absent.lastModified() < 86400000L) return null
        var bitmap = if (Build.VERSION.SDK_INT >= 29 && uri.scheme == ContentResolver.SCHEME_CONTENT) {
            runCatching { contentResolver.loadThumbnail(uri, Size(size, size), null) }.getOrNull()
        } else null
        if (bitmap == null) {
            val retriever = MediaMetadataRetriever()
            try {
                if (uri.scheme == ContentResolver.SCHEME_FILE) retriever.setDataSource(uri.path)
                else retriever.setDataSource(this, uri)
                bitmap = retriever.embeddedPicture?.let { decodeArtwork(it, size) }
            } catch (_: RuntimeException) {
                // The track may have been unmounted or the container may have no embedded picture.
            } finally {
                runCatching { retriever.release() }
            }
        }
        if (bitmap == null && reference.isNotEmpty()) {
            bitmap = if (Build.VERSION.SDK_INT >= 29) {
                runCatching { contentResolver.loadThumbnail(Uri.parse(reference), Size(size, size), null) }.getOrNull()
            } else {
                runCatching {
                    val album = Uri.parse(reference)
                    val legacy = Uri.parse("content://media/${album.pathSegments.first()}/audio/albumart/${album.lastPathSegment}")
                    contentResolver.openInputStream(legacy)?.use { decodeArtwork(it.readBytes(), size) }
                }.getOrNull()
            }
        }
        if (bitmap == null) {
            absent.createNewFile()
            trimArtwork()
            return null
        }
        val pending = File(artworkDir, "$key.tmp")
        try {
            FileOutputStream(pending).use {
                check(bitmap.compress(Bitmap.CompressFormat.JPEG, 86, it)) { "Artwork could not be cached." }
            }
            check(pending.renameTo(output)) { "Artwork could not be published." }
        } finally {
            pending.delete()
            bitmap.recycle()
        }
        trimArtwork()
        return output.absolutePath
    }

    private fun trimArtwork() {
        val files = artworkDir.listFiles() ?: return
        var bytes = files.sumOf { it.length() }
        var count = files.size
        if (bytes <= CACHE_LIMIT && count <= 2000) return
        for (file in files.sortedBy { it.lastModified() }) {
            if (bytes <= CACHE_LIMIT * 3 / 4 && count <= 1500) break
            val length = file.length()
            if (file.delete()) {
                bytes -= length
                count--
            }
        }
    }

    private fun decodeArtwork(bytes: ByteArray, size: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / sample > size * 2) sample *= 2
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply {
            inSampleSize = sample
        }) ?: return null
        val longest = maxOf(bitmap.width, bitmap.height)
        if (longest <= size) return bitmap
        val scaled = Bitmap.createScaledBitmap(bitmap, maxOf(1, bitmap.width * size / longest),
            maxOf(1, bitmap.height * size / longest), true)
        if (scaled !== bitmap) bitmap.recycle()
        return scaled
    }

    private fun importedTrack(path: String): Map<String, Any> {
        val file = File(path).canonicalFile
        check(file.path.startsWith(filesDir.canonicalPath + File.separator)) { "The imported file must be private to this app." }
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(file.absolutePath)
            check(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes") {
                "The selected file contains no readable audio."
            }
            fun tag(key: Int) = clean(retriever.extractMetadata(key))
            val fingerprint = FileInputStream(file).use(::hash)
            val artist = tag(MediaMetadataRetriever.METADATA_KEY_ARTIST)
            val album = tag(MediaMetadataRetriever.METADATA_KEY_ALBUM)
            mapOf(
                "id" to "import:$fingerprint", "sourceId" to "import",
                "uri" to Uri.fromFile(file).toString(),
                "title" to tag(MediaMetadataRetriever.METADATA_KEY_TITLE).ifEmpty { file.nameWithoutExtension.substringAfter('_') },
                "artist" to artist, "album" to album, "albumId" to "",
                "duration" to (tag(MediaMetadataRetriever.METADATA_KEY_DURATION).toLongOrNull() ?: 0L),
                "trackNumber" to (tag(MediaMetadataRetriever.METADATA_KEY_CD_TRACK_NUMBER).substringBefore('/').toIntOrNull() ?: 0),
                "year" to (tag(MediaMetadataRetriever.METADATA_KEY_YEAR).take(4).toIntOrNull() ?: 0),
                "genre" to tag(MediaMetadataRetriever.METADATA_KEY_GENRE), "folder" to "Imported",
                "dateAdded" to System.currentTimeMillis(), "lastModified" to file.lastModified()
            )
        } finally {
            runCatching { retriever.release() }
        }
    }

    private fun hash(stream: java.io.InputStream): String {
        val digest = MessageDigest.getInstance("SHA-256")
        stream.use {
            val buffer = ByteArray(65536)
            while (true) {
                val read = it.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it.toInt() and 255) }
    }

    companion object {
        private const val REQUEST_AUDIO = 401
        private const val PAGE_SIZE = 400
        private const val CACHE_LIMIT = 80L * 1024 * 1024
    }
}
