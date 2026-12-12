import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'settings.dart';

/// 一段「在用设备」的时间。
class ActiveSpan {
  ActiveSpan(this.start, this.end);
  DateTime start;
  DateTime end;

  List<int> toJson() =>
      [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch];
  factory ActiveSpan.fromJson(List<dynamic> j) => ActiveSpan(
        DateTime.fromMillisecondsSinceEpoch(j[0] as int),
        DateTime.fromMillisecondsSinceEpoch(j[1] as int),
      );
}

class SleepNight {
  SleepNight(this.wakeDate, this.sleepAt, this.wakeAt, {this.early});

  /// 起床那天（只取年月日）。
  final DateTime wakeDate;
  final DateTime sleepAt;
  final DateTime wakeAt;

  Duration get length => wakeAt.difference(sleepAt);

  /// 电脑端按「关机时间段 + 关机时长」判定的结果；为空时按 [target] 比较入睡时间。
  final bool? early;

  /// 入睡时间相对 [target] 的分钟数，负数=比目标早。
  /// 以中午 12 点为界，把晚上和凌晨放在同一条时间线上比较。
  int minutesLate(TimeOfDayMin target) =>
      _nightMinutes(sleepAt.hour * 60 + sleepAt.minute) -
      _nightMinutes(target.minutes);

  bool isEarly(TimeOfDayMin target) => early ?? minutesLate(target) <= 0;

  Map<String, dynamic> toJson() => {
        'd': wakeDate.millisecondsSinceEpoch,
        's': sleepAt.millisecondsSinceEpoch,
        'w': wakeAt.millisecondsSinceEpoch,
        if (early != null) 'e': early,
      };
  factory SleepNight.fromJson(Map<String, dynamic> j) => SleepNight(
        DateTime.fromMillisecondsSinceEpoch(j['d'] as int),
        DateTime.fromMillisecondsSinceEpoch(j['s'] as int),
        DateTime.fromMillisecondsSinceEpoch(j['w'] as int),
        early: j['e'] as bool?,
      );
}

int _nightMinutes(int m) => m < 12 * 60 ? m + 24 * 60 : m;

/// 从使用记录推算作息：在「前一天 18:00 到当天 14:00」之间，
/// 找最长的一段没在用设备的空档，空档开始=入睡，结束=起床。
/// 空档不足 3 小时就认为没睡（或数据不全），返回 null。
SleepNight? detectSleep(List<ActiveSpan> spans, DateTime wakeDay) {
  final day = DateTime(wakeDay.year, wakeDay.month, wakeDay.day);
  final winStart = day.subtract(const Duration(hours: 6));
  final winEnd = day.add(const Duration(hours: 14));

  final inWin = spans
      .where((s) => s.end.isAfter(winStart) && s.start.isBefore(winEnd))
      .toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  // 窗口里没有任何使用记录（比如手机整晚没开过、或刚装 App），无法判断。
  if (inWin.isEmpty) return null;

  DateTime? bestStart;
  DateTime? bestEnd;
  var best = Duration.zero;
  var cursor = inWin.first.end;
  // 第一段使用之前的空档不算：不知道那之前你在不在用。
  for (final s in inWin.skip(1)) {
    if (s.start.isAfter(cursor)) {
      final gap = s.start.difference(cursor);
      if (gap > best) {
        best = gap;
        bestStart = cursor;
        bestEnd = s.start;
      }
    }
    if (s.end.isAfter(cursor)) cursor = s.end;
  }
  if (best < const Duration(hours: 3)) return null;
  return SleepNight(day, bestStart!, bestEnd!);
}

/// 电脑端：根据一次「关机（或睡眠）→ 开机」判断这一晚算不算早睡。
///
/// - 关机时刻落在 [Settings.shutdownStart, shutdownEnd) 里，并且
///   到下次开机隔了至少 [Settings.minSleepMinutes]，才算早睡；
/// - 比如设 23:00 关机：23:00 关、01:00 又开机不算；23:00 关、7:00 开算。
///
/// 白天短暂关机和睡觉无关：只有关机时刻在时间段内、或者关了 3 小时以上
/// 且是晚上（18:00–06:00）关的，才记为一晚。返回 null 表示不相关。
SleepNight? judgeShutdown(DateTime off, DateTime on, Settings s) {
  if (!on.isAfter(off)) return null;
  final gap = on.difference(off);
  final inWindow = inDailyWindow(off, s.shutdownStart, s.shutdownEnd);
  final evening = off.hour >= 18 || off.hour < 6;
  if (!inWindow && !(evening && gap >= const Duration(hours: 3))) return null;
  // 归到「哪一晚」：关机时刻往前推 12 小时所在的日期，起床日 = 那天 + 1。
  final k = off.subtract(const Duration(hours: 12));
  final wakeDate = DateTime(k.year, k.month, k.day + 1);
  return SleepNight(wakeDate, off, on,
      early: inWindow && gap >= Duration(minutes: s.minSleepMinutes));
}

