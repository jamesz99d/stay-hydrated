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
  SleepNight(this.wakeDate, this.sleepAt, this.wakeAt);

  /// 起床那天（只取年月日）。
  final DateTime wakeDate;
  final DateTime sleepAt;
  final DateTime wakeAt;

  Duration get length => wakeAt.difference(sleepAt);

  /// 入睡时间相对 [target] 的分钟数，负数=比目标早。
  /// 以中午 12 点为界，把晚上和凌晨放在同一条时间线上比较。
  int minutesLate(TimeOfDayMin target) =>
      _nightMinutes(sleepAt.hour * 60 + sleepAt.minute) -
      _nightMinutes(target.minutes);

  bool isEarly(TimeOfDayMin target) => minutesLate(target) <= 0;

  Map<String, dynamic> toJson() => {
        'd': wakeDate.millisecondsSinceEpoch,
        's': sleepAt.millisecondsSinceEpoch,
        'w': wakeAt.millisecondsSinceEpoch,
      };
  factory SleepNight.fromJson(Map<String, dynamic> j) => SleepNight(
        DateTime.fromMillisecondsSinceEpoch(j['d'] as int),
        DateTime.fromMillisecondsSinceEpoch(j['s'] as int),
        DateTime.fromMillisecondsSinceEpoch(j['w'] as int),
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

/// 根据最近若干晚生成早上的报告文字。
class SleepReport {
  SleepReport(this.nights, this.target);
  final List<SleepNight> nights; // 按日期从新到旧
  final TimeOfDayMin target;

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
    final late = last.minutesLate(target);
    final len = last.length;
    final h = len.inHours, m = len.inMinutes % 60;
    final b = StringBuffer('昨晚 $t 睡，睡了约 $h 小时 $m 分。');
    if (late <= 0) {
      b.write('比目标 $target 早 ${-late} 分钟 👍');
    } else {
      b.write('比目标 $target 晚了 $late 分钟。');
    }
    return b.toString();
  }

  String detail() {
    final avg = averageBedtime();
    final s = streak;
    final parts = <String>[
      if (s > 0) '已连续早睡 $s 天' else '今晚早睡就能开始新的连续记录',
      if (avg != null) '近 ${nights.length.clamp(1, 7)} 晚平均 $avg 入睡',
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
  static Future<void> saveNight(SleepNight n) async {
    final list = await loadNights();
    list.removeWhere((x) => x.wakeDate == n.wakeDate);
    list.insert(0, n);
    list.sort((a, b) => b.wakeDate.compareTo(a.wakeDate));
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _nightsKey, jsonEncode(list.take(60).map((e) => e.toJson()).toList()));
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

/// 把「在用」的时刻累积成片段：相邻两次活跃间隔不超过 [mergeGap] 就并入同一段。
class ActivityRecorder {
  ActivityRecorder(this.spans, {this.mergeGap = const Duration(minutes: 10)});
  final List<ActiveSpan> spans;
  final Duration mergeGap;

  void markActive(DateTime t) {
    if (spans.isNotEmpty) {
      final last = spans.last;
      if (!t.isBefore(last.start) && t.difference(last.end) <= mergeGap) {
        if (t.isAfter(last.end)) last.end = t;
        return;
      }
    }
    spans.add(ActiveSpan(t, t));
  }
}
