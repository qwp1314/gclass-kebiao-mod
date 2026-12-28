package com.arousx.gdbtu_kebiao

import android.Manifest
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.widget.RemoteViews
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.arousx.gdbtu_kebiao/native"
        private const val REQ_CALENDAR_PERMISSION = 4102
    }

    private var pendingCalendarPermissionResult: MethodChannel.Result? = null
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableHighestRefreshRate()
        NativeAlarmHelper.ensureChannel(this)
    }

    override fun onDestroy() {
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_CALENDAR_PERMISSION) {
            val granted = grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            pendingCalendarPermissionResult?.success(granted)
            pendingCalendarPermissionResult = null
        }
    }

    private fun enableHighestRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val activeDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay
            } ?: return

            val currentMode = activeDisplay.mode
            val bestMode = activeDisplay.supportedModes
                .filter {
                    it.physicalWidth == currentMode.physicalWidth &&
                        it.physicalHeight == currentMode.physicalHeight
                }
                .maxByOrNull { it.refreshRate } ?: return

            if (bestMode.modeId != currentMode.modeId) {
                window.attributes = window.attributes.apply {
                    preferredDisplayModeId = bestMode.modeId
                }
            }
        } catch (_: Exception) {
            // Safe fallback if OEM restricts display mode switching
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppInfo" -> {
                        try {
                            val pm = packageManager
                            val pInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                pm.getPackageInfo(packageName, android.content.pm.PackageManager.PackageInfoFlags.of(0))
                            } else {
                                @Suppress("DEPRECATION")
                                pm.getPackageInfo(packageName, 0)
                            }
                            val vCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pInfo.longVersionCode
                            } else {
                                @Suppress("DEPRECATION")
                                pInfo.versionCode.toLong()
                            }
                            val powerManager = getSystemService(POWER_SERVICE) as? PowerManager
                            val ignoringBattery = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                powerManager?.isIgnoringBatteryOptimizations(packageName) ?: false
                            } else {
                                true
                            }
                            result.success(
                                mapOf(
                                    "versionName" to (pInfo.versionName ?: "1.0.0"),
                                    "versionCode" to vCode.toInt(),
                                    "cacheDir" to cacheDir.absolutePath,
                                    "deviceModel" to "${Build.MANUFACTURER} ${Build.MODEL}",
                                    "sdkInt" to Build.VERSION.SDK_INT,
                                    "ignoringBattery" to ignoringBattery
                                )
                            )
                        } catch (e: Exception) {
                            result.error("APP_INFO_ERROR", e.message, null)
                        }
                    }

                    "installApk" -> {
                        val filePath = call.argument<String>("filePath")
                        if (filePath.isNullOrBlank()) {
                            result.error("INVALID_ARG", "filePath is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val file = File(filePath)
                            if (!file.exists()) {
                                result.error("FILE_NOT_FOUND", "APK file not found", null)
                                return@setMethodCallHandler
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                !packageManager.canRequestPackageInstalls()
                            ) {
                                val permIntent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(permIntent)
                                result.success("NEEDS_PERMISSION")
                                return@setMethodCallHandler
                            }
                            val uri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                file
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(intent)
                            result.success("STARTED")
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.message, null)
                        }
                    }

                    "openBatterySettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                val intent = Intent(
                                    Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                                    Uri.parse("package:$packageName")
                                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                val fallback = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(fallback)
                                result.success(true)
                            } catch (e2: Exception) {
                                result.error("BATTERY_SETTINGS_ERROR", e2.message, null)
                            }
                        }
                    }

                    "openExactAlarmSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                val intent = Intent(
                                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                    Uri.parse("package:$packageName")
                                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("ALARM_SETTINGS_ERROR", e.message, null)
                        }
                    }

                    "openExternalUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.error("INVALID_ARG", "url is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_URL_ERROR", e.message, null)
                        }
                    }

                    "openNotificationChannelSettings" -> {
                        val channelId = call.argument<String>("channelId")
                        try {
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !channelId.isNullOrBlank()) {
                                Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                    putExtra(Settings.EXTRA_CHANNEL_ID, channelId)
                                }
                            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                }
                            } else {
                                Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.parse("package:$packageName")
                                )
                            }.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("NOTIF_SETTINGS_ERROR", e.message, null)
                        }
                    }

                    "openAppSettings" -> {
                        try {
                            val intent = Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:$packageName")
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("APP_SETTINGS_ERROR", e.message, null)
                        }
                    }

                    "pinWidget" -> {
                        val kind = call.argument<String>("kind") ?: "today"
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                            result.success("UNSUPPORTED")
                            return@setMethodCallHandler
                        }
                        try {
                            val mgr = AppWidgetManager.getInstance(this)
                            if (!mgr.isRequestPinAppWidgetSupported) {
                                result.success("UNSUPPORTED")
                                return@setMethodCallHandler
                            }
                            val isNext = kind == "next"
                            val providerClass = if (isNext) {
                                NextClassWidgetProvider::class.java
                            } else {
                                TodayListWidgetProvider::class.java
                            }
                            val provider = ComponentName(this, providerClass)
                            val previewLayoutId = if (isNext) {
                                R.layout.widget_preview_next_class
                            } else {
                                R.layout.widget_preview_today_list
                            }
                            val extras = Bundle().apply {
                                putParcelable(
                                    AppWidgetManager.EXTRA_APPWIDGET_PREVIEW,
                                    RemoteViews(packageName, previewLayoutId)
                                )
                            }
                            val ok = mgr.requestPinAppWidget(provider, extras, null)
                            result.success(if (ok) "REQUESTED" else "UNSUPPORTED")
                        } catch (_: Exception) {
                            result.success("FAILED")
                        }
                    }

                    "getReminderDiagnostics" -> {
                        try {
                            val channel = NativeAlarmHelper.ensureChannel(this)
                            val notifEnabled =
                                NotificationManagerCompat.from(this).areNotificationsEnabled()
                            val powerManager = getSystemService(POWER_SERVICE) as? PowerManager
                            val ignoringBattery = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                powerManager?.isIgnoringBatteryOptimizations(packageName) ?: false
                            } else {
                                true
                            }
                            val canExactAlarm = NativeAlarmHelper.canScheduleExactAlarms(this)
                            val hasCalendar = CalendarReminderHelper.hasCalendarPermission(this)
                            val channelImportance = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                channel?.importance ?: 4
                            } else {
                                4
                            }
                            val channelHasSound = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                channel?.sound != null
                            } else {
                                true
                            }
                            val channelHasVibration = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                channel?.shouldVibrate() ?: false
                            } else {
                                true
                            }
                            result.success(
                                mapOf(
                                    "notificationsEnabled" to notifEnabled,
                                    "channelImportance" to channelImportance,
                                    "channelHasSound" to channelHasSound,
                                    "channelHasVibration" to channelHasVibration,
                                    "ignoringBattery" to ignoringBattery,
                                    "canExactAlarm" to canExactAlarm,
                                    "hasCalendarPermission" to hasCalendar,
                                    "channelId" to NativeAlarmHelper.CHANNEL_ID
                                )
                            )
                        } catch (e: Exception) {
                            result.error("DIAG_ERROR", e.message, null)
                        }
                    }

                    "requestCalendarPermission" -> {
                        if (CalendarReminderHelper.hasCalendarPermission(this)) {
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        pendingCalendarPermissionResult?.success(false)
                        pendingCalendarPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(
                                Manifest.permission.READ_CALENDAR,
                                Manifest.permission.WRITE_CALENDAR
                            ),
                            REQ_CALENDAR_PERMISSION
                        )
                    }

                    "syncCalendarEvents" -> {
                        @Suppress("UNCHECKED_CAST")
                        val events = (call.argument<List<Map<String, Any?>>>("events")) ?: emptyList()
                        ioExecutor.execute {
                            val res = try {
                                CalendarReminderHelper.syncClassEvents(applicationContext, events)
                            } catch (e: Exception) {
                                mapOf("status" to "FAILED", "syncedCount" to 0, "error" to (e.message ?: ""))
                            }
                            mainHandler.post { result.success(res) }
                        }
                    }

                    "clearCalendarEvents" -> {
                        ioExecutor.execute {
                            val deleted = try {
                                CalendarReminderHelper.clearGClassEvents(applicationContext)
                            } catch (_: Exception) {
                                0
                            }
                            mainHandler.post { result.success(deleted) }
                        }
                    }

                    "scheduleCalendarTest" -> {
                        ioExecutor.execute {
                            val res = try {
                                CalendarReminderHelper.scheduleCalendarTestEvent(applicationContext)
                            } catch (e: Exception) {
                                mapOf("status" to "FAILED", "error" to (e.message ?: ""))
                            }
                            mainHandler.post { result.success(res) }
                        }
                    }

                    "scheduleNativeAlarm" -> {
                        val id = call.argument<Int>("id") ?: 9999
                        val title = call.argument<String>("title") ?: "GClass 课刻提醒"
                        val body = call.argument<String>("body") ?: ""
                        val triggerAtMillis = (call.argument<Number>("triggerAtMillis"))?.toLong()
                            ?: (System.currentTimeMillis() + 5000L)
                        val persist = call.argument<Boolean>("persist") ?: false
                        val mode = NativeAlarmHelper.scheduleAlarm(
                            applicationContext,
                            id,
                            title,
                            body,
                            triggerAtMillis,
                            persist
                        )
                        result.success(mode)
                    }

                    "replaceNativeAlarms" -> {
                        @Suppress("UNCHECKED_CAST")
                        val alarms = (call.argument<List<Map<String, Any?>>>("alarms")) ?: emptyList()
                        ioExecutor.execute {
                            val count = try {
                                NativeAlarmHelper.replaceAllAlarms(applicationContext, alarms)
                            } catch (_: Exception) {
                                0
                            }
                            mainHandler.post { result.success(count) }
                        }
                    }

                    "cancelNativeAlarms" -> {
                        ioExecutor.execute {
                            try {
                                NativeAlarmHelper.cancelAllAlarms(applicationContext)
                            } catch (_: Exception) {}
                            mainHandler.post { result.success(true) }
                        }
                    }

                    "syncLiveWindowPlan" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val leadMinutes = call.argument<Int>("leadMinutes") ?: 30
                        @Suppress("UNCHECKED_CAST")
                        val courses = (call.argument<List<Map<String, Any?>>>("courses"))
                            ?: emptyList()
                        ioExecutor.execute {
                            val ok = try {
                                LiveWindowHelper.syncPlan(
                                    applicationContext, enabled, leadMinutes, courses
                                )
                                true
                            } catch (_: Exception) {
                                false
                            }
                            mainHandler.post { result.success(ok) }
                        }
                    }

                    "showNativeNotificationNow" -> {
                        val id = call.argument<Int>("id") ?: 9999
                        val title = call.argument<String>("title") ?: "GClass 课刻提醒"
                        val body = call.argument<String>("body") ?: ""
                        NativeAlarmHelper.postNotificationNow(applicationContext, id, title, body)
                        result.success(true)
                    }

                    "vibrate" -> {
                        val duration = (call.argument<Number>("durationMs")?.toInt() ?: 18)
                            .coerceIn(5, 80)
                        val amplitude = (call.argument<Number>("amplitude")?.toInt() ?: 96)
                            .coerceIn(1, 255)
                        try {
                            val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                val vm = getSystemService(VibratorManager::class.java)
                                vm?.defaultVibrator
                            } else {
                                @Suppress("DEPRECATION")
                                getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                            }
                            if (vibrator == null || !vibrator.hasVibrator()) {
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                vibrator.vibrate(
                                    VibrationEffect.createOneShot(
                                        duration.toLong(),
                                        amplitude
                                    )
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                vibrator.vibrate(duration.toLong())
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("VIBRATE_ERROR", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
