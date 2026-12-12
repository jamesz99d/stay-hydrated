import 'settings.dart';
import 'skip_tracker.dart';

/// 电脑端的提醒计时器，纯逻辑、按「滴答」驱动，便于测试。
///
/// - 你在电脑前（键鼠空闲 < idleAwayMin）时，久坐和喝水计时累加；
/// - 离开（空闲 ≥ idleAwayMin，或电脑睡眠/关机导致两次滴答间隔过长）时，
///   久坐计时清零（你已经起来过了），喝水计时暂停；
/// - 程序一打开就开始计时，没有「每天提醒时间段」；总开关关掉就完全不提醒。
class DesktopEngine {
  DesktopEngine(this.settings);

  Settings settings;

  Duration sitting = Duration.zero;
  Duration sinceWater = Duration.zero;
  DateTime? _lastTick;

  /// 临时暂停（托盘菜单「暂停 1 小时」）。
  DateTime? pausedUntil;

  /// 全屏时选择了暂停；退出全屏自动恢复。
  bool pausedForFullscreen = false;

  bool isPaused(DateTime now) =>
      !settings.enabled ||
      pausedForFullscreen ||
      (pausedUntil != null && now.isBefore(pausedUntil!));

  /// 当前正在显示、等待回应的提醒，避免重复弹出。
  HabitKind? pending;

  /// 今天已经处理过的保健品（key: 日期+名字）。
  final Set<String> supplementsHandled = {};
  final Map<String, DateTime> _supplementSnoozedUntil = {};

  static const _maxGapAsPresent = Duration(minutes: 3);

  bool isAway(Duration idle) => idle >= Duration(minutes: settings.idleAwayMin);

  /// 每次滴答调用。返回此刻需要提醒的习惯（最多一个），没有则返回 null。
  HabitKind? tick(DateTime now, Duration idle) {
    final last = _lastTick;
    _lastTick = now;
    if (last == null) return null;
    final dt = now.difference(last);

    if (dt > _maxGapAsPresent || isAway(idle)) {
      sitting = Duration.zero;
      return null;
    }
    sitting += dt;
    sinceWater += dt;

    if (isPaused(now) || pending != null) {
      return null;
    }
    // 走动优先：起来走的时候顺便喝水。
    if (sitting >= Duration(minutes: settings.walkIntervalMin)) {
      pending = HabitKind.walk;
      return pending;
    }
    if (sinceWater >= Duration(minutes: settings.waterIntervalMin)) {
      pending = HabitKind.water;
      return pending;
    }
    return null;
  }

  /// 提醒得到回应（完成或跳过）后调用：该项重新计时。
  void resolved(HabitKind k, {required bool done}) {
    pending = null;
    switch (k) {
      case HabitKind.walk:
        sitting = Duration.zero;
        if (done) sinceWater = Duration.zero; // 走动提醒里也提示了喝水
      case HabitKind.water:
        sinceWater = Duration.zero;
    }
  }

  static String _dayKey(DateTime t) => '${t.year}-${t.month}-${t.day}';

  /// 返回此刻到点、尚未处理的保健品。
  Supplement? dueSupplement(DateTime now) {
    final m = now.hour * 60 + now.minute;
    for (final s in settings.supplements) {
      final key = '${_dayKey(now)}|${s.name}|${s.time}';
      if (supplementsHandled.contains(key)) continue;
      if (m < s.time.minutes) continue;
      final snooze = _supplementSnoozedUntil[key];
      if (snooze != null && now.isBefore(snooze)) continue;
      return s;
    }
    return null;
  }

  void supplementTaken(DateTime now, Supplement s) =>
      supplementsHandled.add('${_dayKey(now)}|${s.name}|${s.time}');

  void supplementSnooze(DateTime now, Supplement s, Duration d) =>
      _supplementSnoozedUntil['${_dayKey(now)}|${s.name}|${s.time}'] =
          now.add(d);
}
