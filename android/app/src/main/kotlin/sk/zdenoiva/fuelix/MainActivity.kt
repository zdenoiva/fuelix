package sk.zdenoiva.fuelix

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingScan = false
    private var shortcutChannel: MethodChannel? = null
    private var pendingPick: MethodChannel.Result? = null

    companion object {
        const val ACTION_SCAN = "sk.zdenoiva.fuelix.action.SCAN"
        private const val REQUEST_CREATE_DOCUMENT = 4242
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        shortcutChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "sk.zdenoiva.fuelix/shortcut",
        )
        shortcutChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumeInitialScan" -> {
                    result.success(pendingScan)
                    pendingScan = false
                }
                else -> result.notImplemented()
            }
        }

        val backupChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "sk.zdenoiva.fuelix/backup",
        )
        backupChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pickTarget" -> startPickTarget(result)
                "writeDefault" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null) {
                        result.error("bad_args", "Missing bytes", null)
                        return@setMethodCallHandler
                    }
                    result.success(writeDefaultBackup(bytes))
                }
                "pinWidget" -> result.success(pinWidget())
                "writeTarget" -> {
                    val uri = call.argument<String>("uri")
                    val bytes = call.argument<ByteArray>("bytes")
                    if (uri == null || bytes == null) {
                        result.error("bad_args", "Missing uri or bytes", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val stream = contentResolver.openOutputStream(Uri.parse(uri), "wt")
                            ?: throw IllegalStateException("Cannot open stream")
                        stream.use { it.write(bytes) }
                        result.success(true)
                    } catch (error: Exception) {
                        result.error("write_failed", error.message, null)
                    }
                }
                "releaseTarget" -> {
                    val uri = call.argument<String>("uri")
                    if (uri != null) {
                        try {
                            contentResolver.releasePersistableUriPermission(
                                Uri.parse(uri),
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                            )
                        } catch (_: Exception) {
                        }
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        pendingScan = intent?.action == ACTION_SCAN
        // Consume the action so reopening the app from recents does not start
        // the scanner again.
        if (pendingScan) intent?.action = null
    }

    private fun pinWidget(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = AppWidgetManager.getInstance(this)
        if (!manager.isRequestPinAppWidgetSupported) return false
        val provider = ComponentName(this, FuelixWidgetProvider::class.java)
        return manager.requestPinAppWidget(provider, null, null)
    }

    /** Writes the encrypted backup to Download/Fuelix without any picker. */
    private fun writeDefaultBackup(bytes: ByteArray): String? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val collection = MediaStore.Downloads.getContentUri(
                    MediaStore.VOLUME_EXTERNAL_PRIMARY,
                )
                val relative = Environment.DIRECTORY_DOWNLOADS + "/Fuelix"
                val name = "fuelix-backup.fuelix"
                val selection =
                    "${MediaStore.MediaColumns.DISPLAY_NAME}=? AND " +
                        "${MediaStore.MediaColumns.RELATIVE_PATH}=?"
                val args = arrayOf(name, "$relative/")

                var uri: Uri? = contentResolver.query(
                    collection,
                    arrayOf(MediaStore.MediaColumns._ID),
                    selection,
                    args,
                    null,
                )?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        ContentUris.withAppendedId(collection, cursor.getLong(0))
                    } else {
                        null
                    }
                }

                if (uri == null) {
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                        put(MediaStore.MediaColumns.MIME_TYPE, "application/octet-stream")
                        put(MediaStore.MediaColumns.RELATIVE_PATH, relative)
                        put(MediaStore.MediaColumns.IS_PENDING, 1)
                    }
                    uri = contentResolver.insert(collection, values) ?: return null
                    contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                    val done = ContentValues().apply {
                        put(MediaStore.MediaColumns.IS_PENDING, 0)
                    }
                    contentResolver.update(uri, done, null, null)
                } else {
                    contentResolver.openOutputStream(uri, "wt")?.use { it.write(bytes) }
                }
                uri.toString()
            } else {
                val dir = java.io.File(
                    Environment.getExternalStoragePublicDirectory(
                        Environment.DIRECTORY_DOWNLOADS,
                    ),
                    "Fuelix",
                )
                if (!dir.exists() && !dir.mkdirs()) return null
                val file = java.io.File(dir, "fuelix-backup.fuelix")
                file.writeBytes(bytes)
                file.absolutePath
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun startPickTarget(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("busy", "A destination picker is already open", null)
            return
        }
        pendingPick = result
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/octet-stream"
            putExtra(Intent.EXTRA_TITLE, "fuelix-backup.fuelix")
        }
        startActivityForResult(intent, REQUEST_CREATE_DOCUMENT)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_CREATE_DOCUMENT) return

        val result = pendingPick
        pendingPick = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result?.success(null)
            return
        }

        try {
            contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
        } catch (_: Exception) {
            // The provider does not offer permanent access. The file is still
            // valid for this session, but the next backup will ask again.
        }

        var name = uri.lastPathSegment ?: "fuelix-backup.fuelix"
        try {
            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0 && cursor.moveToFirst()) {
                    name = cursor.getString(index) ?: name
                }
            }
        } catch (_: Exception) {
        }

        result?.success(mapOf("uri" to uri.toString(), "name" to name))
    }

    @Deprecated("Deprecated in Java")
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == ACTION_SCAN) {
            pendingScan = true
            shortcutChannel?.invokeMethod("openScanner", null)
            intent.action = null
            setIntent(intent)
        }
    }
}
