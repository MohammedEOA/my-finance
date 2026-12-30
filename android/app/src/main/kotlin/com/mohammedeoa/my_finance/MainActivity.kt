package com.mohammedeoa.my_finance

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray

// FragmentActivity is required by local_auth (fingerprint lock).
class MainActivity : FlutterFragmentActivity() {
    private var shareChannel: MethodChannel? = null
    private var pendingShare: String? = null
    private var pendingFiles: List<String>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        pendingFiles = sharedPdfs(intent)
        pendingShare = if (pendingFiles == null) sharedText(intent) else null
        super.onCreate(savedInstanceState)
    }

    // Text shared to the app while it is open (an order from WhatsApp, a place from Maps).
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        sharedPdfs(intent)?.let { files ->
            shareChannel?.invokeMethod("files", files) ?: run { pendingFiles = files }
            return
        }
        val text = sharedText(intent) ?: return
        shareChannel?.invokeMethod("shared", text) ?: run { pendingShare = text }
    }

    // A statement PDF shared from the bank's app: copied into the app's own cache
    // (the bank's link may stop working), read there and deleted after.
    private fun sharedPdfs(i: Intent?): List<String>? {
        if (i == null || (i.action != Intent.ACTION_SEND && i.action != Intent.ACTION_SEND_MULTIPLE)) return null
        val uris = mutableListOf<Uri>()
        try {
            if (i.action == Intent.ACTION_SEND) {
                @Suppress("DEPRECATION")
                (i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))?.let { uris.add(it) }
            } else {
                @Suppress("DEPRECATION")
                i.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let { uris.addAll(it) }
            }
        } catch (_: Exception) {}
        if (uris.isEmpty()) return null
        val dir = java.io.File(cacheDir, "shared_pdf").apply { mkdirs() }
        val out = mutableListOf<String>()
        for ((n, uri) in uris.withIndex()) {
            val type = i.type ?: contentResolver.getType(uri) ?: ""
            var name = displayName(uri) ?: "statement-$n.pdf"
            if (!type.contains("pdf") && !name.lowercase().endsWith(".pdf")) continue
            if (!name.lowercase().endsWith(".pdf")) name += ".pdf"
            name = name.replace(Regex("[/\\\\]"), "_")
            try {
                val f = java.io.File(dir, name)
                contentResolver.openInputStream(uri)?.use { input -> f.outputStream().use { input.copyTo(it) } } ?: continue
                out.add(f.absolutePath)
            } catch (_: Exception) {}
        }
        return out.ifEmpty { null }
    }

    private fun displayName(uri: Uri): String? = try {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) c.getString(0) else null
        }
    } catch (_: Exception) {
        null
    }

    private fun sharedText(i: Intent?): String? {
        if (i?.action != Intent.ACTION_SEND) return null
        val text = i.getStringExtra(Intent.EXTRA_TEXT)
        val subject = i.getStringExtra(Intent.EXTRA_SUBJECT)
        val parts = listOfNotNull(subject?.takeIf { text == null || !text.contains(it) }, text)
        return parts.joinToString("\n").ifEmpty { null }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // «المشاوير»: text shared to the app, read once by the trips page.
        shareChannel = MethodChannel(messenger, "mali/share").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "initial") {
                    result.success(pendingShare)
                    pendingShare = null
                } else if (call.method == "initialFiles") {
                    result.success(pendingFiles)
                    pendingFiles = null
                } else {
                    result.notImplemented()
                }
            }
        }
        // "منع تصوير الشاشة": blocks screenshots and blanks the app in the recents list.
        MethodChannel(messenger, "mali/window").setMethodCallHandler { call, result ->
            if (call.method == "secure") {
                if (call.arguments == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }
                result.success(null)
            } else if (call.method == "openMaps") {
                // Directions in Google Maps as a fresh start: opened over a Maps that is
                // already showing a route, it sometimes kept only the first stop.
                try {
                    val i = Intent(Intent.ACTION_VIEW, Uri.parse(call.arguments as String)).apply {
                        setPackage("com.google.android.apps.maps")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                    }
                    startActivity(i)
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            } else if (call.method == "installApk") {
                // The update downloaded while the app was in the background: Android blocks
                // the installer started from there, so it is opened again from the activity.
                val file = java.io.File(filesDir, "ota_update/my-finance.apk")
                if (!file.exists() || file.length() == 0L) {
                    result.success(false)
                } else {
                    try {
                        val uri = androidx.core.content.FileProvider.getUriForFile(
                            this, "$packageName.ota_update_provider", file,
                        )
                        @Suppress("DEPRECATION")
                        val i = Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                            data = uri
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(i)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
            } else {
                result.notImplemented()
            }
        }
        // The price search goes on after the person leaves the app.
        MethodChannel(messenger, "mali/search").setMethodCallHandler { call, result ->
            val title = call.argument<String>("title") ?: ""
            val text = call.argument<String>("text") ?: ""
            when (call.method) {
                "start" -> result.success(PriceSearchService.start(applicationContext, title, text))
                "update" -> {
                    PriceSearchService.update(applicationContext, title, text)
                    result.success(null)
                }
                "stop" -> {
                    PriceSearchService.stop(applicationContext)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Bank messages kept by BankSmsReceiver.
        MethodChannel(messenger, "mali/sms").setMethodCallHandler { call, result ->
            val prefs = getSharedPreferences(BankSmsReceiver.PREFS, Context.MODE_PRIVATE)
            when (call.method) {
                "status" -> result.success(
                    mapOf(
                        "granted" to (checkSelfPermission(Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED),
                        "enabled" to prefs.getBoolean(BankSmsReceiver.KEY_ENABLED, false),
                    ),
                )
                "request" -> {
                    val wanted = mutableListOf(Manifest.permission.RECEIVE_SMS)
                    if (Build.VERSION.SDK_INT >= 33) wanted.add(Manifest.permission.POST_NOTIFICATIONS)
                    requestPermissions(wanted.toTypedArray(), 7301)
                    result.success(null)
                }
                "setEnabled" -> {
                    val on = call.arguments == true
                    val edit = prefs.edit().putBoolean(BankSmsReceiver.KEY_ENABLED, on)
                    // Turning it off forgets every waiting message.
                    if (!on) edit.remove(BankSmsReceiver.KEY_LIST).remove(BankSmsReceiver.KEY_NOTIFS).remove(BankSmsReceiver.KEY_RECENT)
                    edit.apply()
                    result.success(null)
                }
                "pending" -> {
                    BankSmsReceiver.forgetOld(prefs)
                    result.success(prefs.getString(BankSmsReceiver.KEY_LIST, "[]"))
                }
                "notifs" -> result.success(prefs.getString(BankSmsReceiver.KEY_NOTIFS, "[]"))
                "remove" -> {
                    val id = call.arguments as? String
                    val list = try { JSONArray(prefs.getString(BankSmsReceiver.KEY_LIST, "[]")) } catch (e: Exception) { JSONArray() }
                    val keep = JSONArray()
                    for (i in 0 until list.length()) {
                        val o = list.optJSONObject(i) ?: continue
                        if (o.optString("id") != id) keep.put(o)
                    }
                    prefs.edit().putString(BankSmsReceiver.KEY_LIST, keep.toString()).apply()
                    // Its «سجّل في مالي» notice goes too (recorded, or already in a trip).
                    if (id != null) {
                        try {
                            (getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager).cancel(id.hashCode())
                        } catch (e: Exception) {}
                    }
                    result.success(null)
                }
                "ignored" -> result.success(prefs.getString(BankSmsReceiver.KEY_IGNORED, "[]"))
                "ignoreSender", "unignoreSender" -> {
                    val sender = call.arguments as? String ?: ""
                    val add = call.method == "ignoreSender"
                    val old = try { JSONArray(prefs.getString(BankSmsReceiver.KEY_IGNORED, "[]")) } catch (e: Exception) { JSONArray() }
                    val senders = JSONArray()
                    for (i in 0 until old.length()) {
                        val s = old.optString(i)
                        if (!s.equals(sender, ignoreCase = true)) senders.put(s)
                    }
                    if (add && sender.isNotEmpty()) senders.put(sender)
                    val edit = prefs.edit().putString(BankSmsReceiver.KEY_IGNORED, senders.toString())
                    if (add) {
                        // Its waiting messages go too.
                        val list = try { JSONArray(prefs.getString(BankSmsReceiver.KEY_LIST, "[]")) } catch (e: Exception) { JSONArray() }
                        val keep = JSONArray()
                        for (i in 0 until list.length()) {
                            val o = list.optJSONObject(i) ?: continue
                            if (!o.optString("sender").equals(sender, ignoreCase = true)) keep.put(o)
                        }
                        edit.putString(BankSmsReceiver.KEY_LIST, keep.toString())
                    }
                    edit.apply()
                    result.success(null)
                }
                "openSettings" -> {
                    startActivity(
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
