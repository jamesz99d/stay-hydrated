import 'dart:async';
import 'dart:io';
import 'dart:ui' show Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:launch_at_startup/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/legacy.dart';

import '../core/desktop_engine.dart';
import '../core/settings.dart';
import '../core/skip_tracker.dart';
import '../core/sleep_report.dart';
import 'win_native.dart' as win;

enum ReminderType {
  water,
  walk,
  supplement,
  morningReport,

  /// 刚进入全屏：问要不要暂停，并提醒先喝水。
  fullscreenAsk,

  /// 刚进入全屏：只是告知（自动暂停 / 照常提醒），几秒后自己消失。
  fullscreenNote,
}

/// 正在显示的提醒。
class ActiveReminder {
  ActiveReminder.habit(HabitKind kind,
      {required this.forced, required this.skips})
      : type = kind == HabitKind.water ? ReminderType.water : ReminderType.walk,
        supplement = null,
        report = null,
        note = null;
  ActiveReminder.supplement(Supplement this.supplement)
      : type = ReminderType.supplement,
        forced = false,
        skips = 0,
        report = null,
        note = null;
  ActiveReminder.report(SleepReport this.report)
      : type = ReminderType.morningReport,
        forced = false,
        skips = 0,
        supplement = null,
        note = null;
  ActiveReminder.fullscreen({required bool ask, this.note})
      : type = ask ? ReminderType.fullscreenAsk : ReminderType.fullscreenNote,
        forced = false,
        skips = 0,
        supplement = null,
        report = null;

  final ReminderType type;
  final bool forced;
  final int skips;
  final Supplement? supplement;
  final SleepReport? report;
  final String? note;

  HabitKind? get habit => switch (type) {
        ReminderType.water => HabitKind.water,
        ReminderType.walk => HabitKind.walk,
        _ => null,
      };
}

/// 托盘面板（设置）、提醒浮窗、整屏提醒三种窗口形态。
enum PanelMode { hidden, settings, reminder, fullscreenReminder }

/// 电脑端的「大脑」：每 30 秒读一次键鼠空闲时间决定要不要提醒，
/// 每 3 秒查一次是否有程序全屏。两次检查之间什么都不做，占用很低。
class DesktopController extends ChangeNotifier with WindowListener {
  DesktopController._(this.settings, this.skips)
      : engine = DesktopEngine(settings);

  static Future<DesktopController> create() async {
    final s = await Settings.load();
    final k = await SkipTracker.load(s.forceAfterSkips);
    final c = DesktopController._(s, k);
    c.nights = await SleepStore.loadNights();
    return c;
  }

  Settings settings;
  SkipTracker skips;
  final DesktopEngine engine;
  List<SleepNight> nights = [];
  Timer? _timer;
  Timer? _fsTimer;
  Timer? _noteTimer;
  final _toast = FlutterLocalNotificationsPlugin();

  ActiveReminder? current;
  PanelMode mode = PanelMode.hidden;
  bool autostartEnabled = false;
  win.FullscreenState fullscreen = win.FullscreenState.none;

  /// 独占全屏期间到点的提醒：先发系统通知，退出全屏后再弹出来。
  HabitKind? _deferred;

  static const tickEvery = Duration(seconds: 30);
  static const fullscreenEvery = Duration(seconds: 3);
  static const _heartbeatKey = 'heartbeat_ms';

  /// 两次心跳间隔超过这么久，认为电脑关机/睡眠过。
  static const _offGap = Duration(minutes: 30);

  static const panelSize = Size(380, 620);
  static const reminderSize = Size(360, 236);

  SleepReport get sleepReport =>
      SleepReport(nights, settings.bedtimeTarget, desktop: settings);
  DateTime? get pausedUntil => engine.pausedUntil;
  bool get pausedForFullscreen => engine.pausedForFullscreen;

  int _hwnd = 0;
  int get hwnd => _hwnd != 0 ? _hwnd : (_hwnd = win.findMainWindow());

  Future<void> start() async {
    windowManager.addListener(this);
    await windowManager.setPreventClose(true);
    win.setToolWindow(hwnd);
    win.setRoundCorners(hwnd);

    launchAtStartup.setup(
      appName: 'StayHydrated', // 和安装程序写入的注册表项同名
      appPath: Platform.resolvedExecutable,
      args: const ['--autostart'],
    );
    autostartEnabled = await launchAtStartup.isEnabled();

    await _toast.initialize(
      settings: const InitializationSettings(
        windows: WindowsInitializationSettings(
          appName: '生活小助手',
          appUserModelId: 'Jamesz.StayHydrated',
          guid: 'c58717e7-4b7d-4f26-bcb2-39bcd38c8f5a',
        ),
      ),
    );

    await _checkShutdownLog(DateTime.now());
    _timer = Timer.periodic(tickEvery, (_) => _tick());
    _fsTimer = Timer.periodic(fullscreenEvery, (_) => _checkFullscreen());
    _tick();
  }

