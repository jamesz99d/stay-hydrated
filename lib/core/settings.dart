import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 一天中的时刻（分钟数，0..1439）。
class TimeOfDayMin {
  const TimeOfDayMin(this.minutes);
  TimeOfDayMin.hm(int h, int m) : minutes = h * 60 + m;
  factory TimeOfDayMin.parse(String s) {
    final p = s.split(':');
    return TimeOfDayMin.hm(int.parse(p[0]), int.parse(p[1]));
  }

  final int minutes;
  int get hour => minutes ~/ 60;
  int get minute => minutes % 60;

  @override
  String toString() =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is TimeOfDayMin && other.minutes == minutes;
  @override
  int get hashCode => minutes.hashCode;
}

class Supplement {
  const Supplement(this.name, this.time);
  final String name;
  final TimeOfDayMin time;

  Map<String, dynamic> toJson() => {'name': name, 'time': time.toString()};
  factory Supplement.fromJson(Map<String, dynamic> j) =>
      Supplement(j['name'] as String, TimeOfDayMin.parse(j['time'] as String));
}

/// 进入全屏（游戏、看视频）时怎么处理提醒。电脑端专用。
enum FullscreenMode {
  ask('每次问我'),
  pause('自动暂停提醒'),
  keep('不暂停，照常提醒');

  const FullscreenMode(this.label);
  final String label;
}

/// 所有可调设置。两端各自保存，暂不同步。
class Settings {
  Settings({
    this.enabled = true,
    this.waterIntervalMin = 60,
    this.walkIntervalMin = 45,
    this.supplements = const [Supplement('保健品', TimeOfDayMin(9 * 60))],
    this.forceAfterSkips = 3,
    this.idleAwayMin = 5,
    this.forcedWalkSeconds = 60,
    TimeOfDayMin? bedtimeTarget,
    TimeOfDayMin? morningReportTime,
    TimeOfDayMin? shutdownStart,
    TimeOfDayMin? shutdownEnd,
    this.minSleepMinutes = 450,
    this.fullscreenMode = FullscreenMode.ask,
    TimeOfDayMin? anchor,
  })  : bedtimeTarget = bedtimeTarget ?? TimeOfDayMin.hm(23, 30),
        morningReportTime = morningReportTime ?? TimeOfDayMin.hm(8, 30),
        shutdownStart = shutdownStart ?? TimeOfDayMin.hm(22, 30),
        shutdownEnd = shutdownEnd ?? TimeOfDayMin.hm(23, 30),
        anchor = anchor ?? TimeOfDayMin.hm(9, 0);

  /// 总开关：关了就完全不提醒；开着就按频率提醒。
  bool enabled;

  /// 喝水间隔（分钟）。电脑端只在你在电脑前时计时。
  int waterIntervalMin;

  /// 连续坐多久提醒起来走（分钟）。手机端按这个间隔提醒。
  int walkIntervalMin;

  List<Supplement> supplements;

  /// 连续跳过几次后，下一次提醒不可跳过。
  int forceAfterSkips;

  /// 电脑端：键鼠无操作超过这么多分钟，视为离开（久坐计时清零、喝水计时暂停）。
  int idleAwayMin;

  /// 电脑端：强制走动提醒至少显示多少秒后才能点「我走回来了」。
  int forcedWalkSeconds;

  /// 手机端早睡目标：最后熄屏早于这个时间算「早睡」。
  /// 也是手机端夜间免打扰的开始（到 [morningReportTime] 结束）。
  TimeOfDayMin bedtimeTarget;

  /// 安卓：每天早上推送作息报告的时间。
  TimeOfDayMin morningReportTime;

  /// 电脑端早睡：在这个时间段内关机才算早睡。
  TimeOfDayMin shutdownStart;
  TimeOfDayMin shutdownEnd;

  /// 电脑端早睡：关机到下次开机至少隔这么久（分钟）才算睡了一整晚。
  int minSleepMinutes;

  FullscreenMode fullscreenMode;

  /// 手机端：提醒从这个时刻起按间隔排（打开总开关的时刻）。
  TimeOfDayMin anchor;

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'waterIntervalMin': waterIntervalMin,
        'walkIntervalMin': walkIntervalMin,
        'supplements': supplements.map((s) => s.toJson()).toList(),
        'forceAfterSkips': forceAfterSkips,
        'idleAwayMin': idleAwayMin,
        'forcedWalkSeconds': forcedWalkSeconds,
        'bedtimeTarget': bedtimeTarget.toString(),
        'morningReportTime': morningReportTime.toString(),
        'shutdownStart': shutdownStart.toString(),
        'shutdownEnd': shutdownEnd.toString(),
        'minSleepMinutes': minSleepMinutes,
        'fullscreenMode': fullscreenMode.name,
        'anchor': anchor.toString(),
      };

  factory Settings.fromJson(Map<String, dynamic> j) {
    final d = Settings();
    TimeOfDayMin t(String k, TimeOfDayMin def) =>
        j[k] is String ? TimeOfDayMin.parse(j[k] as String) : def;
    return Settings(
      // 旧版本用的是 paused（暂停），新版本是 enabled（总开关）。
      enabled: j['enabled'] as bool? ?? !(j['paused'] as bool? ?? false),
      waterIntervalMin: j['waterIntervalMin'] as int? ?? d.waterIntervalMin,
      walkIntervalMin: j['walkIntervalMin'] as int? ?? d.walkIntervalMin,
      supplements: (j['supplements'] as List?)
              ?.map((e) => Supplement.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          d.supplements,
      forceAfterSkips: j['forceAfterSkips'] as int? ?? d.forceAfterSkips,
      idleAwayMin: j['idleAwayMin'] as int? ?? d.idleAwayMin,
      forcedWalkSeconds: j['forcedWalkSeconds'] as int? ?? d.forcedWalkSeconds,
      bedtimeTarget: t('bedtimeTarget', d.bedtimeTarget),
      morningReportTime: t('morningReportTime', d.morningReportTime),
      shutdownStart: t('shutdownStart', d.shutdownStart),
      shutdownEnd: t('shutdownEnd', d.shutdownEnd),
      minSleepMinutes: j['minSleepMinutes'] as int? ?? d.minSleepMinutes,
      fullscreenMode: FullscreenMode.values
              .where((m) => m.name == j['fullscreenMode'])
              .firstOrNull ??
          d.fullscreenMode,
      anchor: t('anchor', t('activeStart', d.anchor)),
    );
  }

  Settings copy() => Settings.fromJson(toJson());

  static const _key = 'settings_v1';

  static Future<Settings> load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final raw = p.getString(_key);
    if (raw == null) return Settings();
    try {
      return Settings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return Settings();
    }
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(toJson()));
  }
}

/// [t] 是否落在 [start, end) 这个每天的时间段里（支持跨午夜，如 22:30–01:00）。
bool inDailyWindow(DateTime t, TimeOfDayMin start, TimeOfDayMin end) {
  final m = t.hour * 60 + t.minute;
  if (start.minutes == end.minutes) return false;
  if (start.minutes < end.minutes) {
    return m >= start.minutes && m < end.minutes;
  }
  return m >= start.minutes || m < end.minutes;
}
