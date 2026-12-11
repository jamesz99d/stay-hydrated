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

/// 所有可调设置。两端各自保存，暂不同步。
class Settings {
  Settings({
    this.waterIntervalMin = 60,
    this.walkIntervalMin = 45,
    TimeOfDayMin? activeStart,
    TimeOfDayMin? activeEnd,
    this.supplements = const [Supplement('保健品', TimeOfDayMin(9 * 60))],
    this.forceAfterSkips = 3,
    this.idleAwayMin = 5,
    this.forcedWalkSeconds = 60,
    TimeOfDayMin? bedtimeTarget,
    TimeOfDayMin? morningReportTime,
    this.paused = false,
  })  : activeStart = activeStart ?? TimeOfDayMin.hm(9, 0),
        activeEnd = activeEnd ?? TimeOfDayMin.hm(22, 0),
        bedtimeTarget = bedtimeTarget ?? TimeOfDayMin.hm(23, 30),
        morningReportTime = morningReportTime ?? TimeOfDayMin.hm(8, 30);

  /// 喝水间隔（分钟）。电脑端只在你在电脑前时计时。
  int waterIntervalMin;

  /// 连续坐多久提醒起来走（分钟）。
  int walkIntervalMin;

  /// 每天提醒的时间段。
  TimeOfDayMin activeStart;
  TimeOfDayMin activeEnd;

  List<Supplement> supplements;

  /// 连续跳过几次后，下一次提醒不可跳过。
  int forceAfterSkips;

  /// 电脑端：键鼠无操作超过这么多分钟，视为离开（久坐计时清零、喝水计时暂停）。
  int idleAwayMin;

  /// 电脑端：强制走动提醒至少显示多少秒后才能点「我走回来了」。
  int forcedWalkSeconds;

  /// 早睡目标：在这之前睡算「早睡」。
  TimeOfDayMin bedtimeTarget;

  /// 安卓：每天早上推送作息报告的时间。
  TimeOfDayMin morningReportTime;

  bool paused;

  bool isActiveAt(DateTime t) {
    final m = t.hour * 60 + t.minute;
    if (activeStart.minutes <= activeEnd.minutes) {
      return m >= activeStart.minutes && m < activeEnd.minutes;
    }
    return m >= activeStart.minutes || m < activeEnd.minutes;
  }

  Map<String, dynamic> toJson() => {
        'waterIntervalMin': waterIntervalMin,
        'walkIntervalMin': walkIntervalMin,
        'activeStart': activeStart.toString(),
        'activeEnd': activeEnd.toString(),
        'supplements': supplements.map((s) => s.toJson()).toList(),
        'forceAfterSkips': forceAfterSkips,
        'idleAwayMin': idleAwayMin,
        'forcedWalkSeconds': forcedWalkSeconds,
        'bedtimeTarget': bedtimeTarget.toString(),
        'morningReportTime': morningReportTime.toString(),
        'paused': paused,
      };

  factory Settings.fromJson(Map<String, dynamic> j) {
    final d = Settings();
    TimeOfDayMin t(String k, TimeOfDayMin def) =>
        j[k] is String ? TimeOfDayMin.parse(j[k] as String) : def;
    return Settings(
      waterIntervalMin: j['waterIntervalMin'] as int? ?? d.waterIntervalMin,
      walkIntervalMin: j['walkIntervalMin'] as int? ?? d.walkIntervalMin,
      activeStart: t('activeStart', d.activeStart),
      activeEnd: t('activeEnd', d.activeEnd),
      supplements: (j['supplements'] as List?)
              ?.map((e) => Supplement.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          d.supplements,
      forceAfterSkips: j['forceAfterSkips'] as int? ?? d.forceAfterSkips,
      idleAwayMin: j['idleAwayMin'] as int? ?? d.idleAwayMin,
      forcedWalkSeconds: j['forcedWalkSeconds'] as int? ?? d.forcedWalkSeconds,
      bedtimeTarget: t('bedtimeTarget', d.bedtimeTarget),
      morningReportTime: t('morningReportTime', d.morningReportTime),
      paused: j['paused'] as bool? ?? false,
    );
  }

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