/// 同一晚多次关机时，以最后一次（真正去睡的那次）为准：
/// 23:00 关、01:00 开、01:30 再关到早上，就按 01:30 算，不算早睡。
SleepNight mergeNight(SleepNight? existing, SleepNight next) {
  if (existing == null || existing.wakeDate != next.wakeDate) return next;
  return next.sleepAt.isAfter(existing.sleepAt) ? next : existing;
}

/// 根据最近若干晚生成早上的报告文字。
class SleepReport {
  SleepReport(this.nights, this.target, {this.desktop});
  final List<SleepNight> nights; // 按日期从新到旧
  final TimeOfDayMin target;

  /// 电脑端的设置（关机时间段、最短间隔），用来解释为什么算/不算早睡。
  final Settings? desktop;

  /// 从最近一晚往回数，连续早睡的天数。
  int get streak {
    var n = 0;
    for (final x in nights) {
      if (!x.isEarly(target)) break;
      n++;
    }
    return n;
  }

  String? averageBedtime({int days = 7}) {
    final xs = nights.take(days).toList();
    if (xs.isEmpty) return null;
    final avg = xs
            .map((x) => _nightMinutes(x.sleepAt.hour * 60 + x.sleepAt.minute))
            .reduce((a, b) => a + b) ~/
        xs.length;
    return TimeOfDayMin(avg % (24 * 60)).toString();
  }

  String headline() {
    if (nights.isEmpty) return '还没有足够的数据，用一两晚之后就能看到作息报告。';
    final last = nights.first;
    final t = _hm(last.sleepAt);
    final len = last.length;
    final h = len.inHours, m = len.inMinutes % 60;
    final d = desktop;
    if (d != null && last.early != null) {
      final b = StringBuffer(
          '昨晚 $t 关机，${_hm(last.wakeAt)} 开机，隔了 $h 小时 $m 分。');
      if (last.early!) {
        b.write('算早睡 👍');
      } else if (!inDailyWindow(last.sleepAt, d.shutdownStart, d.shutdownEnd)) {
        b.write('关机不在 ${d.shutdownStart}–${d.shutdownEnd} 之间，不算早睡。');
      } else {
        b.write('间隔不到 ${_hours(d.minSleepMinutes)} 小时，不算早睡。');
      }
      return b.toString();
    }
    final late = last.minutesLate(target);
    final b = StringBuffer('昨晚 $t 睡，睡了约 $h 小时 $m 分。');
    if (late <= 0) {
      b.write('比目标 $target 早 ${-late} 分钟 👍');
    } else {
      b.write('比目标 $target 晚了 $late 分钟。');
    }
    return b.toString();
  }

  static String _hours(int minutes) {
    final x = minutes / 60;
    return x == x.roundToDouble() ? '${x.round()}' : x.toStringAsFixed(1);
  }

  String detail() {
    final avg = averageBedtime();
    final s = streak;
    final parts = <String>[
      if (s > 0) '已连续早睡 $s 天' else '今晚早睡就能开始新的连续记录',
      if (avg != null)
        '近 ${nights.length.clamp(1, 7)} 晚平均 $avg ${desktop != null ? '关机' : '入睡'}',
    ];
    return parts.join('，');
  }

  static String _hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

/// 作息记录的本地存储。
class SleepStore {
  static const _nightsKey = 'sleep_nights_v1';
  static const _spansKey = 'active_spans_v1';

  static Future<List<SleepNight>> loadNights() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_nightsKey);
    if (raw == null) return [];
    final list = (jsonDecode(raw) as List)
        .map((e) => SleepNight.fromJson(Map<String, dynamic>.from(e)))
        .toList()
      ..sort((a, b) => b.wakeDate.compareTo(a.wakeDate));
    return list;
  }

  /// 写入一晚（同一天覆盖），只保留最近 60 晚。
  /// [merge] 为 true 时按 [mergeNight] 和已有记录合并。
  static Future<SleepNight> saveNight(SleepNight n, {bool merge = false}) async {
    final list = await loadNights();
    final old = list.where((x) => x.wakeDate == n.wakeDate).firstOrNull;
    if (merge) n = mergeNight(old, n);
    list.removeWhere((x) => x.wakeDate == n.wakeDate);
    list.insert(0, n);
    list.sort((a, b) => b.wakeDate.compareTo(a.wakeDate));
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _nightsKey, jsonEncode(list.take(60).map((e) => e.toJson()).toList()));
    return n;
  }

  static Future<List<ActiveSpan>> loadSpans() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_spansKey);
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((e) => ActiveSpan.fromJson(e as List))
        .toList();
  }

  /// 只保留最近 3 天的使用片段，够推算昨晚即可。
  static Future<void> saveSpans(List<ActiveSpan> spans, DateTime now) async {
    final cutoff = now.subtract(const Duration(days: 3));
    final keep = spans.where((s) => s.end.isAfter(cutoff)).toList();
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _spansKey, jsonEncode(keep.map((e) => e.toJson()).toList()));
  }
}
