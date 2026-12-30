package ua.mushroomradar.app

import android.app.Activity
import android.content.Intent
import android.content.Context
import android.os.BatteryManager
import android.os.Handler
import android.os.Looper
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryPurchasesParams
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private data class PendingGpx(val data: ByteArray, val result: MethodChannel.Result)
    private var pendingGpx: PendingGpx? = null
    private val gpxRequest = 7041
    private var cancelBillingQuery: (() -> Unit)? = null

    // A read-only store check. RevenueCat owns purchase, receipt validation and
    // acknowledgement. Dart receives only a coarse state, never payment data.
    private fun querySubscriptionState(result: MethodChannel.Result) {
        if (cancelBillingQuery != null) {
            result.success("unknown")
            return
        }
        val handler = Handler(Looper.getMainLooper())
        var client: BillingClient? = null
        var finished = false
        var timeout: Runnable? = null
        fun finish(state: String) {
            if (finished) return
            finished = true
            timeout?.let { handler.removeCallbacks(it) }
            cancelBillingQuery = null
            try { client?.endConnection() } catch (_: Exception) {}
            result.success(state)
        }
        cancelBillingQuery = { finish("unknown") }
        try {
            val billing = BillingClient.newBuilder(applicationContext)
                .setListener { _, _ -> } // not the purchaser or acknowledger
                .enablePendingPurchases(PendingPurchasesParams.newBuilder()
                    .enableOneTimeProducts().enablePrepaidPlans().build())
                .build()
            client = billing
            timeout = Runnable { finish("unknown") }
            handler.postDelayed(timeout!!, 8_000L)
            billing.startConnection(object : BillingClientStateListener {
                override fun onBillingServiceDisconnected() {
                    handler.post { finish("unknown") }
                }
                override fun onBillingSetupFinished(setup: BillingResult) {
                    handler.post {
                        if (finished) return@post
                        if (setup.responseCode != BillingClient.BillingResponseCode.OK) {
                            finish("unknown")
                        } else {
                            try {
                                billing.queryPurchasesAsync(
                                    QueryPurchasesParams.newBuilder()
                                        .setProductType(BillingClient.ProductType.SUBS)
                                        .includeSuspendedSubscriptions(true).build()
                                ) { response, purchases ->
                                    handler.post {
                                        finish(when {
                                            response.responseCode != BillingClient.BillingResponseCode.OK -> "unknown"
                                            purchases.any { it.purchaseState == Purchase.PurchaseState.PENDING } -> "pending"
                                            purchases.isNotEmpty() -> "owned"
                                            else -> "empty"
                                        })
                                    }
                                }
                            } catch (_: Exception) { finish("unknown") }
                        }
                    }
                }
            })
        } catch (_: Exception) { finish("unknown") }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mushroomradar/billing").setMethodCallHandler { call, result ->
            if (call.method == "subscriptionState") querySubscriptionState(result)
            else result.notImplemented()
        }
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
        cancelBillingQuery?.invoke()
        pendingGpx?.result?.success(false)
        pendingGpx = null
        super.onDestroy()
    }
}
