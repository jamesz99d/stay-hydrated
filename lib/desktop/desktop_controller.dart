import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:launch_at_startup/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/legacy.dart';

import '../core/desktop_engine.dart';
import '../core/settings.dart';
import '../core/skip_tracker.dart';
import '../core/sleep_report.dart';
import 'idle_win.dart';

enum ReminderType { water, walk, supplement, morningReport }

/// 正在显示的提醒。
class ActiveReminder {
  ActiveReminder.habit(HabitKind kind, {required this.forced, required this.skips})
      : type = kind == HabitKind.water ? ReminderType.water : ReminderType.walk,
        supplement = null,
        report = null;
  ActiveReminder.supplement(Supplement this.supplement)
      : type = ReminderType.supplement,
        forced = false,
        skips = 0,
        report = null;
  ActiveReminder.report(SleepReport this.report)
      : type = ReminderType.morningReport,
        forced = false,
        skips = 0,
        supplement = null;

  final ReminderType type;
  final bool forced;
  final int skips;
  final Supplement? supplement;
  final SleepReport? report;

  HabitKind? get habit => switch (type) {
        ReminderType.water => HabitKind.water,
        ReminderType.walk => HabitKind.walk,
        _ => null,
      };
}

/// 电脑端的「大脑」：每 30 秒醒一次，读系统键鼠空闲时间，决定要不要提醒。
/// 不常驻 CPU：两次滴答之间什么都不做。
class DesktopController extends ChangeNotifier with WindowListener {
  DesktopController._(this.settings, this.skips)
      : engine = DesktopEngine(settings);

  static Future<DesktopController> create() async {
    final s = await Settings.load();
    final k = await SkipTracker.load(s.forceAfterSkips);
    final c = DesktopController._(s, k);
    c._recorder = ActivityRecorder(await SleepStore.loadSpans());
    c._nights = await SleepStore.loadNights();
    return c;
  }

  Settings settings;
  SkipTracker skips;
  final DesktopEngine engine;
  late ActivityRecorder _recorder;
  List<SleepNight> _nights = [];
  Timer? _timer;
  DateTime _lastSpanSave = DateTime.fromMillisecondsSinceEpoch(0);

  ActiveReminder? current;
  bool autostartEnabled = false;

  static const tickEvery = Duration(seconds: 30);
  static const _activeThreshold = Duration(seconds: 90);

  SleepReport get sleepReport => SleepReport(_nights, settings.bedtimeTarget);
  DateTime? get pausedUntil => engine.pausedUntil;

