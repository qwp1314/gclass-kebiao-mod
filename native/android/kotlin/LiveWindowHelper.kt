package com.arousx.gdbtu_kebiao

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.ceil

/**
 * Huawei live window （实况窗） + ongoing-notification fallback.
 *
 * The Dart side syncs a 7-day course plan; this helper stores it and drives
 * updates itself with a one-minute alarm chain, so the countdown keeps
 * moving while the app process is dead and no foreground service is needed.
 *
 * Each tick posts (or refreshes) a single ongoing notification carrying the
 * Huawei live-window extras (notification.live.*). On a Huawei phone with
 * the live-window entitlement approved, the system renders it as capsule +
 * card; without entitlement / on other phones the same notification is the
 * fallback: next class + countdown in the shade and on the lock screen.
 *
 * Text fingerprinting: a tick whose visible text is unchanged posts nothing,
 * so the shade never flickers on redundant refreshes.
 */
object LiveWindowHelper {
    private const val CHANNEL_ID = "gclass_live_window_v1"
    private const val CHANNEL_NAME = "实况窗 / 上课倒计时"
    private const val CHANNEL_DESC = "课前与课中在状态栏胶囊、锁屏显示下一节课倒计时"
    private const val NOTIFICATION_ID = 7301
    private const val TICK_REQUEST_CODE = 7302
    private const val PREFS_NAME = "gclass_live_window"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_LEAD_MINUTES = "lead_minutes"
    private const val KEY_PLAN_JSON = "plan_json"
    private const val KEY_LAST_TEXT = "last_text"
    private const val KEY_ACTIVE = "active"
    private const val KEY_VERSION = "version"

    // Huawei live-window event enum has no education scenario; TIMER is the
    // closest approved category for a countdown. Revisit after entitlement
    // review assigns the real scenario.
    private const val LIVE_EVENT = "TIMER"

    private data class Course(
        val name: String,
        val room: String,
        val teacher: String,
        val startMillis: Long,
        val endMillis: Long,
        val startLabel: String,
        val endLabel: String
    )

    fun syncPlan(
        context: Context,
        enabled: Boolean,
        leadMinutes: Int,
        courses: List<Map<String, Any?>>
    ) {
        val arr = JSONArray()
        for (item in courses) {
            val name = item["name"] as? String ?: continue
            val start = (item["startMillis"] as? Number)?.toLong() ?: continue
            val end = (item["endMillis"] as? Number)?.toLong() ?: continue
            if (name.isBlank() || end <= start) continue
            arr.put(
                JSONObject().apply {
                    put("name", name)
                    put("room", item["room"] as? String ?: "")
                    put("teacher", item["teacher"] as? String ?: "")
                    put("startMillis", start)
                    put("endMillis", end)
                    put("startLabel", item["startLabel"] as? String ?: "")
                    put("endLabel", item["endLabel"] as? String ?: "")
                }
            )
        }
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
            .putBoolean(KEY_ENABLED, enabled)
            .putInt(KEY_LEAD_MINUTES, leadMinutes.coerceIn(5, 120))
            .putString(KEY_PLAN_JSON, arr.toString())
            // Force the next tick to repost even if the text looks the same:
            // the plan itself may have changed underneath identical wording.
            .remove(KEY_LAST_TEXT)
            .apply()
        tick(context)
    }

    fun restore(context: Context) {
        // After boot / app update the notification is gone but the plan and
        // the "active" flag survive; clear the fingerprint so tick reposts.
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
            .remove(KEY_LAST_TEXT)
            .apply()
        tick(context)
    }

