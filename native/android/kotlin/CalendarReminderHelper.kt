package com.arousx.gdbtu_kebiao

import android.Manifest
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.CalendarContract
import androidx.core.content.ContextCompat

/**
 * Syncs upcoming class sessions into Android's built-in System Calendar
 * (CalendarContract) under an isolated "GClass 课刻" calendar account.
 *
 * Because the system Calendar app (ColorOS/HyperOS/OriginOS/HarmonyOS) is a
 * first-party whitelisted daemon, class reminders fire reliably with native
 * heads-up banner, ringtone, vibration, and live-activity integration even
 * after GClass 课刻 is swiped away or the phone reboots.
 */
object CalendarReminderHelper {
    private const val ACCOUNT_NAME = "gclass_kebiao_local"
    private const val ACCOUNT_TYPE = CalendarContract.ACCOUNT_TYPE_LOCAL
    private const val CALENDAR_NAME = "gclass_kebiao_calendar"
    private const val CALENDAR_DISPLAY_NAME = "GClass 课刻"
    private const val CALENDAR_COLOR = 0xFF3B82F6.toInt()
    private const val EVENT_MARKER = "由 GClass 课刻自动同步"

    fun hasCalendarPermission(context: Context): Boolean {
        val read = ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CALENDAR)
        val write = ContextCompat.checkSelfPermission(context, Manifest.permission.WRITE_CALENDAR)
        return read == PackageManager.PERMISSION_GRANTED &&
            write == PackageManager.PERMISSION_GRANTED
    }

    private fun asSyncAdapter(uri: Uri): Uri {
        return uri.buildUpon()
            .appendQueryParameter(CalendarContract.CALLER_IS_SYNCADAPTER, "true")
            .appendQueryParameter(CalendarContract.Calendars.ACCOUNT_NAME, ACCOUNT_NAME)
            .appendQueryParameter(CalendarContract.Calendars.ACCOUNT_TYPE, ACCOUNT_TYPE)
            .build()
    }

    private fun findDedicatedCalendarId(context: Context): Long? {
        val projection = arrayOf(CalendarContract.Calendars._ID)
        val selection = "${CalendarContract.Calendars.ACCOUNT_NAME} = ? AND " +
            "${CalendarContract.Calendars.ACCOUNT_TYPE} = ?"
        val args = arrayOf(ACCOUNT_NAME, ACCOUNT_TYPE)
        context.contentResolver.query(
            CalendarContract.Calendars.CONTENT_URI,
            projection,
            selection,
            args,
            null
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                return cursor.getLong(0)
            }
        }
        return null
    }

    private fun findPrimaryWritableCalendarId(context: Context): Long? {
        val projection = arrayOf(
            CalendarContract.Calendars._ID,
            CalendarContract.Calendars.IS_PRIMARY,
            CalendarContract.Calendars.VISIBLE,
            CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL
        )
        var fallbackId: Long? = null
        context.contentResolver.query(
            CalendarContract.Calendars.CONTENT_URI,
            projection,
            "${CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL} >= ?",
            arrayOf(CalendarContract.Calendars.CAL_ACCESS_OWNER.toString()),
            null
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getLong(0)
                val isPrimary = cursor.getInt(1) == 1
                val visible = cursor.getInt(2) == 1
                if (isPrimary && visible) return id
                if (visible && fallbackId == null) fallbackId = id
                if (fallbackId == null) fallbackId = id
            }
        }
        return fallbackId
    }

    private fun getOrCreateCalendarId(context: Context): Long? {
        findDedicatedCalendarId(context)?.let { return it }

        // Create an isolated local calendar so personal schedules stay untouched
        try {
            val values = ContentValues().apply {
                put(CalendarContract.Calendars.ACCOUNT_NAME, ACCOUNT_NAME)
                put(CalendarContract.Calendars.ACCOUNT_TYPE, ACCOUNT_TYPE)
                put(CalendarContract.Calendars.NAME, CALENDAR_NAME)
                put(CalendarContract.Calendars.CALENDAR_DISPLAY_NAME, CALENDAR_DISPLAY_NAME)
                put(CalendarContract.Calendars.CALENDAR_COLOR, CALENDAR_COLOR)
                put(
                    CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL,
                    CalendarContract.Calendars.CAL_ACCESS_OWNER
                )
                put(CalendarContract.Calendars.OWNER_ACCOUNT, ACCOUNT_NAME)
                put(CalendarContract.Calendars.CALENDAR_TIME_ZONE, "Asia/Shanghai")
                put(CalendarContract.Calendars.VISIBLE, 1)
                put(CalendarContract.Calendars.SYNC_EVENTS, 1)
                put(
                    CalendarContract.Calendars.ALLOWED_REMINDERS,
                    "${CalendarContract.Reminders.METHOD_DEFAULT},${CalendarContract.Reminders.METHOD_ALERT}"
                )
            }
            val inserted = context.contentResolver.insert(
                asSyncAdapter(CalendarContract.Calendars.CONTENT_URI),
                values
            )
            val newId = inserted?.lastPathSegment?.toLongOrNull()
            if (newId != null && newId > 0) return newId
        } catch (_: Exception) {
            // Some OEM ROMs restrict creating new local calendar accounts; fallback below
        }

        return findPrimaryWritableCalendarId(context)
    }

    /**
     * Deletes ONLY events created by GClass 课刻 (never touches personal calendar events).
     */
    fun clearGClassEvents(context: Context): Int {
        if (!hasCalendarPermission(context)) return 0
        var deleted = 0

        // 1. Delete tagged events across any calendar (handles fallback primary calendar safely)
        try {
            deleted += context.contentResolver.delete(
                CalendarContract.Events.CONTENT_URI,
                "${CalendarContract.Events.DESCRIPTION} LIKE ?",
                arrayOf("%$EVENT_MARKER%")
            )
        } catch (_: Exception) {}

        // 2. Also clean any remaining events inside our dedicated calendar if present
        try {
            val dedicatedId = findDedicatedCalendarId(context)
            if (dedicatedId != null) {
                deleted += context.contentResolver.delete(
                    CalendarContract.Events.CONTENT_URI,
                    "${CalendarContract.Events.CALENDAR_ID} = ?",
                    arrayOf(dedicatedId.toString())
                )
            }
        } catch (_: Exception) {}

        return deleted
    }

    /**
     * Replaces upcoming GClass 课刻 calendar events with the provided list.
     * Each item map expects: title, location, description, startMillis, endMillis, reminderMinutes.
     */
    fun syncClassEvents(
        context: Context,
        events: List<Map<String, Any?>>
    ): Map<String, Any> {
        if (!hasCalendarPermission(context)) {
            return mapOf("status" to "NO_PERMISSION", "syncedCount" to 0)
        }

        val calendarId = getOrCreateCalendarId(context)
            ?: return mapOf("status" to "NO_CALENDAR", "syncedCount" to 0)

        clearGClassEvents(context)

        var insertedCount = 0
        val resolver = context.contentResolver

        for (item in events) {
            val title = (item["title"] as? String)?.trim().orEmpty()
            val location = (item["location"] as? String)?.trim().orEmpty()
            val descBody = (item["description"] as? String)?.trim().orEmpty()
            val startMillis = (item["startMillis"] as? Number)?.toLong() ?: continue
            val endMillis = (item["endMillis"] as? Number)?.toLong() ?: continue
            val reminderMinutes = (item["reminderMinutes"] as? Number)?.toInt() ?: 15
            if (title.isEmpty() || endMillis <= startMillis) continue

            val fullDescription = if (descBody.isEmpty()) {
                "· $EVENT_MARKER"
            } else {
                "$descBody\n· $EVENT_MARKER"
            }

            val eventValues = ContentValues().apply {
                put(CalendarContract.Events.CALENDAR_ID, calendarId)
                put(CalendarContract.Events.TITLE, title)
                put(CalendarContract.Events.EVENT_LOCATION, location)
                put(CalendarContract.Events.DESCRIPTION, fullDescription)
                put(CalendarContract.Events.DTSTART, startMillis)
                put(CalendarContract.Events.DTEND, endMillis)
                put(CalendarContract.Events.EVENT_TIMEZONE, "Asia/Shanghai")
                put(CalendarContract.Events.HAS_ALARM, 1)
                put(CalendarContract.Events.AVAILABILITY, CalendarContract.Events.AVAILABILITY_BUSY)
            }

            try {
                val uri = resolver.insert(CalendarContract.Events.CONTENT_URI, eventValues)
                val eventId = uri?.let { ContentUris.parseId(it) } ?: continue
                val reminderValues = ContentValues().apply {
                    put(CalendarContract.Reminders.EVENT_ID, eventId)
                    put(CalendarContract.Reminders.MINUTES, reminderMinutes.coerceAtLeast(0))
                    put(CalendarContract.Reminders.METHOD, CalendarContract.Reminders.METHOD_ALERT)
                }
                resolver.insert(CalendarContract.Reminders.CONTENT_URI, reminderValues)
                insertedCount++
            } catch (_: Exception) {
                // Skip individual malformed event safely
            }
        }

        return mapOf(
            "status" to "OK",
            "syncedCount" to insertedCount,
            "calendarId" to calendarId
        )
    }

    /**
     * Inserts a quick test event starting 1 minute from now (with 0-minute alert)
     * so the student can verify System Calendar banner + ringtone + vibration.
     */
    fun scheduleCalendarTestEvent(context: Context): Map<String, Any> {
        if (!hasCalendarPermission(context)) {
            return mapOf("status" to "NO_PERMISSION")
        }
        val calendarId = getOrCreateCalendarId(context)
            ?: return mapOf("status" to "NO_CALENDAR")

        // Round up to next full minute (at least 35s away so system calendar triggers reliably)
        val now = System.currentTimeMillis()
        val nextMinute = ((now + 35_000L) / 60_000L + 1L) * 60_000L
        val endMillis = nextMinute + 15 * 60_000L

        val eventValues = ContentValues().apply {
            put(CalendarContract.Events.CALENDAR_ID, calendarId)
            put(CalendarContract.Events.TITLE, "GClass 课刻 · 日历提醒测试成功")
            put(CalendarContract.Events.EVENT_LOCATION, "系统日历准点托管 · 杀后台也必响")
            put(CalendarContract.Events.DESCRIPTION, "验证系统日历横幅、响铃与震动\n· $EVENT_MARKER")
            put(CalendarContract.Events.DTSTART, nextMinute)
            put(CalendarContract.Events.DTEND, endMillis)
            put(CalendarContract.Events.EVENT_TIMEZONE, "Asia/Shanghai")
            put(CalendarContract.Events.HAS_ALARM, 1)
        }

        return try {
            val uri = context.contentResolver.insert(CalendarContract.Events.CONTENT_URI, eventValues)
            val eventId = uri?.let { ContentUris.parseId(it) }
                ?: return mapOf("status" to "FAILED")
            val reminderValues = ContentValues().apply {
                put(CalendarContract.Reminders.EVENT_ID, eventId)
                put(CalendarContract.Reminders.MINUTES, 0)
                put(CalendarContract.Reminders.METHOD, CalendarContract.Reminders.METHOD_ALERT)
            }
            context.contentResolver.insert(CalendarContract.Reminders.CONTENT_URI, reminderValues)
            val secondsUntil = ((nextMinute - now) / 1000L).coerceAtLeast(1L)
            mapOf("status" to "OK", "secondsUntil" to secondsUntil)
        } catch (e: Exception) {
            mapOf("status" to "FAILED", "error" to (e.message ?: "unknown"))
        }
    }
}
