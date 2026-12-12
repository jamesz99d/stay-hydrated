import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_hydrated/core/settings.dart';
import 'package:stay_hydrated/core/skip_tracker.dart';
import 'package:stay_hydrated/core/sleep_report.dart';
import 'package:stay_hydrated/desktop/desktop_app.dart';
import 'package:stay_hydrated/desktop/desktop_controller.dart';
import 'package:stay_hydrated/desktop/widgets.dart';

Widget _wrap(Widget child) => FluentApp(
      theme: FluentThemeData(fontFamily: 'MiSans'),
      home: child,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('托盘面板在 380×620 里排得下', (tester) async {
    tester.view.physicalSize = const Size(380, 620);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = await DesktopController.create();
    await tester.pumpWidget(_wrap(SettingsPanel(c: c)));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('生活小助手'), findsOneWidget);
    // 滚到底，所有分组都能渲染出来
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('开机自动启动'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    expect(find.text('退出'), findsNothing, reason: '退出只在托盘菜单里');
  });

  testWidgets('每种提醒浮窗在 360×236 里排得下', (tester) async {
    tester.view.physicalSize = const Size(360, 236);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = await DesktopController.create();
    final report = SleepReport([
      SleepNight(DateTime(2026, 12, 11), DateTime(2026, 12, 10, 23, 5),
          DateTime(2026, 12, 11, 7, 20), early: true)
    ], TimeOfDayMin.hm(23, 30), desktop: c.settings);
    final all = [
      ActiveReminder.habit(HabitKind.water, forced: false, skips: 1),
      ActiveReminder.habit(HabitKind.water, forced: true, skips: 3),
      ActiveReminder.habit(HabitKind.walk, forced: true, skips: 3),
      ActiveReminder.supplement(Supplement('维生素D', TimeOfDayMin.hm(9, 0))),
      ActiveReminder.report(report),
      ActiveReminder.fullscreen(ask: true),
      ActiveReminder.fullscreen(ask: false, note: '已暂停提醒，退出全屏后自动恢复。开始前先喝口水 💧'),
    ];
    for (final r in all) {
      await tester.pumpWidget(_wrap(ReminderCard(key: ObjectKey(r), c: c, r: r)));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: r.type.name);
    }
    // 不可跳过的喝水：没有跳过按钮
    await tester.pumpWidget(_wrap(ReminderCard(
        key: const ValueKey('f'),
        c: c,
        r: ActiveReminder.habit(HabitKind.water, forced: true, skips: 3))));
    expect(find.textContaining(RegExp(r'^跳过 ')), findsNothing);
    expect(find.text('喝了'), findsOneWidget);
  });

  testWidgets('时间输入：键盘输入、滚轮、上下键', (tester) async {
    var v = TimeOfDayMin.hm(23, 0);
    await tester.pumpWidget(_wrap(ScaffoldPage(
      content: StatefulBuilder(
        builder: (context, set) => Center(
            child: TimeBox(value: v, onChanged: (x) => set(() => v = x))),
      ),
    )));
    final boxes = find.byType(TextBox);
    expect(boxes, findsNWidgets(2));

    // 键盘直接输入分钟
    await tester.tap(boxes.at(1));
    await tester.enterText(boxes.at(1), '45');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(v, TimeOfDayMin.hm(23, 45));

    // 滚轮在小时上往上滚一格：23 → 00（循环）
    final center = tester.getCenter(boxes.at(0));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(center));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -20)));
    await tester.pump();
    expect(v, TimeOfDayMin.hm(0, 45));

    // 滚轮在分钟上往下滚一格：-5
    await tester.sendEventToBinding(pointer.hover(tester.getCenter(boxes.at(1))));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 20)));
    await tester.pump();
    expect(v, TimeOfDayMin.hm(0, 40));
  });
}