  // ---------------------------------------------------------------- 早睡判定

  DateTime? _lastBeat;

  /// 开机（程序启动）时：拿现在和上次心跳（≈ 上次关机时刻）比较。
  Future<void> _checkShutdownLog(DateTime now) async {
    final p = await SharedPreferences.getInstance();
    final ms = p.getInt(_heartbeatKey);
    if (ms != null) {
      await _judgeOffPeriod(DateTime.fromMillisecondsSinceEpoch(ms), now);
    }
    await _heartbeat(now);
  }

  Future<void> _heartbeat(DateTime now) async {
    _lastBeat = now;
    final p = await SharedPreferences.getInstance();
    await p.setInt(_heartbeatKey, now.millisecondsSinceEpoch);
  }

  Future<void> _judgeOffPeriod(DateTime off, DateTime on) async {
    if (on.difference(off) < _offGap) return;
    final n = judgeShutdown(off, on, settings);
    if (n == null) return;
    await SleepStore.saveNight(n, merge: true);
    nights = await SleepStore.loadNights();
    notifyListeners();
    // 早上开机时温和地给个报告（不抢焦点）。
    if (on.hour >= 5 && on.hour < 14 && current == null) {
      await _show(ActiveReminder.report(sleepReport));
    }
  }

  // ---------------------------------------------------------------- 主循环

  Future<void> _tick() async {
    final now = DateTime.now();
    final last = _lastBeat;
    // 程序一直开着、但电脑睡眠/休眠过：同样按「关机」处理。
    if (last != null && now.difference(last) >= _offGap) {
      await _judgeOffPeriod(last, now);
    }
    await _heartbeat(now);

    final idle = win.idleTime();
    final due = engine.tick(now, idle);
    if (current != null || _deferred != null) {
      // 正在显示别的提醒，这次先不弹，下一次滴答再来。
      if (due != null) engine.pending = null;
      return;
    }
    if (due != null) {
      await _showHabit(due);
      return;
    }
    if (!engine.isPaused(now) && !engine.isAway(idle)) {
      final s = engine.dueSupplement(now);
      if (s != null) await _show(ActiveReminder.supplement(s));
    }
  }

  Future<void> _showHabit(HabitKind k) async {
    if (fullscreen == win.FullscreenState.exclusive) {
      // 独占全屏盖不住：发系统通知，退出全屏后再补弹（不可跳过的也等那时再强制）。
      _deferred = k;
      await _notify(k == HabitKind.water ? '💧 该喝水啦' : '🚶 起来走走',
          k == HabitKind.water ? '方便的时候喝几口水。' : '这局结束后站起来活动一下。');
      return;
    }
    await _show(ActiveReminder.habit(k,
        forced: skips.isForced(k), skips: skips.skips(k)));
  }

  // ---------------------------------------------------------------- 全屏检测

  Future<void> _checkFullscreen() async {
    final next = win.fullscreenState();
    if (next == fullscreen) return;
    final prev = fullscreen;
    fullscreen = next;
    if (prev == win.FullscreenState.none) {
      await _enterFullscreen(next);
    } else if (next == win.FullscreenState.none) {
      await _exitFullscreen();
    }
    notifyListeners();
  }

  Future<void> _enterFullscreen(win.FullscreenState s) async {
    if (!settings.enabled) return;
    final exclusive = s == win.FullscreenState.exclusive;
    switch (settings.fullscreenMode) {
      case FullscreenMode.pause:
        engine.pausedForFullscreen = true;
        await _fsNotice('已暂停提醒，退出全屏后自动恢复。开始前先喝口水 💧', exclusive);
      case FullscreenMode.keep:
        await _fsNotice('全屏期间提醒照常，但不会抢焦点。开始前先喝口水 💧', exclusive);
      case FullscreenMode.ask:
        if (exclusive) {
          // 独占全屏点不到按钮，只能告知。
          await _notify('💧 开始前先喝口水',
              '全屏期间提醒只会以通知出现，不会打断你。要暂停可以用托盘菜单。');
        } else if (current == null) {
          await _show(ActiveReminder.fullscreen(ask: true));
        }
    }
  }

  Future<void> _fsNotice(String text, bool exclusive) async {
    if (exclusive) {
      await _notify('生活小助手', text);
      return;
    }
    if (current != null) return;
    await _show(ActiveReminder.fullscreen(ask: false, note: text));
    _noteTimer?.cancel();
    _noteTimer = Timer(const Duration(seconds: 8), () {
      if (current?.type == ReminderType.fullscreenNote) _dismiss();
    });
  }

  Future<void> _exitFullscreen() async {
    engine.pausedForFullscreen = false;
    final r = current;
    if (r != null &&
        (r.type == ReminderType.fullscreenAsk ||
            r.type == ReminderType.fullscreenNote)) {
      await _dismiss();
    }
    final d = _deferred;
    _deferred = null;
    if (d != null && current == null) {
      await _show(ActiveReminder.habit(d,
          forced: skips.isForced(d), skips: skips.skips(d)));
    } else if (d != null) {
      engine.resolved(d, done: false); // 没机会显示，重新计时
    }
  }

