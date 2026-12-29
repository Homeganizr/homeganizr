package com.usehomeganizr.app

import android.content.Context
import android.content.Intent
import com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver
import org.json.JSONArray
import org.json.JSONException

/**
 * Plans the notifications again after a restart of the phone or an update of the app. The package would show the ones
 * whose time has passed meanwhile, all at once: they are dropped first. The one about things stays: it names no time, and
 * the app does not say it again on another day.
 */
class RemindersBootReceiver : ScheduledNotificationBootReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        dropPassed(context)
        super.onReceive(context, intent)
    }

    private fun dropPassed(context: Context) {
        // Where the package keeps what waits.
        val stored = context.getSharedPreferences("scheduled_notifications", Context.MODE_PRIVATE)
        val text = stored.getString("scheduled_notifications", null) ?: return
        val ahead = JSONArray()
        try {
            val all = JSONArray(text)
            val now = System.currentTimeMillis()
            for (index in 0 until all.length()) {
                val one = all.getJSONObject(index)
                // The payload starts with the moment, in milliseconds, and the address that it opens: `markOf` in
                // lib/core/reminders/reminder.dart.
                val mark = one.optString("payload").split('\n')
                val at = mark.first().toLongOrNull() ?: continue
                if (at > now || mark.getOrNull(1) == "/things") ahead.put(one)
            }
        } catch (_: JSONException) {
            return
        }
        stored.edit().putString("scheduled_notifications", ahead.toString()).commit()
    }
}