    fun tick(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        if (!prefs.getBoolean(KEY_ENABLED, true)) {
            endWindow(context, prefs)
            cancelTick(context)
            return
        }
        val leadMillis = prefs.getInt(KEY_LEAD_MINUTES, 30).coerceIn(5, 120) * 60_000L
        val courses = loadPlan(prefs)
        // Current course first; otherwise the next course whose lead window
        // has opened. Courses are stored sorted by start.
        val current = courses.firstOrNull { now in it.startMillis until it.endMillis }
        val next = courses.firstOrNull {
            it.startMillis > now && now >= it.startMillis - leadMillis
        }
        val target = current ?: next
        if (target == null) {
            endWindow(context, prefs)
            // Sleep until the next lead window opens (or the plan runs out;
            // the Dart side re-syncs the plan on every app/data change).
            val wakeAt = courses.firstOrNull { it.startMillis > now }
                ?.let { it.startMillis - leadMillis }
            if (wakeAt != null) scheduleTick(context, wakeAt) else cancelTick(context)
            return
        }
        postWindow(context, prefs, target, inClass = current != null, now = now)
        // Next minute boundary, but never past the next state transition.
        val minuteBoundary = (now / 60_000L + 1) * 60_000L
        val transition = if (current != null) target.endMillis else target.startMillis
        scheduleTick(context, minOf(minuteBoundary, transition).coerceAtLeast(now + 1_000L))
    }

