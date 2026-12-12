import 'package:flutter_test/flutter_test.dart';
import 'package:stay_hydrated/core/settings.dart';
import 'package:stay_hydrated/mobile/mobile_scheduler.dart';
import 'package:stay_hydrated/mobile/usage_channel.dart';

void main() {
  test('安卓提醒时刻：从打开开关的时刻起按间隔，夜间不打扰，和走动重合的喝水去掉', () {
    final s = Settings(
      waterIntervalMin: 60,
      walkIntervalMin: 45,
      anchor: TimeOfDayMin.hm(9, 0),
      bedtimeTarget: TimeOfDayMin.hm(23, 30),
      morningReportTime: TimeOfDayMin.hm(8, 30),
    );
    final water = MobileScheduler.waterSlots(s).map((t) => t.toString()).toList();
    final walk = MobileScheduler.slots(s, 45).map((t) => t.toString()).toList();
    expect(walk.first, '09:00', reason: '每天从打开开关的时刻开始');
    expect(walk, contains('09:45'));
    expect(walk, contains('12:00'));
    expect(water, contains('10:00'));
    expect(water, isNot(contains('12:00')), reason: '12:00 已有走动提醒');
    expect(water, contains('23:00'));
    expect(water, isNot(contains('00:00')), reason: '23:30–08:30 不打扰');
    expect(water, isNot(contains('08:00')));
  });

  test('亮屏事件转成使用片段', () {
    final start = DateTime(2026, 12, 10, 18);
    final end = DateTime(2026, 12, 11, 9);
    int ms(int d, int h, int m) =>
        DateTime(2026, 12, d, h, m).millisecondsSinceEpoch;
    final spans = eventsToSpans([
      (false, ms(10, 19, 0)), // 窗口开始时屏幕亮着
      (true, ms(10, 22, 0)),
      (false, ms(10, 23, 40)),
      (true, ms(11, 7, 30)),
    ], start, end);
    expect(spans.length, 3);
    expect(spans[0].start, start);
    expect(spans[1].end, DateTime(2026, 12, 10, 23, 40));
    expect(spans[2].end, end);
  });
}
