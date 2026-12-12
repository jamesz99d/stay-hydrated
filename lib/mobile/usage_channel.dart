import 'package:flutter/services.dart';

import '../core/sleep_report.dart';

/// 安卓：读取系统的亮屏/熄屏记录，用来推算昨晚几点睡。
class UsageChannel {
  static const _ch = MethodChannel('stay_hydrated/usage');

  static Future<bool> hasPermission() async =>
      await _ch.invokeMethod<bool>('hasPermission') ?? false;

  static Future<void> openSettings() => _ch.invokeMethod('openSettings');

  static Future<List<ActiveSpan>> screenOnSpans(
      DateTime start, DateTime end) async {
    final raw = await _ch.invokeListMethod<List<Object?>>('screenEvents', {
          'start': start.millisecondsSinceEpoch,
          'end': end.millisecondsSinceEpoch,
        }) ??
        const [];
    return eventsToSpans(
      raw.map((e) => (e[0] == 1, (e[1] as num).toInt())).toList(),
      start,
      end,
    );
  }
}

/// 把 (是否亮屏, 时间戳) 序列转换成「亮屏片段」。
List<ActiveSpan> eventsToSpans(
    List<(bool, int)> events, DateTime start, DateTime end) {
  final spans = <ActiveSpan>[];
  DateTime? on;
  var first = true;
  for (final (isOn, ms) in events) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    if (isOn) {
      on ??= t;
    } else {
      // 第一条就是熄屏：说明窗口开始时屏幕亮着。
      final s = on ?? (first ? start : null);
      if (s != null) spans.add(ActiveSpan(s, t));
      on = null;
    }
    first = false;
  }
  if (on != null) spans.add(ActiveSpan(on, end));
  return spans;
}
