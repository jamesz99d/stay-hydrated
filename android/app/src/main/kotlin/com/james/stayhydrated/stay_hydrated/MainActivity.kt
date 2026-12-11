package com.james.stayhydrated.stay_hydrated

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Process
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 给「次日作息反馈」用：读取系统记录的亮屏/熄屏时间。
 * 需要用户在「使用情况访问权限」里手动打开本应用。数据只在手机本地使用。
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "stay_hydrated/usage")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(hasUsagePermission())
                    "openSettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(null)
                    }
                    "screenEvents" -> {
                        val start = (call.argument<Number>("start") ?: 0).toLong()
                        val end = (call.argument<Number>("end") ?: System.currentTimeMillis()).toLong()
                        result.success(screenEvents(start, end))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun hasUsagePermission(): Boolean {
        val ops = getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ops.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), packageName)
        } else {
            @Suppress("DEPRECATION")
            ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), packageName)
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    /** 返回 [[1=亮屏/0=熄屏, 时间戳毫秒], ...]，按时间排序。 */
    private fun screenEvents(start: Long, end: Long): List<List<Long>> {
        if (!hasUsagePermission()) return emptyList()
        val usm = getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val events = usm.queryEvents(start, end)
        val out = ArrayList<List<Long>>()
        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                when (e.eventType) {
                    UsageEvents.Event.SCREEN_INTERACTIVE -> out.add(listOf(1L, e.timeStamp))
                    UsageEvents.Event.SCREEN_NON_INTERACTIVE -> out.add(listOf(0L, e.timeStamp))
                }
            } else {
                // 老系统没有亮屏事件，用应用前后台切换近似。
                @Suppress("DEPRECATION")
                when (e.eventType) {
                    UsageEvents.Event.MOVE_TO_FOREGROUND -> out.add(listOf(1L, e.timeStamp))
                    UsageEvents.Event.MOVE_TO_BACKGROUND -> out.add(listOf(0L, e.timeStamp))
                }
            }
        }
        return out
    }
}