  Future<void> start() async {
    windowManager.addListener(this);
    await windowManager.setPreventClose(true);
    launchAtStartup.setup(
      appName: '生活小助手',
      appPath: Platform.resolvedExecutable,
      args: const ['--autostart'],
    );
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool('autostart_initialized') ?? false)) {
      await launchAtStartup.enable(); // 首次运行默认开机自启
      await prefs.setBool('autostart_initialized', true);
    }
    autostartEnabled = await launchAtStartup.isEnabled();
    _timer = Timer.periodic(tickEvery, (_) => _tick());
    _tick();
  }

  Future<void> _tick() async {
    final now = DateTime.now();
    final idle = windowsIdleTime();

    if (idle < _activeThreshold) {
      _recorder.markActive(now);
      if (now.difference(_lastSpanSave) > const Duration(minutes: 5)) {
        _lastSpanSave = now;
        await SleepStore.saveSpans(_recorder.spans, now);
      }
      await _maybeMorningReport(now);
    }

    final due = engine.tick(now, idle);
    if (current != null) {
      // 正在显示别的提醒（比如保健品），这次先不弹，下一次滴答再来。
      if (due != null) engine.pending = null;
      return;
    }
    if (due != null) {
      await _show(ActiveReminder.habit(due,
          forced: skips.isForced(due), skips: skips.skips(due)));
      return;
    }
    if (!engine.isPaused(now) && !engine.isAway(idle)) {
      final s = engine.dueSupplement(now);
      if (s != null) await _show(ActiveReminder.supplement(s));
    }
  }

  /// 早上第一次用电脑时，算出昨晚几点睡，弹一个温和的报告（每天一次）。
  Future<void> _maybeMorningReport(DateTime now) async {
    if (now.hour < 5 || now.hour >= 14 || current != null) return;
    final prefs = await SharedPreferences.getInstance();
    final today = '${now.year}-${now.month}-${now.day}';
    if (prefs.getString('last_report_day') == today) return;
    final night = detectSleep(_recorder.spans, now);
    if (night == null) return;
    await prefs.setString('last_report_day', today);
    await SleepStore.saveNight(night);
    _nights = await SleepStore.loadNights();
    await _show(ActiveReminder.report(sleepReport));
  }

  Future<void> _show(ActiveReminder r) async {
    current = r;
    notifyListeners();
    final fullScreen = r.forced && r.type == ReminderType.walk;
    if (fullScreen) {
      await windowManager.setFullScreen(true);
    } else {
      await windowManager.setFullScreen(false);
      await windowManager.setSize(const Size(460, 340));
      await windowManager.center();
    }
    await windowManager.setAlwaysOnTop(true);
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> _dismissWindow() async {
    current = null;
    notifyListeners();
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setFullScreen(false);
    await windowManager.hide();
  }

  /// 完成（喝了 / 走了 / 吃了 / 知道了）。
  Future<void> complete() async {
    final r = current;
    if (r == null) return;
    final h = r.habit;
    if (h != null) {
      skips.done(h);
      await skips.save();
      engine.resolved(h, done: true);
    } else if (r.supplement != null) {
      engine.supplementTaken(DateTime.now(), r.supplement!);
    }
    await _dismissWindow();
  }

  /// 跳过。连续跳过达到上限时不允许。
  Future<void> skip() async {
    final r = current;
    if (r == null || r.forced) return;
    final h = r.habit;
    if (h != null) {
      skips.skip(h);
      await skips.save();
      engine.resolved(h, done: false);
    } else if (r.supplement != null) {
      engine.supplementSnooze(
          DateTime.now(), r.supplement!, const Duration(minutes: 10));
    }
    await _dismissWindow();
  }

  /// 点窗口右上角关闭：有提醒时等同跳过（强制提醒关不掉），否则隐藏到托盘。
  @override
  void onWindowClose() async {
    final r = current;
    if (r == null) {
      await windowManager.hide();
    } else if (!r.forced) {
      if (r.type == ReminderType.morningReport) {
        await complete();
      } else {
        await skip();
      }
    }
  }

  Future<void> openSettings() async {
    if (current != null) return;
    await windowManager.setFullScreen(false);
    await windowManager.setSize(const Size(520, 720));
    await windowManager.center();
    await windowManager.show();
    await windowManager.focus();
  }

  void pauseFor(Duration d) {
    engine.pausedUntil = DateTime.now().add(d);
    notifyListeners();
  }

  void resume() {
    engine.pausedUntil = null;
    notifyListeners();
  }

  Future<void> saveSettings(Settings s) async {
    settings = s;
    engine.settings = s;
    skips = SkipTracker(s.forceAfterSkips, {
      for (final k in HabitKind.values) k: skips.skips(k),
    });
    await s.save();
    notifyListeners();
  }

  Future<void> setLaunchAtStartup(bool on) async {
    if (on) {
      await launchAtStartup.enable();
    } else {
      await launchAtStartup.disable();
    }
    autostartEnabled = await launchAtStartup.isEnabled();
    notifyListeners();
  }

  Future<void> quit() async {
    _timer?.cancel();
    await SleepStore.saveSpans(_recorder.spans, DateTime.now());
    await windowManager.setPreventClose(false);
    exit(0);
  }

  @override
  void dispose() {
    _timer?.cancel();
    windowManager.removeListener(this);
    super.dispose();
  }
}
