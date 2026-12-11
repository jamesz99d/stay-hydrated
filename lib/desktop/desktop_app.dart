import 'package:material_ui/material_ui.dart';
import 'package:window_manager/legacy.dart';

import '../ui/report_view.dart';
import '../ui/settings_page.dart';
import '../ui/theme.dart';
import 'desktop_controller.dart';
import 'reminder_view.dart';
import '../core/skip_tracker.dart';
import 'tray.dart';

Future<void> runDesktop() async {
  await windowManager.ensureInitialized();
  final c = await DesktopController.create();
  AppTray(c).init();
  await c.start();
  runApp(DesktopApp(c: c));
}

class DesktopApp extends StatelessWidget {
  const DesktopApp({super.key, required this.c});
  final DesktopController c;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '生活小助手',
      debugShowCheckedModeBanner: false,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      home: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final r = c.current;
          if (r != null) return ReminderView(key: ObjectKey(r), c: c, r: r);
          return _Home(c: c);
        },
      ),
    );
  }
}

class _Home extends StatelessWidget {
  const _Home({required this.c});
  final DesktopController c;

  @override
  Widget build(BuildContext context) {
    final until = c.pausedUntil;
    final paused = until != null && DateTime.now().isBefore(until);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('生活小助手'),
          bottom: const TabBar(tabs: [Tab(text: '设置'), Tab(text: '作息')]),
        ),
        body: TabBarView(children: [
          SettingsPage(
            initial: c.settings,
            onSave: c.saveSettings,
            isDesktop: true,
            extra: [
              const Divider(),
              SwitchListTile(
                title: const Text('开机自动启动'),
                subtitle: const Text('启动后只在右下角托盘里，不弹窗口'),
                value: c.autostartEnabled,
                onChanged: c.setLaunchAtStartup,
              ),
              ListTile(
                title: Text(paused
                    ? '已暂停到 ${until.hour}:${until.minute.toString().padLeft(2, '0')}'
                    : '临时暂停 1 小时'),
                subtitle: const Text('开会、打游戏时用；也可以在托盘图标右键菜单里操作'),
                trailing: paused
                    ? TextButton(onPressed: c.resume, child: const Text('恢复'))
                    : TextButton(
                        onPressed: () => c.pauseFor(const Duration(hours: 1)),
                        child: const Text('暂停')),
              ),
              ListTile(
                title: const Text('当前状态'),
                subtitle: Text(
                    '已连续坐 ${c.engine.sitting.inMinutes} 分钟 · 距上次喝水 ${c.engine.sinceWater.inMinutes} 分钟\n'
                    '连续跳过：喝水 ${c.skips.skips(HabitKind.water)} 次，走动 ${c.skips.skips(HabitKind.walk)} 次'),
              ),
              const ListTile(
                subtitle: Text('点窗口右上角 × 只是隐藏到托盘，提醒会继续工作。要彻底退出请用托盘菜单「退出」。'),
              ),
            ],
          ),
          ReportView(report: c.sleepReport),
        ]),
      ),
    );
  }
}
