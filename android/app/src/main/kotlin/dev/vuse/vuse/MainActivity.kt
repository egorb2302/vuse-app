package dev.vuse.vuse

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.FileNotFoundException
import java.io.IOException
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var maxBytes = 0
    private val reader = Executors.newSingleThreadExecutor()
    private val writer = Executors.newSingleThreadExecutor()
    private val checker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var dictation: Dictation? = null
    private var account: Account? = null
    private val share = ShareIntake()
    private var links: Links? = null
    private var textImport: TextImport? = null
    private var reminders: Reminders? = null
    private var homeWidget: HomeWidgetChannel? = null
    private var readAloud: ReadAloud? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        val fromHistory = ((intent?.flags ?: 0) and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (savedInstanceState == null && !fromHistory) share.accept(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        share.accept(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        share.attach(flutterEngine.dartExecutor.binaryMessenger)
        dictation?.destroy()
        dictation = Dictation(this, flutterEngine.dartExecutor.binaryMessenger)
        account?.destroy()
        account = Account(this, flutterEngine.dartExecutor.binaryMessenger)
        links = Links(this, flutterEngine.dartExecutor.binaryMessenger)
        textImport?.destroy()
        textImport = TextImport(this, flutterEngine.dartExecutor.binaryMessenger)
        reminders?.destroy()
        reminders = Reminders(this, flutterEngine.dartExecutor.binaryMessenger)
        homeWidget = HomeWidgetChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        readAloud?.destroy()
        readAloud = ReadAloud(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pick" -> {
                        val limit = call.argument<Int>("maxBytes")
                        when {
                            pending != null -> result.error("busy", null, null)
                            limit == null || limit <= 0 -> result.error("invalid", null, null)
                            else -> pick(limit, result)
                        }
                    }
                    "create" -> {
                        val name = call.argument<String>("name")
                        when {
                            pending != null -> result.error("busy", null, null)
                            name.isNullOrBlank() -> result.error("invalid", null, null)
                            else -> create(name, result)
                        }
                    }
                    "read" -> {
                        val uri = call.argument<String>("uri")
                        val limit = call.argument<Int>("maxBytes")
                        if (uri.isNullOrEmpty() || limit == null || limit <= 0) {
                            result.error("invalid", null, null)
                        } else {
                            load(Uri.parse(uri), limit, result, checker)
                        }
                    }
                    "write" -> {
                        val uri = call.argument<String>("uri")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (uri.isNullOrEmpty() || bytes == null) {
                            result.error("invalid", null, null)
                        } else {
                            save(Uri.parse(uri), bytes, result)
                        }
                    }
                    "release" -> {
                        val uri = call.argument<String>("uri")
                        if (!uri.isNullOrEmpty()) {
                            runCatching {
                                contentResolver.releasePersistableUriPermission(Uri.parse(uri), ACCESS)
                            }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun pick(limit: Int, result: MethodChannel.Result) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("application/json", "text/plain", "application/octet-stream"),
            )
        maxBytes = limit
        launch(intent, PICK_BACKUP, result)
    }

    private fun create(name: String, result: MethodChannel.Result) {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("application/json")
            .putExtra(Intent.EXTRA_TITLE, name)
        launch(intent, CREATE_BACKUP, result)
    }

    private fun launch(intent: Intent, request: Int, result: MethodChannel.Result) {
        pending = result
        try {
            startActivityForResult(intent, request)
        } catch (error: Exception) {
            pending = null
            result.error("unavailable", null, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (textImport?.onResult(requestCode, resultCode, data) == true) return
        if (requestCode != PICK_BACKUP && requestCode != CREATE_BACKUP) return
        val result = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        if (requestCode == CREATE_BACKUP) {
            reader.execute {
                val outcome = runCatching { link(uri) }
                main.post {
                    outcome.fold(
                        { location -> result.success(location) },
                        { result.error("unavailable", null, null) },
                    )
                }
            }
            return
        }
        load(uri, maxBytes, result, reader)
    }

    private fun load(uri: Uri, limit: Int, result: MethodChannel.Result, executor: ExecutorService) {
        executor.execute {
            val outcome = runCatching { read(uri, limit) }
            main.post {
                outcome.fold(
                    { bytes -> result.success(bytes) },
                    { error ->
                        result.error(
                            if (error is TooLarge) "too_large" else "unreadable",
                            null,
                            null,
                        )
                    },
                )
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (dictation?.onPermissionResult(requestCode, grantResults) == true) return
        if (reminders?.onPermissionResult(requestCode, grantResults) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onStop() {
        dictation?.stop()
        readAloud?.stop()
        super.onStop()
    }

    override fun onDestroy() {
        pending?.error("unavailable", null, null)
        pending = null
        share.detach()
        reader.shutdown()
        writer.shutdown()
        checker.shutdown()
        dictation?.destroy()
        dictation = null
        account?.destroy()
        account = null
        textImport?.destroy()
        textImport = null
        reminders?.destroy()
        reminders = null
        homeWidget = null
        readAloud?.destroy()
        readAloud = null
        links = null
        super.onDestroy()
    }

    private fun read(uri: Uri, limit: Int): ByteArray {
        val input = contentResolver.openInputStream(uri) ?: throw IOException()
        input.use { stream ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) return output.toByteArray()
                if (output.size() + count > limit) throw TooLarge()
                output.write(buffer, 0, count)
            }
        }
    }

    private fun link(uri: Uri): Map<String, Any?> {
        contentResolver.takePersistableUriPermission(uri, ACCESS)
        var name: String? = null
        var size: Long? = null
        runCatching {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameColumn = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizeColumn = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (nameColumn >= 0) name = cursor.getString(nameColumn)
                    if (sizeColumn >= 0 && !cursor.isNull(sizeColumn)) size = cursor.getLong(sizeColumn)
                }
            }
        }
        val place = runCatching {
            uri.authority?.let { authority ->
                packageManager.resolveContentProvider(authority, 0)
                    ?.loadLabel(packageManager)
                    ?.toString()
            }
        }.getOrNull()
        return mapOf(
            "uri" to uri.toString(),
            "name" to (name ?: uri.lastPathSegment ?: ""),
            "place" to (place ?: ""),
            "size" to size,
        )
    }

    private fun missing(uri: Uri): Boolean = try {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor -> !cursor.moveToFirst() } ?: true
    } catch (error: SecurityException) {
        true
    } catch (error: Exception) {
        false
    }

    private fun save(uri: Uri, bytes: ByteArray, result: MethodChannel.Result) {
        writer.execute {
            val outcome = runCatching { write(uri, bytes) }
            main.post {
                outcome.fold(
                    { result.success(null) },
                    { error -> result.error(if (error is Lost) "lost" else "failed", null, null) },
                )
            }
        }
    }

    private fun write(uri: Uri, bytes: ByteArray) {
        val granted = contentResolver.persistedUriPermissions.any {
            it.uri == uri && it.isWritePermission
        }
        if (!granted) throw Lost()
        try {
            if (put(uri, "wt", bytes)) return
        } catch (error: SecurityException) {
            throw Lost()
        } catch (error: FileNotFoundException) {
        } catch (error: IllegalArgumentException) {
        } catch (error: UnsupportedOperationException) {
        }
        try {
            if (put(uri, "w", bytes)) return
        } catch (error: SecurityException) {
            throw Lost()
        } catch (error: FileNotFoundException) {
            if (missing(uri)) throw Lost()
            throw IOException(error)
        }
        throw IOException()
    }

    private fun put(uri: Uri, mode: String, bytes: ByteArray): Boolean {
        val descriptor = contentResolver.openFileDescriptor(uri, mode) ?: return false
        ParcelFileDescriptor.AutoCloseOutputStream(descriptor).use { output ->
            output.write(bytes)
            output.flush()
            val channel = output.channel
            val size = runCatching { channel.size() }.getOrNull()
            if (size != null && size > bytes.size) channel.truncate(bytes.size.toLong())
            runCatching { output.fd.sync() }
        }
        return true
    }

    private class TooLarge : IOException()

    private class Lost : IOException()

    private companion object {
        const val CHANNEL = "dev.vuse.vuse/backup"
        const val PICK_BACKUP = 4107
        const val CREATE_BACKUP = 4108
        const val ACCESS = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    }
}
