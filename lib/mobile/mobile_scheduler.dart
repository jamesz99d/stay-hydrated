import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/settings.dart';
import '../core/skip_tracker.dart';

/// 安卓端：全部提醒都交给系统闹钟定时发通知，App 本身不常驻后台，
/// 所以几乎不耗电。每天重复的提醒只需排一次，重启手机后插件会自动恢复。
class MobileScheduler {
  static final plugin = FlutterLocalNotificationsPlugin();

  static const _waterBase = 1000;
  static const _walkBase = 2000;
  static const _suppBase = 3000;
  static const _suppSnoozeBase = 3500;
  static const morningReportId = 4000;

  static const actDone = 'done';
  static const actSkip = 'skip';
  static const actSnooze = 'snooze';
  static const payloadReport = 'report';

  static bool _tzReady = false;

  static Future<void> init({
    DidReceiveNotificationResponseCallback? onTap,
  }) async {
    await _initTz();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_notification'),
      ),
      onDidReceiveNotificationResponse: (r) async {
        await handleResponse(r);
        onTap?.call(r);
      },
      onDidReceiveBackgroundNotificationResponse: onBackgroundResponse,
    );
  }

  static Future<void> _initTz() async {
    if (_tzReady) return;
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
    }
    _tzReady = true;
  }

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  /// 请求通知和精确闹钟权限。
  static Future<void> requestPermissions() async {
    await _android?.requestNotificationsPermission();
    if (await _android?.canScheduleExactNotifications() == false) {
      await _android?.requestExactAlarmsPermission();
    }
  }

  static Future<AndroidScheduleMode> _mode() async =>
      await _android?.canScheduleExactNotifications() == true
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;

  /// 每天的提醒时刻：从打开总开关的时刻（[Settings.anchor]）起每隔 interval 分钟一次，
  /// 去掉夜间免打扰（早睡目标 → 早上报告时间）里的时刻。
  static List<TimeOfDayMin> slots(Settings s, int interval) {
    final out = <TimeOfDayMin>[];
    if (interval <= 0) return out;
    for (var k = 0; k * interval < 24 * 60; k++) {
      final t = TimeOfDayMin((s.anchor.minutes + k * interval) % (24 * 60));
      final asDate = DateTime(2000, 1, 1, t.hour, t.minute);
      if (inDailyWindow(asDate, s.bedtimeTarget, s.morningReportTime)) continue;
      out.add(t);
    }
    out.sort((a, b) => a.minutes.compareTo(b.minutes));
    return out;
  }

  /// 喝水时刻里去掉和走动时刻重合的（走动提醒里已经提示喝水）。
  static List<TimeOfDayMin> waterSlots(Settings s) {
    final walk = slots(s, s.walkIntervalMin).toSet();
    return slots(s, s.waterIntervalMin).where((t) => !walk.contains(t)).toList();
  }

  static tz.TZDateTime _next(TimeOfDayMin t) {
    final now = tz.TZDateTime.now(tz.local);
    var d = tz.TZDateTime(tz.local, now.year, now.month, now.day, t.hour, t.minute);
    if (!d.isAfter(now)) d = d.add(const Duration(days: 1));
    return d;
  }

  static NotificationDetails _habitDetails(
      HabitKind k, SkipTracker skips, int limit) {
    final forced = skips.isForced(k);
    return NotificationDetails(
      android: AndroidNotificationDetails(
        'habits',
        '喝水和走动',
        channelDescription: '定时提醒喝水、起来走动',
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        // 不能随手划掉：要么点「完成」，要么点「跳过」，跳过才会被计数。
        ongoing: true,
        autoCancel: false,
        actions: [
          AndroidNotificationAction(
              actDone, k == HabitKind.water ? '喝了' : '走了一圈'),
          if (!forced)
            AndroidNotificationAction(
                actSkip, '跳过（${skips.skips(k)}/$limit）'),
        ],
      ),
    );
  }

  static (String, String) _habitText(HabitKind k, bool forced, Settings s) =>
      switch ((k, forced)) {
        (HabitKind.water, false) => ('💧 该喝水啦', '起身倒一杯，慢慢喝几口。'),
        (HabitKind.water, true) => (
            '💧 这次不能跳过了',
            '已经连续跳过 ${s.forceAfterSkips} 次，喝完再点「喝了」。'
          ),
        (HabitKind.walk, false) => ('🚶 起来走走', '站起来伸个懒腰、走两步，顺便喝口水。'),
        (HabitKind.walk, true) => (
            '🚶 这次不能跳过了',
            '已经连续跳过 ${s.forceAfterSkips} 次，起来活动一下再点「走了一圈」。'
          ),
      };

  /// 重新排某一类习惯提醒（设置改了、或跳过/完成后状态变了）。
  static Future<void> scheduleHabit(
      HabitKind k, Settings s, SkipTracker skips) async {
    final base = k == HabitKind.water ? _waterBase : _walkBase;
    for (var i = 0; i < 100; i++) {
      await plugin.cancel(id: base + i);
    }
    if (!s.enabled) return;
    final times = k == HabitKind.water ? waterSlots(s) : slots(s, s.walkIntervalMin);
    final (title, body) = _habitText(k, skips.isForced(k), s);
    final details = _habitDetails(k, skips, s.forceAfterSkips);
    final mode = await _mode();
    for (var i = 0; i < times.length && i < 100; i++) {
      await plugin.zonedSchedule(
        id: base + i,
        scheduledDate: _next(times[i]),
        notificationDetails: details,
        androidScheduleMode: mode,
        title: title,
        body: body,
        payload: k.name,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    }
  }

  static NotificationDetails get _suppDetails => const NotificationDetails(
        android: AndroidNotificationDetails(
          'supplements',
          '保健品',
          channelDescription: '每天固定时间提醒吃保健品',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.reminder,
          ongoing: true,
          autoCancel: false,
          actions: [
            AndroidNotificationAction(actDone, '吃了'),
            AndroidNotificationAction(actSnooze, '10 分钟后'),
          ],
        ),
      );

  static Future<void> scheduleSupplements(Settings s) async {
    for (var i = 0; i < 50; i++) {
      await plugin.cancel(id: _suppBase + i);
    }
    if (!s.enabled) return;
    final mode = await _mode();
    for (var i = 0; i < s.supplements.length && i < 50; i++) {
      final sup = s.supplements[i];
      await plugin.zonedSchedule(
        id: _suppBase + i,
        scheduledDate: _next(sup.time),
        notificationDetails: _suppDetails,
        androidScheduleMode: mode,
        title: '💊 吃${sup.name}',
        body: '${sup.time} 的${sup.name}，记得吃。',
        payload: 'supp:$i',
        matchDateTimeComponents: DateTimeComponents.time,
      );
    }
  }

  static Future<void> scheduleMorningReport(Settings s) async {
    await plugin.cancel(id: morningReportId);
    if (!s.enabled) return;
    await plugin.zonedSchedule(
      id: morningReportId,
      scheduledDate: _next(s.morningReportTime),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'sleep_report',
          '作息报告',
          channelDescription: '每天早上看看昨晚几点睡的',
          importance: Importance.defaultImportance,
        ),
      ),
      androidScheduleMode: await _mode(),
      title: '🌙 早上好',
      body: '点开看看昨晚几点睡、连续早睡了几天',
      payload: payloadReport,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  static Future<void> scheduleAll(Settings s) async {
    final skips = await SkipTracker.load(s.forceAfterSkips);
    await scheduleHabit(HabitKind.water, s, skips);
    await scheduleHabit(HabitKind.walk, s, skips);
    await scheduleSupplements(s);
    await scheduleMorningReport(s);
  }

  /// 处理通知按钮（前台、后台都会走这里）。
  static Future<void> handleResponse(NotificationResponse r) async {
    final payload = r.payload ?? '';
    final action = r.actionId;
    if (action == null) return; // 只是点了通知本体
    final s = await Settings.load();

    final kind = HabitKind.values.where((k) => k.name == payload).firstOrNull;
    if (kind != null) {
      final skips = await SkipTracker.load(s.forceAfterSkips);
      if (action == actDone) {
        skips.done(kind);
      } else if (action == actSkip) {
        skips.skip(kind);
      }
      await skips.save();
      if (r.id != null) await plugin.cancel(id: r.id!);
      // 跳过次数变了，后面的通知要换成新文字/新按钮（或不可跳过）。
      await scheduleHabit(kind, s, skips);
      return;
    }

    if (payload.startsWith('supp:')) {
      if (r.id != null) await plugin.cancel(id: r.id!);
      if (action == actSnooze) {
        final i = int.tryParse(payload.substring(5)) ?? 0;
        if (i >= s.supplements.length) return;
        final sup = s.supplements[i];
        await plugin.zonedSchedule(
          id: _suppSnoozeBase + i,
          scheduledDate:
              tz.TZDateTime.now(tz.local).add(const Duration(minutes: 10)),
          notificationDetails: _suppDetails,
          androidScheduleMode: await _mode(),
          title: '💊 吃${sup.name}',
          body: '10 分钟到了，记得吃${sup.name}。',
          payload: payload,
        );
      }
    }
  }
}

/// 后台（App 没打开时）点通知按钮的入口。
@pragma('vm:entry-point')
Future<void> onBackgroundResponse(NotificationResponse r) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await MobileScheduler._initTz();
  await MobileScheduler.handleResponse(r);
}
