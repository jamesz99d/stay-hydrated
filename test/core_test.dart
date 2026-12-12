import 'package:flutter_test/flutter_test.dart';
import 'package:stay_hydrated/core/desktop_engine.dart';
import 'package:stay_hydrated/core/settings.dart';
import 'package:stay_hydrated/core/skip_tracker.dart';
import 'package:stay_hydrated/core/sleep_report.dart';

void main() {
  group('SkipTracker', () {
    test('连续跳过 3 次后不可跳过，完成后清零', () {
      final t = SkipTracker(3);
      expect(t.skip(HabitKind.water), isTrue);
      expect(t.skip(HabitKind.water), isTrue);
      expect(t.isForced(HabitKind.water), isFalse);
      expect(t.skip(HabitKind.water), isTrue);
      expect(t.isForced(HabitKind.water), isTrue);
      expect(t.skip(HabitKind.water), isFalse);
      expect(t.skips(HabitKind.water), 3);
      expect(t.isForced(HabitKind.walk), isFalse, reason: '两类分开计');
      t.done(HabitKind.water);
      expect(t.isForced(HabitKind.water), isFalse);
      expect(t.skips(HabitKind.water), 0);
    });

    test('中间完成一次会打断连续跳过', () {
      final t = SkipTracker(3);
      t.skip(HabitKind.walk);
      t.skip(HabitKind.walk);
      t.done(HabitKind.walk);
      t.skip(HabitKind.walk);
      expect(t.isForced(HabitKind.walk), isFalse);
    });
  });

  group('DesktopEngine', () {
    final day = DateTime(2026, 12, 11, 10);

    HabitKind? run(DesktopEngine e, DateTime from, int minutes,
        {Duration idle = Duration.zero}) {
      HabitKind? got;
      for (var i = 0; i <= minutes; i++) {
        got ??= e.tick(from.add(Duration(minutes: i)), idle);
      }
      return got;
    }

    test('连续在电脑前 45 分钟提醒走动', () {
      final e = DesktopEngine(Settings(waterIntervalMin: 999));
      expect(run(e, day, 44), isNull);
      expect(e.tick(day.add(const Duration(minutes: 45)), Duration.zero),
          HabitKind.walk);
    });

    test('离开电脑（空闲超过 5 分钟）后久坐计时清零', () {
      final e = DesktopEngine(Settings(waterIntervalMin: 999));
      run(e, day, 40);
      run(e, day.add(const Duration(minutes: 41)), 6,
          idle: const Duration(minutes: 6));
      expect(e.sitting, Duration.zero);
      expect(run(e, day.add(const Duration(minutes: 48)), 40), isNull);
    });

    test('电脑睡眠（两次滴答间隔很长）视为离开', () {
      final e = DesktopEngine(Settings(waterIntervalMin: 999));
      run(e, day, 40);
      e.tick(day.add(const Duration(hours: 2)), Duration.zero);
      expect(e.sitting, Duration.zero);
    });

    test('离开时喝水计时暂停而不是清零', () {
      final e = DesktopEngine(Settings(walkIntervalMin: 999));
      run(e, day, 30);
      run(e, day.add(const Duration(minutes: 31)), 20,
          idle: const Duration(minutes: 10));
      final before = e.sinceWater;
      expect(before, const Duration(minutes: 30));
    });

    test('提醒未回应前不重复弹，回应后重新计时', () {
      final e = DesktopEngine(Settings(waterIntervalMin: 999));
      expect(run(e, day, 45), HabitKind.walk);
      expect(run(e, day.add(const Duration(minutes: 46)), 30), isNull);
      e.resolved(HabitKind.walk, done: false);
      expect(e.sitting, Duration.zero);
    });

    test('没有时间段限制，深夜也照常计时', () {
      final e = DesktopEngine(Settings(waterIntervalMin: 999));
      expect(run(e, DateTime(2026, 12, 11, 23, 10), 45), HabitKind.walk);
    });

    test('总开关关闭时完全不提醒', () {
      final e = DesktopEngine(Settings(enabled: false, waterIntervalMin: 30));
      expect(run(e, day, 120), isNull);
    });

    test('全屏时选择暂停：不提醒，退出后恢复', () {
      final e = DesktopEngine(Settings(waterIntervalMin: 999));
      e.pausedForFullscreen = true;
      expect(run(e, day, 60), isNull);
      e.pausedForFullscreen = false;
      expect(e.tick(day.add(const Duration(minutes: 61)), Duration.zero),
          HabitKind.walk, reason: '玩了一小时，退出全屏后马上提醒走动');
    });

    test('保健品到点提醒、稍后、吃过后当天不再提醒', () {
      final e = DesktopEngine(Settings(
          supplements: [Supplement('维生素D', TimeOfDayMin.hm(9, 0))]));
      expect(e.dueSupplement(DateTime(2026, 12, 11, 8, 59)), isNull);
      final s = e.dueSupplement(DateTime(2026, 12, 11, 9, 0))!;
      e.supplementSnooze(DateTime(2026, 12, 11, 9, 0), s,
          const Duration(minutes: 10));
      expect(e.dueSupplement(DateTime(2026, 12, 11, 9, 5)), isNull);
      expect(e.dueSupplement(DateTime(2026, 12, 11, 9, 10)), isNotNull);
      e.supplementTaken(DateTime(2026, 12, 11, 9, 10), s);
      expect(e.dueSupplement(DateTime(2026, 12, 11, 15, 0)), isNull);
      expect(e.dueSupplement(DateTime(2026, 12, 12, 9, 0)), isNotNull);
    });
  });

  group('作息推算', () {
    DateTime t(int d, int h, int m) => DateTime(2026, 12, d, h, m);

    test('最长空档 = 入睡到起床；凌晨短暂看手机不影响', () {
      final spans = [
        ActiveSpan(t(10, 19, 0), t(10, 21, 0)),
        ActiveSpan(t(10, 22, 0), t(11, 0, 40)),
        ActiveSpan(t(11, 3, 10), t(11, 3, 12)), // 半夜醒来看了眼时间
        ActiveSpan(t(11, 7, 50), t(11, 9, 0)),
      ];
      final n = detectSleep(spans, t(11, 9, 0))!;
      expect(n.sleepAt, t(11, 3, 12));
      expect(n.wakeAt, t(11, 7, 50));
    });

    test('无半夜醒来时', () {
      final spans = [
        ActiveSpan(t(10, 22, 0), t(10, 23, 20)),
        ActiveSpan(t(11, 7, 30), t(11, 8, 0)),
      ];
      final n = detectSleep(spans, t(11, 8, 0))!;
      expect(n.sleepAt, t(10, 23, 20));
      expect(n.isEarly(TimeOfDayMin.hm(23, 30)), isTrue);
      expect(n.minutesLate(TimeOfDayMin.hm(23, 0)), 20);
    });

    test('凌晨入睡与目标比较跨午夜', () {
      final n = SleepNight(t(11, 0, 0), t(11, 1, 0), t(11, 8, 0));
      expect(n.minutesLate(TimeOfDayMin.hm(23, 30)), 90);
    });

    test('数据不足返回 null', () {
      expect(detectSleep([], t(11, 8, 0)), isNull);
      expect(
          detectSleep([ActiveSpan(t(11, 7, 0), t(11, 8, 0))], t(11, 8, 0)),
          isNull);
    });

    test('报告：连续早睡天数和平均入睡时间', () {
      final target = TimeOfDayMin.hm(23, 30);
      final nights = [
        SleepNight(t(11, 0, 0), t(10, 23, 0), t(11, 7, 0)),
        SleepNight(t(10, 0, 0), t(9, 23, 20), t(10, 7, 0)),
        SleepNight(t(9, 0, 0), t(9, 0, 30), t(9, 8, 0)),
      ];
      final r = SleepReport(nights, target);
      expect(r.streak, 2);
      expect(r.averageBedtime(), '23:36');
      expect(r.headline(), contains('23:00'));
      expect(r.detail(), contains('连续早睡 2 天'));
    });

    group('电脑端：按关机时间段判定早睡', () {
      final s = Settings(
          shutdownStart: TimeOfDayMin.hm(22, 30),
          shutdownEnd: TimeOfDayMin.hm(23, 30),
          minSleepMinutes: 450);

      test('23:00 关、07:00 开 → 早睡', () {
        final n = judgeShutdown(t(10, 23, 0), t(11, 7, 0), s)!;
        expect(n.early, isTrue);
        expect(n.wakeDate, DateTime(2026, 12, 11));
      });

      test('23:00 关、01:00 又开 → 不算', () {
        final n = judgeShutdown(t(10, 23, 0), t(11, 1, 0), s)!;
        expect(n.early, isFalse);
      });

      test('关机不在时间段内 → 不算', () {
        final n = judgeShutdown(t(11, 0, 30), t(11, 9, 0), s)!;
        expect(n.early, isFalse);
        expect(n.wakeDate, DateTime(2026, 12, 11), reason: '凌晨关机仍归到同一晚');
      });

      test('隔的时间差一点不够 → 不算', () {
        expect(judgeShutdown(t(10, 23, 0), t(11, 6, 20), s)!.early, isFalse);
        expect(judgeShutdown(t(10, 23, 0), t(11, 6, 30), s)!.early, isTrue);
      });

      test('白天关机和睡觉无关', () {
        expect(judgeShutdown(t(11, 12, 0), t(11, 14, 0), s), isNull);
        expect(judgeShutdown(t(11, 19, 0), t(11, 20, 0), s), isNull,
            reason: '晚上关一小时也不算一晚');
      });

      test('关了又开、再关：以最后一次为准', () {
        final a = judgeShutdown(t(10, 23, 0), t(11, 1, 0), s)!;
        final b = judgeShutdown(t(11, 1, 30), t(11, 8, 30), s)!;
        final m = mergeNight(a, b);
        expect(m.sleepAt, t(11, 1, 30));
        expect(m.early, isFalse);
      });

      test('跨午夜的时间段', () {
        final s2 = Settings(
            shutdownStart: TimeOfDayMin.hm(23, 30),
            shutdownEnd: TimeOfDayMin.hm(0, 30),
            minSleepMinutes: 420);
        expect(judgeShutdown(t(11, 0, 10), t(11, 7, 30), s2)!.early, isTrue);
      });

      test('报告文字说明原因', () {
        final r = SleepReport(
            [judgeShutdown(t(10, 23, 0), t(11, 1, 0), s)!],
            TimeOfDayMin.hm(23, 30),
            desktop: s);
        expect(r.headline(), contains('间隔不到 7.5 小时'));
        expect(r.streak, 0);
      });
    });
  });

  test('旧版设置（paused）迁移到总开关', () {
    expect(Settings.fromJson({'paused': true}).enabled, isFalse);
    expect(Settings.fromJson({}).enabled, isTrue);
  });

  test('设置序列化往返', () {
    final s = Settings(
        waterIntervalMin: 50,
        supplements: [Supplement('鱼油', TimeOfDayMin.hm(20, 15))]);
    final back = Settings.fromJson(s.toJson());
    expect(back.waterIntervalMin, 50);
    expect(back.supplements.single.name, '鱼油');
    expect(back.supplements.single.time, TimeOfDayMin.hm(20, 15));
    expect(back.fullscreenMode, FullscreenMode.ask);
    expect(back.minSleepMinutes, 450);
  });
}
