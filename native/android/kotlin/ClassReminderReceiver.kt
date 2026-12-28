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
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import org.json.JSONArray
import org.json.JSONObject

/**
 * Native Kotlin AlarmManager & BroadcastReceiver engine for class reminders.
 *
 * Fixes two critical OEM issues observed with third-party Flutter plugins on
 * ColorOS / HyperOS / OriginOS:
 * 1. Passes a real Activity PendingIntent (MainActivity) as AlarmClockInfo.showIntent
 *    instead of a BroadcastReceiver PendingIntent.
 * 2. Holds a brief PARTIAL_WAKE_LOCK during notification delivery and provides a
 *    polite direct Vibrator fallback if the OEM ROM forcibly disabled channel vibration.
 * 3. Uses zero Gson reflection (R8/ProGuard-proof).
 */
object NativeAlarmHelper {
    const val CHANNEL_ID = "gclass_class_reminder_v3"
    private const val CHANNEL_NAME = "课前上课提醒"
    private const val CHANNEL_DESC = "开课前横幅弹窗、响铃并震动提醒教室与节次"
    private const val PREFS_NAME = "gclass_native_alarms"
    private const val KEY_ALARMS_JSON = "scheduled_alarms_json"
    const val ACTION_LIVE_END = "com.arousx.gdbtu_kebiao.ACTION_LIVE_END"
    private const val LIVE_REQUEST_OFFSET = 70000

    private val VIBRATION_PATTERN = longArrayOf(0, 220, 120, 220)

    fun ensureChannel(context: Context): NotificationChannel? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return null
        val existing = nm.getNotificationChannel(CHANNEL_ID)
        if (existing != null) return existing

