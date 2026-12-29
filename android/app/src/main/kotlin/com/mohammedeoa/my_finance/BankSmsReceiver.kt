package com.mohammedeoa.my_finance

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Telephony
import org.json.JSONArray
import org.json.JSONObject

/**
 * Keeps bank text messages (those with an amount in riyals) for the app and
 * shows a notification that opens the new-transaction screen filled in.
 * Works only after the owner turns it on in the app and allows SMS.
 */
class BankSmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_ENABLED, false)) return
        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        // A long message arrives in parts: join them per sender.
        val bySender = LinkedHashMap<String, StringBuilder>()
        var at = System.currentTimeMillis()
        for (p in parts) {
            val from = p.originatingAddress ?: ""
            bySender.getOrPut(from) { StringBuilder() }.append(p.messageBody ?: "")
            if (p.timestampMillis > 0) at = p.timestampMillis
        }
        for ((sender, body) in bySender) {
            val text = body.toString()
            if (!looksLikeBank(text) || isIgnored(prefs, sender)) continue
            val id = "${at}_${Math.abs(text.hashCode())}"
            // The other message of a transfer already notified of: one notice for both.
            val pair = pairOf(prefs, id, text, at)
            store(context, id, sender, text, at, pair)
            if (pair == null) notify(context, id, text) else notifyPair(context, pair, text)
        }
    }

    /**
     * The id of the message that tells of the same transfer as [body], if one came in
     * the last minutes (even when already recorded in the app). Keeps [body] itself for
     * the next one, for those minutes only.
     */
    private fun pairOf(prefs: android.content.SharedPreferences, id: String, body: String, at: Long): String? {
        val list = try { JSONArray(prefs.getString(KEY_RECENT, "[]")) } catch (e: Exception) { JSONArray() }
        val side = BankPair.read(body)
        val keep = JSONArray()
        var found: String? = null
        for (i in 0 until list.length()) {
            val o = list.optJSONObject(i) ?: continue
            if (o.optString("id") == id) return null // the same broadcast again
            if (Math.abs(at - o.optLong("at", 0)) > BankPair.WINDOW_MS) continue
            val other = BankPair.read(o.optString("body"))
            if (found == null && side != null && other != null && BankPair.same(side, other)) {
                found = o.optString("id")
            } else {
                keep.put(o)
            }
        }
        if (found == null && side != null) keep.put(JSONObject().put("id", id).put("body", body).put("at", at))
        prefs.edit().putString(KEY_RECENT, keep.toString()).apply()
        return found
    }

    private fun looksLikeBank(text: String): Boolean {
        val t = text.lowercase()
        val money = Regex("(sar|sr|ر\\.?\\s?س|ريال)").containsMatchIn(t) && Regex("[0-9٠-٩]").containsMatchIn(t)
        // Anything that smells like a one-time code or a password is never kept,
        // even when it mentions an amount.
        val arabic = listOf(
            "رمز", "كود", "كلمة المرور", "كلمة السر", "الرقم السري", "تحقق", "تفعيل", "لا تشارك", "لاتشارك",
        ).any { t.contains(it) }
        // Whole words only, so a shop named "Shopping" is not taken for a PIN.
        val latin = Regex("\\b(otp|code|password|passcode|pin|verification|verify|do not share|don't share)\\b")
            .containsMatchIn(t)
        val code = arabic || latin
        // A payment still to come («دفعة قادمة … مستحقة خلال يومين») is not a transaction yet.
        val notice = listOf("قادمة", "قادمه", "مستحقة خلال", "سيتم", "تذكير", "upcoming", "due in", "due on", "reminder", "will be")
            .any { t.contains(it) }
        // A real bank transaction names the card or account it touched; a shop's or
        // an instalment app's notice (Amazon, Tabby …) does not.
        val account = Regex("((من|الى|إلى|from|to)\\s*[:：]\\s*[0-9٠-٩]{3,4}|(^|\\n)\\s*(لـ|ل|من)\\s*[0-9٠-٩]{4}(?![0-9٠-٩])|حوالة|حواله|تحويل|\\*+\\s*[0-9٠-٩]{3,4}|[0-9٠-٩]{4}\\s*\\*|بطاقة|بطاقه|حساب|مدى|مدي|فيزا|ماستر|محفظة|محفظه|card|wallet|account|acct|a/c|iban|mada|visa|mastercard|apple pay)")
            .containsMatchIn(t)
        return money && account && !code && !notice
    }

    /** Senders the owner chose to ignore for good. */
    private fun isIgnored(prefs: android.content.SharedPreferences, sender: String): Boolean {
        val list = try { JSONArray(prefs.getString(KEY_IGNORED, "[]")) } catch (e: Exception) { JSONArray() }
        for (i in 0 until list.length()) if (list.optString(i).equals(sender, ignoreCase = true)) return true
        return false
    }

    private fun store(context: Context, id: String, sender: String, body: String, at: Long, pair: String?) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val list = try { JSONArray(prefs.getString(KEY_LIST, "[]")) } catch (e: Exception) { JSONArray() }
        for (i in 0 until list.length()) {
            if (list.optJSONObject(i)?.optString("id") == id) return
        }
        val o = JSONObject().put("id", id).put("sender", sender).put("body", body).put("at", at)
        if (pair != null) o.put("pair", pair)
        list.put(o)
        // Keep the latest 60, and nothing older than 30 days.
        val oldest = System.currentTimeMillis() - 30L * 24 * 60 * 60 * 1000
        val keep = JSONArray()
        val from = if (list.length() > 60) list.length() - 60 else 0
        for (i in from until list.length()) {
            val kept = list.optJSONObject(i) ?: continue
            if (kept.optLong("at", 0) >= oldest) keep.put(kept)
        }
        prefs.edit().putString(KEY_LIST, keep.toString()).apply()
    }

    /** The first message's notice, still showing, now speaks for both; nothing new is shown otherwise. */
    private fun notifyPair(context: Context, first: String, body: String) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val showing = try { nm.activeNotifications.any { it.id == first.hashCode() } } catch (e: Exception) { false }
        if (showing) notify(context, first, body, paired = true)
    }

    private fun notify(context: Context, id: String, body: String, paired: Boolean = false) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "رسائل البنك", NotificationManager.IMPORTANCE_HIGH),
            )
        }
        val open = Intent(context, MainActivity::class.java).apply {
            action = "es.antonborri.home_widget.action.LAUNCH"
            data = Uri.parse("mali://sms?id=$id")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val pending = PendingIntent.getActivity(
            context, id.hashCode(), open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val first = if (paired) "تحويل بين حساباتك" else body.lineSequence().firstOrNull { it.isNotBlank() }?.trim() ?: "عملية"
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            android.app.Notification.Builder(context, CHANNEL)
        } else {
            android.app.Notification.Builder(context)
        }
        // On a locked screen only this short line shows, not the message.
        @Suppress("DEPRECATION")
        val hidden = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            android.app.Notification.Builder(context, CHANNEL)
        } else {
            android.app.Notification.Builder(context)
        }).setSmallIcon(R.mipmap.ic_launcher).setContentTitle("مالي: رسالة بنك بانتظار التسجيل").build()
        val n = builder
            .setVisibility(android.app.Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(hidden)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("سجّل في مالي: $first")
            .setContentText(body.replace('\n', ' '))
            .setStyle(android.app.Notification.BigTextStyle().bigText(body))
            .setContentIntent(pending)
            .setAutoCancel(true)
            .setOnlyAlertOnce(paired)
            .build()
        if (!paired) logNotification(context, "سجّل في مالي: $first")
        try {
            nm.notify(id.hashCode(), n)
        } catch (e: SecurityException) {
            // Notifications not allowed: the message still waits in the app.
        }
    }

    /** For the app's «سجل الإشعارات»: the title and the time only, the latest 100. */
    private fun logNotification(context: Context, title: String) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val list = try { JSONArray(prefs.getString(KEY_NOTIFS, "[]")) } catch (e: Exception) { JSONArray() }
        list.put(JSONObject().put("t", title).put("at", System.currentTimeMillis()))
        val keep = JSONArray()
        val from = if (list.length() > 100) list.length() - 100 else 0
        for (i in from until list.length()) keep.put(list.get(i))
        prefs.edit().putString(KEY_NOTIFS, keep.toString()).apply()
    }

    companion object {
        const val PREFS = "mali_bank_sms"
        const val KEY_ENABLED = "enabled"
        const val KEY_LIST = "list"
        const val KEY_NOTIFS = "notifs"
        const val KEY_RECENT = "recent_transfers"
        const val KEY_IGNORED = "ignored_senders"
        const val CHANNEL = "bank_sms"

        /** Drops the transfers kept to match a second message, once it can no longer come. */
        fun forgetOld(prefs: android.content.SharedPreferences) {
            val list = try { JSONArray(prefs.getString(KEY_RECENT, "[]")) } catch (e: Exception) { JSONArray() }
            if (list.length() == 0) return
            val keep = JSONArray()
            for (i in 0 until list.length()) {
                val o = list.optJSONObject(i) ?: continue
                if (System.currentTimeMillis() - o.optLong("at", 0) <= BankPair.WINDOW_MS) keep.put(o)
            }
            prefs.edit().putString(KEY_RECENT, keep.toString()).apply()
        }
    }
}
