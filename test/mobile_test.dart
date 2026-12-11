import 'package:flutter_test/flutter_test.dart';
import 'package:stay_hydrated/core/settings.dart';
import 'package:stay_hydrated/mobile/mobile_scheduler.dart';
import 'package:stay_hydrated/mobile/usage_channel.dart';

void main() {
  test('安卓提醒时刻：9:00-22:00 每 60 分钟喝水，和走动重合的去掉', () {
    final s = Settings(waterIntervalMin: 60, walkIntervalMin: 45);
    final water = MobileScheduler.waterSlots(s).map((t) => t.toString());
    final walk = MobileScheduler.slots(s, 45).map((t) => t.toString());
    expect(walk.first, '09:45');
    expect(walk, contains('12:00'));
    expect(water.first, '10:00');
    expect(water, isNot(contains('12:00')), reason: '12:00 已有走动提醒');
    expect(water.last, '20:00', reason: '21:00 也和走动重合');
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