    private fun postWindow(
        context: Context,
        prefs: android.content.SharedPreferences,
        course: Course,
        inClass: Boolean,
        now: Long
    ) {
        val (title, body, capsuleTitle, capsuleContent, progress) = if (inClass) {
            val total = (course.endMillis - course.startMillis).coerceAtLeast(1L)
            val elapsedMin = ((now - course.startMillis) / 60_000L).toInt()
            val remainMin = ceil((course.endMillis - now) / 60_000.0).toInt()
            val pct = (((now - course.startMillis) * 100) / total).toInt().coerceIn(0, 100)
            listOf(
                "正在上课：${course.name}",
                detailLine(course) + " · 已上 ${elapsedMin} 分钟，距下课 ${remainMin} 分钟",
                course.name,
                "距下课 ${remainMin} 分钟",
                pct
            )
        } else {
            val remainMin = ceil((course.startMillis - now) / 60_000.0).toInt()
            val lead = prefs.getInt(KEY_LEAD_MINUTES, 30).coerceIn(5, 120)
            val pct = (100 - remainMin * 100 / lead.coerceAtLeast(1)).coerceIn(0, 100)
            listOf(
                "${remainMin} 分钟后上课：${course.name}",
                detailLine(course) + " · 距上课 ${remainMin} 分钟",
                course.name,
                "${remainMin} 分钟后上课",
                pct
            )
        }
        val fingerprint = "$title|$body|$capsuleContent|$progress"
        if (prefs.getString(KEY_LAST_TEXT, null) == fingerprint &&
            prefs.getBoolean(KEY_ACTIVE, false)
        ) {
            return
        }
        ensureChannel(context)
        val wasActive = prefs.getBoolean(KEY_ACTIVE, false)
        val version = prefs.getInt(KEY_VERSION, 0) + 1

        val capsule = Bundle().apply {
            putInt("notification.live.capsuleStatus", 1)
            putInt("notification.live.capsuleType", 1) // icon + text
            putParcelable(
                "notification.live.capsuleIcon",
                Icon.createWithResource(context, R.drawable.ic_stat_notification)
            )
            putInt("notification.live.capsuleBgColor", Color.parseColor("#FF2E6BE6"))
            putString("notification.live.capsuleTitle", capsuleTitle as String)
            putString("notification.live.capsuleContent", capsuleContent as String)
            putBoolean("notification.live.capsuleRemind", false)
        }
        val feature = Bundle().apply {
            putInt("notification.live.feature.progress", progress as Int)
            putInt("notification.live.feature.progressType", 1) // solid line
            putInt("notification.live.feature.progressColor", Color.parseColor("#FF2E6BE6"))
            putInt("notification.live.feature.extendType", 2) // capsule text
            putString("notification.live.feature.extendText", capsuleContent as String)
        }
        val live = Bundle().apply {
            putInt("notification.live.operation", if (wasActive) 1 else 0)
            putString("notification.live.event", LIVE_EVENT)
            putInt("notification.live.type", 3) // progress visualization
            putCharSequence("notification.live.titleOverlay", title as String)
            putCharSequence("notification.live.contentOverlay", body as String)
            putInt("notification.live.version", version)
            putBundle("notification.live.feature", feature)
            putBundle("notification.live.capsule", capsule)
        }

        val openPi = buildOpenPendingIntent(context)
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_notification)
            .setContentTitle(title as String)
            .setContentText(body as String)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setProgress(100, progress as Int, false)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setShowWhen(false)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(openPi)
            .addExtras(live)
            .build()
        try {
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, notification)
            prefs.edit()
                .putString(KEY_LAST_TEXT, fingerprint)
                .putBoolean(KEY_ACTIVE, true)
                .putInt(KEY_VERSION, version)
                .apply()
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS not granted: stay silent; settings page
            // surfaces the missing permission. Do not record the fingerprint,
            // so granting permission later lets the next tick post.
        }
    }

    private fun endWindow(
        context: Context,
        prefs: android.content.SharedPreferences
    ) {
        if (!prefs.getBoolean(KEY_ACTIVE, false)) return
        // Post the end operation once so the capsule closes cleanly on
        // entitled Huawei phones, then remove the notification entirely.
        try {
            val live = Bundle().apply {
                putInt("notification.live.operation", 2)
                putString("notification.live.event", LIVE_EVENT)
                putInt("notification.live.type", 3)
                putInt(
                    "notification.live.version",
                    prefs.getInt(KEY_VERSION, 0) + 1
                )
                putBundle(
                    "notification.live.capsule",
                    Bundle().apply {
                        putInt("notification.live.capsuleStatus", -1)
                        putInt("notification.live.capsuleType", 1)
                    }
                )
            }
            val notification = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_notification)
                .setContentTitle("今日课程已结束")
                .setSilent(true)
                .setOngoing(false)
                .addExtras(live)
                .build()
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, notification)
        } catch (_: Exception) {
        }
        try {
            NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
        } catch (_: Exception) {
        }
        prefs.edit()
            .putBoolean(KEY_ACTIVE, false)
            .remove(KEY_LAST_TEXT)
            .apply()
    }

    private fun detailLine(course: Course): String {
        val parts = mutableListOf<String>()
        if (course.startLabel.isNotEmpty() && course.endLabel.isNotEmpty()) {
            parts.add("${course.startLabel}-${course.endLabel}")
        }
        if (course.room.isNotBlank()) parts.add(course.room)
        if (course.teacher.isNotBlank()) parts.add(course.teacher)
        return parts.joinToString(" · ")
    }

    private fun loadPlan(prefs: android.content.SharedPreferences): List<Course> {
        val raw = prefs.getString(KEY_PLAN_JSON, null) ?: return emptyList()
        val result = mutableListOf<Course>()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                result.add(
                    Course(
                        name = obj.optString("name"),
                        room = obj.optString("room"),
                        teacher = obj.optString("teacher"),
                        startMillis = obj.optLong("startMillis"),
                        endMillis = obj.optLong("endMillis"),
                        startLabel = obj.optString("startLabel"),
                        endLabel = obj.optString("endLabel")
                    )
                )
            }
        } catch (_: Exception) {
        }
        return result.sortedBy { it.startMillis }
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE)
            as? NotificationManager ?: return
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = CHANNEL_DESC
            setSound(null, null)
            enableVibration(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setShowBadge(false)
        }
        nm.createNotificationChannel(channel)
    }

    private fun buildOpenPendingIntent(context: Context): PendingIntent {
        val launchIntent = context.packageManager
            .getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)
        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE
            } else {
                0
            })
        return PendingIntent.getActivity(context, NOTIFICATION_ID, launchIntent, flags)
    }

    private fun tickPendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, LiveWindowReceiver::class.java).apply {
            action = "com.arousx.gdbtu_kebiao.ACTION_LIVE_WINDOW_TICK"
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE
            } else {
                0
            })
        return PendingIntent.getBroadcast(context, TICK_REQUEST_CODE, intent, flags)
    }

    private fun scheduleTick(context: Context, atMillis: Long) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return
        val pi = tickPendingIntent(context)
        try {
            if (NativeAlarmHelper.canScheduleExactAlarms(context)) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, pi)
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, atMillis, pi)
                }
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, atMillis, pi)
            }
        } catch (_: SecurityException) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, pi)
                }
            } catch (_: Exception) {
            }
        } catch (_: Exception) {
        }
    }

    private fun cancelTick(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        try {
            val pi = tickPendingIntent(context)
            am?.cancel(pi)
            pi.cancel()
        } catch (_: Exception) {
        }
    }
}

class LiveWindowReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        LiveWindowHelper.tick(context)
    }
}