  /// 全屏询问的回答。
  Future<void> answerFullscreen({required bool pause}) async {
    engine.pausedForFullscreen = pause;
    await _dismiss();
  }

  Future<void> _notify(String title, String body) async {
    try {
      await _toast.show(id: 1, title: title, body: body);
    } catch (_) {
      // 系统通知不可用时静默。
    }
  }

  // ---------------------------------------------------------------- 窗口

  Rect _bottomRight(Size logical) {
    final scale = win.dpiScale(hwnd);
    final wa = win.workArea();
    final w = logical.width * scale, h = logical.height * scale;
    final m = 12 * scale;
    return Rect.fromLTWH(wa.right - w - m, wa.bottom - h - m, w, h);
  }

  Future<void> _show(ActiveReminder r) async {
    current = r;
    final inFullscreen = fullscreen != win.FullscreenState.none;
    final bigWalk = r.forced && r.type == ReminderType.walk && !inFullscreen;
    mode = bigWalk ? PanelMode.fullscreenReminder : PanelMode.reminder;
    notifyListeners();
    // 等这一帧画好再显示，避免闪一下旧内容。
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (bigWalk) {
      // 不可跳过的走动提醒：铺满屏幕并获取焦点（不在全屏游戏里时才这样）。
      win.setNoActivate(hwnd, false);
      win.placeAndShow(hwnd, win.screenRect(), activate: true, topmost: true);
    } else {
      // 其余提醒都是右下角的小浮窗，不抢焦点，能直接点按钮。
      win.setNoActivate(hwnd, true);
      win.placeAndShow(hwnd, _bottomRight(reminderSize),
          activate: false, topmost: true);
    }
  }

  Future<void> _dismiss() async {
    current = null;
    mode = PanelMode.hidden;
    notifyListeners();
    win.hideWindow(hwnd);
    win.setNoActivate(hwnd, false);
    // 被挡住的下一条提醒尽快补上。
    Timer(const Duration(seconds: 2), _tick);
  }

  /// 点托盘图标：打开/收起设置面板。
  Future<void> togglePanel() async {
    if (current != null) return;
    // 面板开着时点托盘图标：失焦先把它收起了，这次点击就别再打开。
    final hid = _hiddenByBlurAt;
    if (hid != null &&
        DateTime.now().difference(hid) < const Duration(milliseconds: 400)) {
      return;
    }
    if (mode == PanelMode.settings) {
      await hidePanel();
      return;
    }
    mode = PanelMode.settings;
    notifyListeners();
    win.setNoActivate(hwnd, false);
    win.placeAndShow(hwnd, _bottomRight(panelSize),
        activate: true, topmost: true);
  }

  Future<void> hidePanel() async {
    if (mode != PanelMode.settings) return;
    mode = PanelMode.hidden;
    notifyListeners();
    win.hideWindow(hwnd);
  }

  /// 像托盘弹出面板一样：点到别处就收起。
  DateTime? _hiddenByBlurAt;

  @override
  void onWindowBlur() {
    if (mode == PanelMode.settings) {
      _hiddenByBlurAt = DateTime.now();
      hidePanel();
    }
  }

  @override
  void onWindowClose() async {
    final r = current;
    if (r == null) {
      await hidePanel();
    } else if (!r.forced) {
      await (r.habit != null || r.supplement != null ? skip() : complete());
    }
  }

  // ---------------------------------------------------------------- 回应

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
    await _dismiss();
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
    await _dismiss();
  }

  // ---------------------------------------------------------------- 设置

  void pauseFor(Duration d) {
    engine.pausedUntil = DateTime.now().add(d);
    notifyListeners();
  }

  void resume() {
    engine.pausedUntil = null;
    engine.pausedForFullscreen = false;
    notifyListeners();
  }

  Timer? _saveDebounce;

  /// 设置改动立即生效，稍后写盘（像系统设置一样不需要点保存）。
  void updateSettings(void Function(Settings s) change) {
    change(settings);
    engine.settings = settings;
    if (skips.limit != settings.forceAfterSkips) {
      skips = SkipTracker(settings.forceAfterSkips, {
        for (final k in HabitKind.values) k: skips.skips(k),
      });
    }
    notifyListeners();
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 500), () async {
      await settings.save();
      await skips.save();
    });
  }

  /// 面板右下角「保存」：立即写盘并收起面板，程序继续在托盘运行。
  Future<void> saveAndClose() async {
    _saveDebounce?.cancel();
    await settings.save();
    await skips.save();
    await hidePanel();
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
    _fsTimer?.cancel();
    await settings.save();
    await _heartbeat(DateTime.now());
    await windowManager.setPreventClose(false);
    exit(0);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _fsTimer?.cancel();
    windowManager.removeListener(this);
    super.dispose();
  }
}
