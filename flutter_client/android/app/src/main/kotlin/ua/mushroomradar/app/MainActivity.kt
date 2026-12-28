package ua.mushroomradar.app

import android.app.Activity
import android.content.Intent
import android.content.Context
import android.os.BatteryManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private data class PendingGpx(val data: ByteArray, val result: MethodChannel.Result)
    private var pendingGpx: PendingGpx? = null
    private val gpxRequest = 7041

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Заряд батареї для «Похід»: попередження при 20 % і економний запис треку (ADR-022 §22.3 п.13).
        // Свій канал замість battery_plus: той конфліктує з wakelock_plus (dbus) на Linux.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mushroomradar/battery").setMethodCallHandler { call, result ->
            if (call.method == "level") {
                val bm = getSystemService(Context.BATTERY_SERVICE) as BatteryManager
                result.success(bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY))
            } else {
                result.notImplemented()
            }
        }
        // The user chooses a document location. No broad storage permission,
        // temporary GPS file, or persistent URI permission is requested.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mushroomradar/gpx").setMethodCallHandler { call, result ->
            if (call.method != "save") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val filename = call.argument<String>("filename")
            val data = call.argument<ByteArray>("data")
            if (filename == null || !Regex("mushroom-radar-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{4}\\.gpx").matches(filename)
                || data == null || data.isEmpty() || data.size > 4 * 1024 * 1024) {
                result.error("invalid_gpx", null, null)
                return@setMethodCallHandler
            }
            if (pendingGpx != null) {
                result.error("busy", null, null)
                return@setMethodCallHandler
            }
            pendingGpx = PendingGpx(data, result)
            try {
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "application/gpx+xml"
                    putExtra(Intent.EXTRA_TITLE, filename)
                }
                startActivityForResult(intent, gpxRequest)
            } catch (_: Exception) {
                pendingGpx = null
                result.error("gpx_picker_unavailable", null, null)
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != gpxRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val pending = pendingGpx ?: return
        pendingGpx = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending.result.success(false)
            return
        }
        if (uri.scheme != "content") {
            pending.result.error("invalid_destination", null, null)
            return
        }
        Thread {
            try {
                val stream = contentResolver.openOutputStream(uri, "w") ?: throw IllegalStateException()
                stream.use { it.write(pending.data) }
                runOnUiThread { pending.result.success(true) }
            } catch (_: Exception) {
                runOnUiThread { pending.result.error("gpx_write_failed", null, null) }
            }
        }.start()
    }

    override fun onDestroy() {
        pendingGpx?.result?.success(false)
        pendingGpx = null
        super.onDestroy()
    }
}