        val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val audioAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()

        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = CHANNEL_DESC
            enableVibration(true)
            vibrationPattern = VIBRATION_PATTERN
            setSound(soundUri, audioAttrs)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setShowBadge(true)
        }
        nm.createNotificationChannel(channel)
        return nm.getNotificationChannel(CHANNEL_ID)
    }

    fun canScheduleExactAlarms(context: Context): Boolean {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            am.canScheduleExactAlarms()
        } else {
            true
        }
    }

    fun scheduleAlarm(
        context: Context,
        id: Int,
        title: String,
        body: String,
        triggerAtMillis: Long,
        persist: Boolean = true,
        liveInfo: JSONObject? = null
    ): String {
        ensureChannel(context)
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return "FAILED"

        val broadcastPi = buildBroadcastPendingIntent(context, id, title, body, liveInfo)
        val showPi = buildShowActivityPendingIntent(context, id)
        val exactAllowed = canScheduleExactAlarms(context)

        val modeUsed = try {
            if (exactAllowed) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                    val info = AlarmManager.AlarmClockInfo(triggerAtMillis, showPi)
                    am.setAlarmClock(info, broadcastPi)
                    "ALARM_CLOCK"
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, triggerAtMillis, broadcastPi)
                    "EXACT"
                }
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, broadcastPi)
                "INEXACT"
            } else {
                am.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, broadcastPi)
                "INEXACT"
            }
        } catch (_: SecurityException) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, broadcastPi)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, broadcastPi)
                }
                "INEXACT"
            } catch (_: Exception) {
                "FAILED"
            }
        } catch (_: Exception) {
            "FAILED"
        }

        if (modeUsed != "FAILED" && liveInfo != null) {
            val endAt = liveInfo.optLong("endAtMillis", 0L)
            if (endAt > System.currentTimeMillis()) {
                scheduleLiveEndAlarm(context, id, title, body, endAt)
            }
        }
        if (persist && modeUsed != "FAILED") {
            saveAlarmToPrefs(context, id, title, body, triggerAtMillis, liveInfo)
        }
        return modeUsed
    }

    private fun scheduleLiveEndAlarm(
        context: Context,
        id: Int,
        title: String,
        body: String,
        triggerAtMillis: Long
    ) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val pi = buildLiveEndPendingIntent(context, id, title, body)
        try {
            if (canScheduleExactAlarms(context)) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                }
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
            }
        } catch (_: Exception) {}
    }

    fun replaceAllAlarms(
        context: Context,
        alarms: List<Map<String, Any?>>
    ): Int {
        cancelAllAlarms(context)
        val now = System.currentTimeMillis()
        val arr = JSONArray()
        var count = 0

        for (item in alarms) {
            val id = (item["id"] as? Number)?.toInt() ?: continue
            val title = (item["title"] as? String) ?: continue
            val body = (item["body"] as? String) ?: ""
            val triggerAt = (item["triggerAtMillis"] as? Number)?.toLong() ?: continue
            if (triggerAt <= now) continue
            val liveMap = item["live"] as? Map<*, *>
            val liveInfo = try {
                liveMap?.let { JSONObject(it) }
            } catch (_: Exception) {
                null
            }

            val mode = scheduleAlarm(
                context,
                id,
                title,
                body,
                triggerAt,
                persist = false,
                liveInfo = liveInfo
            )
            if (mode != "FAILED") {
                count++
                arr.put(
                    JSONObject().apply {
                        put("id", id)
                        put("title", title)
                        put("body", body)
                        put("triggerAtMillis", triggerAt)
                        if (liveInfo != null) put("live", liveInfo)
                    }
                )
            }
        }

        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_ALARMS_JSON, arr.toString())
            .apply()
        return count
    }

    fun cancelAllAlarms(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_ALARMS_JSON, null)
        if (!raw.isNullOrBlank() && am != null) {
            try {
                val arr = JSONArray(raw)
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val id = obj.optInt("id", -1)
                    if (id >= 0) {
                        val pi = buildBroadcastPendingIntent(context, id, "", "")
                        am.cancel(pi)
                        pi.cancel()
                        val liveEndPi = buildLiveEndPendingIntent(context, id, "", "")
                        am.cancel(liveEndPi)
                        liveEndPi.cancel()
                    }
                }
            } catch (_: Exception) {}
        }
        prefs.edit().remove(KEY_ALARMS_JSON).apply()
    }

    fun restorePersistedAlarms(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_ALARMS_JSON, null) ?: return
        val now = System.currentTimeMillis()
        val kept = JSONArray()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val id = obj.optInt("id", -1)
                val title = obj.optString("title", "")
                val body = obj.optString("body", "")
                val triggerAt = obj.optLong("triggerAtMillis", 0L)
                if (id >= 0 && title.isNotEmpty() && triggerAt > now) {
                    val liveInfo = obj.optJSONObject("live")
                    scheduleAlarm(
                        context,
                        id,
                        title,
                        body,
                        triggerAt,
                        persist = false,
                        liveInfo = liveInfo
                    )
                    kept.put(obj)
                }
            }
            prefs.edit().putString(KEY_ALARMS_JSON, kept.toString()).apply()
        } catch (_: Exception) {}
    }

    fun postNotificationNow(
        context: Context,
        id: Int,
        title: String,
        body: String,
        liveJson: String? = null
    ) {
        val channel = ensureChannel(context)
        val openPi = buildShowActivityPendingIntent(context, id)

        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setVibrate(VIBRATION_PATTERN)
            .setAutoCancel(true)
            .setContentIntent(openPi)
            .setTicker(title)

        val nowMillis = System.currentTimeMillis()
        val liveObj = if (!liveJson.isNullOrBlank()) {
            try {
                JSONObject(liveJson)
            } catch (_: Exception) {
                null
            }
        } else {
            null
        }
        if (liveObj != null) {
            try {
                val endAt = liveObj.optLong("endAtMillis", 0L)
                if (endAt > nowMillis) {
                    builder.setTimeoutAfter(
                        (endAt - nowMillis + 60_000L).coerceIn(
                            60_000L,
                            6 * 60 * 60 * 1000L
                        )
                    )
                }
                applyLiveNotificationExtras(context, builder, liveObj, openPi)
            } catch (_: Exception) {}
        }

        try {
            NotificationManagerCompat.from(context).notify(id, builder.build())
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS not granted
        }

        // Polite vibration fallback if OEM ROM (e.g. ColorOS) forcibly disabled
        // vibration on the notification channel for sideloaded apps.
        try {
            val audioMgr = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            val ringerMode = audioMgr?.ringerMode ?: AudioManager.RINGER_MODE_NORMAL
            val channelAlreadyVibrates = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                channel?.shouldVibrate() == true
            } else {
                true
            }
            if (!channelAlreadyVibrates && ringerMode != AudioManager.RINGER_MODE_SILENT) {
                triggerGentleVibration(context)
            }
        } catch (_: Exception) {}
    }

    private fun applyLiveNotificationExtras(
        context: Context,
        builder: NotificationCompat.Builder,
        live: JSONObject,
        openPi: PendingIntent
    ) {
        if (isHuaweiLiveViewDevice()) {
            if (addHuaweiLiveViewExtras(context, builder, live)) return
        } else if (isXiaomiDevice()) {
            if (addXiaomiFocusExtras(context, builder, live)) return
        } else if (isVivoDevice()) {
            if (addVivoAtomicExtras(context, builder, live, openPi)) return
        } else if (isColorOsDevice() && Build.VERSION.SDK_INT < 36) {
            if (addColorOsFluidExtras(context, builder, live)) return
        }
        if (Build.VERSION.SDK_INT >= 36) {
            addAndroid16LiveExtras(builder, live)
        }
    }

    /**
     * 华为 HarmonyOS 4 本地实况窗协议（参考开源实现 HuaweiLiveViewProbe / TiKe）：
     * event=TIMER + type=1 基础模板 + capsuleType=2 计时胶囊 + 系统倒计时。
     * 系统未授予实况窗权益时，保持常驻倒计时通知作为兜底。
     */
    private fun addHuaweiLiveViewExtras(
        context: Context,
        builder: NotificationCompat.Builder,
        live: JSONObject
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false

        val course = live.optString("course", "")
        val time = live.optString("time", "")
        val period = live.optString("period", "")
        val room = live.optString("room", "")
        val lead = live.optInt("leadMinutes", 0)
        val startAt = live.optLong("startAtMillis", 0L)
        val endAt = live.optLong("endAtMillis", 0L)
        if (course.isBlank() || time.isBlank()) return false

        val contentText = if (period.isNotBlank()) "$time · $period · $room" else "$time · $room"
        val shortText = when {
            lead > 0 -> "${lead}分钟后上课"
            period.isNotBlank() -> "$time $period"
            else -> "$time 上课"
        }
        val accent = Color.parseColor("#FF2F6BFF")
        val countdownTarget = if (startAt > System.currentTimeMillis()) startAt else endAt
        val icon = Icon.createWithResource(context, R.drawable.ic_stat_notification)

        // 常驻倒计时通知：即使系统未开放实况窗白名单，也能显示持续倒计时卡片。
        builder.setOngoing(true)
        builder.setAutoCancel(false)
        builder.setOnlyAlertOnce(true)
        builder.setCategory(NotificationCompat.CATEGORY_PROGRESS)
        if (countdownTarget > 0L) {
            builder.setWhen(countdownTarget)
            builder.setShowWhen(true)
            builder.setUsesChronometer(true)
            builder.setChronometerCountDown(true)
        }

        val capsule = Bundle().apply {
            putInt("notification.live.capsuleStatus", 1)
            putInt("notification.live.capsuleType", 2)
            putParcelable("notification.live.capsuleIcon", icon)
            putInt("notification.live.capsuleBgColor", accent)
            putString("notification.live.capsuleTitle", course)
            putString("notification.live.capsuleContent", shortText)
            putLong("notification.live.capsuleTime", countdownTarget)
            putBoolean("notification.live.capsuleCountdown", true)
            putBoolean("notification.live.capsulePause", false)
            putBoolean("notification.live.capsuleRemind", false)
        }
        val feature = Bundle().apply {
            putInt("notification.live.feature.chronometerPosition", 1)
        }
        val liveBundle = Bundle().apply {
            putInt("notification.live.operation", 0)
            putString("notification.live.event", "TIMER")
            putInt("notification.live.type", 1)
            putLong("notification.live.keepTime", 0L)
            putCharSequence("notification.live.titleOverlay", "即将上课：$course")
            putCharSequence("notification.live.contentOverlay", contentText)
            putBundle("notification.live.feature", feature)
            putBundle("notification.live.capsule", capsule)
        }
        builder.addExtras(liveBundle)
        return true
    }

    /**
     * 小米 HyperOS 焦点通知 / 超级岛协议（参考 nufe-kebiao 的 timetable 实现）。
     */
    private fun addXiaomiFocusExtras(
        context: Context,
        builder: NotificationCompat.Builder,
        live: JSONObject
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val protocol = try {
            Settings.System.getInt(
                context.contentResolver,
                "notification_focus_protocol",
                0
            )
        } catch (_: Exception) {
            0
        }
        if (protocol <= 0) return false

        val course = live.optString("course", "")
        val time = live.optString("time", "")
        val period = live.optString("period", "")
        val room = live.optString("room", "")
        val lead = live.optInt("leadMinutes", 0)
        if (course.isBlank() || time.isBlank()) return false

        val shortRoom = room.ifBlank { "教室待定" }
        val titleLine = if (period.isNotBlank()) "$time · $period" else time
        val status = if (lead > 0) "${lead}分钟后上课" else "即将上课"
        val shortText = if (lead > 0) "${lead}分钟后" else "$time 上课"
        val timeRange = if (period.isNotBlank()) "$time $period" else time
        val picName = "miui.focus.pic_ticker"

        val baseInfo = JSONObject()
            .put("type", 1)
            .put("title", titleLine)
            .put("content", course)
            .put("subContent", status)
            .put("color", "#4B63E0")

        val smallIslandArea = JSONObject()
            .put(
                "picInfo",
                JSONObject()
                    .put("type", 1)
                    .put("pic", picName)
            )
            .put(
                "textInfo",
                JSONObject()
                    .put("title", shortText)
            )

        val leftArea = JSONObject()
            .put("type", 1)
            .put(
                "picInfo",
                JSONObject()
                    .put("type", 1)
                    .put("pic", picName)
            )
            .put(
                "textInfo",
                JSONObject()
                    .put("title", shortRoom)
                    .put("content", course)
                    .put("narrowFont", false)
            )

        val rightArea = JSONObject()
            .put("type", 2)
            .put(
                "textInfo",
                JSONObject()
                    .put("title", shortText)
                    .put("content", timeRange)
            )

        val bigIslandArea = JSONObject()
            .put("imageTextInfoLeft", leftArea)
            .put("imageTextInfoRight", rightArea)

        val paramIsland = JSONObject()
            .put("islandProperty", 1)
            .put("islandOrder", true)
            .put("dismissIsland", false)
            .put("smallIslandArea", smallIslandArea)
            .put("bigIslandArea", bigIslandArea)

        val paramV2 = JSONObject()
            .put("protocol", 1)
            .put("business", "schedule")
            .put("enableFloat", false)
            .put("updatable", true)
            .put("filterWhenNoPermission", false)
            .put("ticker", "$titleLine · $shortText")
            .put("tickerPic", picName)
            .put("aodTitle", "$titleLine $shortText")
            .put("aodPic", picName)
            .put("baseInfo", baseInfo)
            .put("param_island", paramIsland)

        val root = JSONObject().put("param_v2", paramV2)
        val icon = Icon.createWithResource(context, R.drawable.ic_stat_notification)
        val extras = Bundle().apply {
            putString("miui.focus.param", root.toString())
            putBundle("miui.focus.pics", Bundle().apply {
                putParcelable(picName, icon)
            })
        }
        builder.addExtras(extras)
        return true
    }

    /**
     * vivo OriginOS 原子通知 / 原子岛协议（参考 nufe-kebiao 的 timetable 实现）。
     */
    private fun addVivoAtomicExtras(
        context: Context,
        builder: NotificationCompat.Builder,
        live: JSONObject,
        openPi: PendingIntent
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val course = live.optString("course", "")
        val time = live.optString("time", "")
        val period = live.optString("period", "")
        val room = live.optString("room", "")
        val lead = live.optInt("leadMinutes", 0)
        if (course.isBlank() || time.isBlank()) return false

        val shortRoom = room.ifBlank { "教室待定" }
        val titleLine = if (period.isNotBlank()) "$time · $period" else time
        val status = if (lead > 0) "${lead}分钟后上课" else "即将上课"
        val shortText = if (lead > 0) "${lead}分钟后" else "$time 上课"
        val icon = Icon.createWithResource(context, R.drawable.ic_stat_notification)
        val accentHex = "#4B63E0"

        val baseInfos = Bundle().apply {
            putCharSequence("notification.superx.baseInfos.title", titleLine)
            putCharSequence("notification.superx.baseInfos.content", course)
            putCharSequence("notification.superx.baseInfos.subInfo", status)
        }
        val capsule = Bundle().apply {
            putInt("notification.superx.capsule.status", 1)
            putParcelable("notification.superx.capsule.icon", icon)
            putCharSequence("notification.superx.capsule.title", shortText)
            putCharSequence("notification.superx.capsule.content", shortRoom)
            putString("notification.superx.capsule.bgColor", accentHex)
        }
        val superx = Bundle().apply {
            putInt("notification.superx.operation", 0)
            putBoolean("notification.superx.showNotify", true)
            putInt("notification.superx.template", 1)
            putString("notification.superx.scene", "SCHEDULE")
            putParcelable("notification.superx.clickResp", openPi)
            putBundle("notification.superx.baseInfos", baseInfos)
            putBundle("notification.superx.capsule", capsule)
        }
        builder.addExtras(superx)
        return true
    }

    /**
     * ColorOS 15 及以下流体云扩展字段（参考 nufe-kebiao 的实现）。
     */
    @Suppress("UNUSED_PARAMETER")
    private fun addColorOsFluidExtras(
        context: Context,
        builder: NotificationCompat.Builder,
        live: JSONObject
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val time = live.optString("time", "")
        val room = live.optString("room", "")
        val lead = live.optInt("leadMinutes", 0)
        if (time.isBlank()) return false
        val shortText = if (lead > 0) "${lead}分钟后" else "$time 上课"
        builder.addExtras(Bundle().apply {
            putInt("actionStatus", 0)
            putString("entityName", "SCHEDULE")
            putString("capsuleTitle", shortText)
            putString("capsuleContent", room.ifBlank { "教室待定" })
        })
        return true
    }

    private fun addAndroid16LiveExtras(
        builder: NotificationCompat.Builder,
        live: JSONObject
    ) {
        if (Build.VERSION.SDK_INT < 36) return
        val time = live.optString("time", "")
        val course = live.optString("course", "")
        val lead = live.optInt("leadMinutes", 0)
        val shortText = when {
            lead > 0 -> "${lead}分钟后"
            time.isNotBlank() && course.isNotBlank() -> "$time $course"
            time.isNotBlank() -> "$time 上课"
            else -> "即将上课"
        }
        builder.setOngoing(true)
        builder.setAutoCancel(false)
        builder.addExtras(Bundle().apply {
            putBoolean("android.requestPromotedOngoing", true)
            putString("android.shortCriticalText", shortText.take(24))
        })
    }

    fun endLiveView(context: Context, id: Int, title: String, body: String) {
        if (isHuaweiLiveViewDevice() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val icon = Icon.createWithResource(context, R.drawable.ic_stat_notification)
            val accent = Color.parseColor("#FF2F6BFF")
            val capsule = Bundle().apply {
                putInt("notification.live.capsuleStatus", -1)
                putInt("notification.live.capsuleType", 2)
                putParcelable("notification.live.capsuleIcon", icon)
                putInt("notification.live.capsuleBgColor", accent)
                putString("notification.live.capsuleContent", "")
                putLong("notification.live.capsuleTime", System.currentTimeMillis())
                putBoolean("notification.live.capsuleCountdown", false)
                putBoolean("notification.live.capsulePause", false)
            }
            val feature = Bundle().apply {
                putInt("notification.live.feature.chronometerPosition", 1)
            }
            val liveBundle = Bundle().apply {
                putInt("notification.live.operation", 2)
                putString("notification.live.event", "TIMER")
                putInt("notification.live.type", 1)
                putLong("notification.live.keepTime", 0L)
                putBundle("notification.live.feature", feature)
                putBundle("notification.live.capsule", capsule)
            }
            val builder = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_notification)
                .setContentTitle(title.ifBlank { "GClass 课刻提醒" })
                .setContentText(body)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setOngoing(false)
                .setShowWhen(false)
                .setAutoCancel(true)
                .addExtras(liveBundle)
            try {
                NotificationManagerCompat.from(context).notify(id, builder.build())
            } catch (_: Exception) {}
            try {
                NotificationManagerCompat.from(context).cancel(id)
            } catch (_: Exception) {}
            return
        }
        try {
            NotificationManagerCompat.from(context).cancel(id)
        } catch (_: Exception) {}
    }

    private fun isHuaweiLiveViewDevice(): Boolean {
        val manufacturer = Build.MANUFACTURER ?: ""
        val brand = Build.BRAND ?: ""
        if (manufacturer.equals("HUAWEI", ignoreCase = true) ||
            brand.equals("HUAWEI", ignoreCase = true)
        ) {
            return true
        }
        return systemProperty("ro.build.version.emui").isNotEmpty() ||
            systemProperty("hw_sc.build.platform.version").isNotEmpty()
    }

    private fun isXiaomiDevice(): Boolean {
        val manufacturer = Build.MANUFACTURER ?: ""
        val brand = Build.BRAND ?: ""
        if (manufacturer.equals("Xiaomi", ignoreCase = true) ||
            brand.equals("Xiaomi", ignoreCase = true) ||
            brand.equals("Redmi", ignoreCase = true) ||
            brand.equals("POCO", ignoreCase = true)
        ) {
            return true
        }
        return systemProperty("ro.miui.ui.version.code").isNotEmpty() ||
            systemProperty("ro.mi.os.version.name").isNotEmpty()
    }

    private fun isVivoDevice(): Boolean {
        val manufacturer = Build.MANUFACTURER ?: ""
        val brand = Build.BRAND ?: ""
        if (manufacturer.equals("vivo", ignoreCase = true) ||
            brand.equals("vivo", ignoreCase = true) ||
            brand.equals("iQOO", ignoreCase = true)
        ) {
            return true
        }
        return systemProperty("ro.vivo.os.version").isNotEmpty() ||
            systemProperty("ro.vivo.os.name").isNotEmpty()
    }

    private fun isColorOsDevice(): Boolean {
        val id = "${Build.MANUFACTURER ?: ""} ${Build.BRAND ?: ""}".lowercase()
        if (listOf("oppo", "oneplus", "realme").any { it in id }) return true
        return systemProperty("ro.build.version.opporom").isNotEmpty() ||
            systemProperty("ro.build.version.oplusrom").isNotEmpty()
    }

    private fun systemProperty(key: String): String {
        return try {
            val clazz = Class.forName("android.os.SystemProperties")
            val getter = clazz.getMethod("get", String::class.java)
            getter.invoke(null, key) as? String ?: ""
        } catch (_: Exception) {
            ""
        }
    }

    private fun triggerGentleVibration(context: Context) {
        try {
            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            } ?: return

            if (!vibrator.hasVibrator()) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(
                    VibrationEffect.createWaveform(longArrayOf(0, 180, 100, 180), -1)
                )
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(longArrayOf(0, 180, 100, 180), -1)
            }
        } catch (_: Exception) {}
    }

    private fun buildBroadcastPendingIntent(
        context: Context,
        id: Int,
        title: String,
        body: String,
        liveInfo: JSONObject? = null
    ): PendingIntent {
        val intent = Intent(context, ClassReminderReceiver::class.java).apply {
            action = "com.arousx.gdbtu_kebiao.ACTION_CLASS_REMINDER"
            putExtra("id", id)
            putExtra("title", title)
            putExtra("body", body)
            if (liveInfo != null) {
                putExtra("liveJson", liveInfo.toString())
            }
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getBroadcast(context, id, intent, flags)
    }

    private fun buildLiveEndPendingIntent(
        context: Context,
        id: Int,
        title: String,
        body: String
    ): PendingIntent {
        val intent = Intent(context, ClassReminderReceiver::class.java).apply {
            action = ACTION_LIVE_END
            putExtra("id", id)
            putExtra("title", title)
            putExtra("body", body)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getBroadcast(context, id + LIVE_REQUEST_OFFSET, intent, flags)
    }

    private fun buildShowActivityPendingIntent(context: Context, id: Int): PendingIntent {
        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)
        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getActivity(context, id + 50000, launchIntent, flags)
    }

    private fun saveAlarmToPrefs(
        context: Context,
        id: Int,
        title: String,
        body: String,
        triggerAtMillis: Long,
        liveInfo: JSONObject? = null
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val arr = try {
            JSONArray(prefs.getString(KEY_ALARMS_JSON, "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        val next = JSONArray()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            if (obj.optInt("id", -1) != id) {
                next.put(obj)
            }
        }
        next.put(
            JSONObject().apply {
                put("id", id)
                put("title", title)
                put("body", body)
                put("triggerAtMillis", triggerAtMillis)
                if (liveInfo != null) put("live", liveInfo)
            }
        )
        prefs.edit().putString(KEY_ALARMS_JSON, next.toString()).apply()
    }
}

class ClassReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val wakeLock = try {
            pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "gclass:reminder_wake")?.apply {
                setReferenceCounted(false)
                acquire(4000L)
            }
        } catch (_: Exception) {
            null
        }

        try {
            val id = intent.getIntExtra("id", 9999)
            val title = intent.getStringExtra("title") ?: "GClass 课刻提醒"
            val body = intent.getStringExtra("body") ?: "即将上课，请准备好前往教室"
            if (intent.action == NativeAlarmHelper.ACTION_LIVE_END) {
                NativeAlarmHelper.endLiveView(context, id, title, body)
            } else {
                val liveJson = intent.getStringExtra("liveJson")
                NativeAlarmHelper.postNotificationNow(context, id, title, body, liveJson)
            }
        } finally {
            try {
                if (wakeLock?.isHeld == true) {
                    wakeLock.release()
                }
            } catch (_: Exception) {}
        }
    }
}

class ReminderBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == "android.intent.action.QUICKBOOT_POWERON"
        ) {
            NativeAlarmHelper.restorePersistedAlarms(context)
            LiveWindowHelper.restore(context)
        }
    }
}
