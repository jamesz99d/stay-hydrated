import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import '../core/skip_tracker.dart';
import '../core/sleep_report.dart';
import '../ui/report_view.dart';
import '../ui/settings_page.dart';
import '../ui/theme.dart';
import 'mobile_scheduler.dart';
import 'usage_channel.dart';

Future<void> runMobile() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 点「作息报告」通知会直接打开 App，首页就是作息页。
  await MobileScheduler.init();
  final settings = await Settings.load();
  // 每次打开都按当前设置重排一遍，确保系统里的定时没丢。
  await MobileScheduler.scheduleAll(settings);
  runApp(MobileApp(settings: settings));
}

class MobileApp extends StatelessWidget {
  const MobileApp({super.key, required this.settings});
  final Settings settings;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: '生活小助手',
        debugShowCheckedModeBanner: false,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        home: MobileHome(settings: settings),
      );
}

class MobileHome extends StatefulWidget {
  const MobileHome({super.key, required this.settings});
  final Settings settings;

  @override
  State<MobileHome> createState() => _MobileHomeState();
}

class _MobileHomeState extends State<MobileHome> with WidgetsBindingObserver {
  late Settings settings = widget.settings;
  int tab = 0;
  List<SleepNight> nights = [];
  bool usageGranted = true;
  SkipTracker? skips;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    MobileScheduler.requestPermissions();
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _refresh();
  }

  /// 从系统亮屏记录推算最近几晚的作息并保存。
  Future<void> _refresh() async {
    usageGranted = await UsageChannel.hasPermission();
    if (usageGranted) {
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 8));
      final spans = await UsageChannel.screenOnSpans(start, now);
      for (var d = 0; d < 7; d++) {
        final day = DateTime(now.year, now.month, now.day - d);
        // 今天早上的结果要等起床后（有了起床后的亮屏）才能算。
        final n = detectSleep(spans, day);
        if (n != null && n.wakeAt.isBefore(now)) await SleepStore.saveNight(n);
      }
    }
    nights = await SleepStore.loadNights();
    skips = await SkipTracker.load(settings.forceAfterSkips);
    if (mounted) setState(() {});
  }

  Future<void> _save(Settings s) async {
    await s.save();
    await MobileScheduler.scheduleAll(s);
    setState(() => settings = s);
  }

  @override
  Widget build(BuildContext context) {
    final report = SleepReport(nights, settings.bedtimeTarget);
    final notice = usageGranted
        ? null
        : Card(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: ListTile(
              title: const Text('需要「使用情况访问权限」'),
              subtitle: const Text(
                  '用来读取手机每晚最后熄屏、早上第一次亮屏的时间，推算你几点睡。数据只保存在手机里。'),
              trailing: FilledButton(
                  onPressed: UsageChannel.openSettings,
                  child: const Text('去打开')),
            ),
          );
    final pages = [
      ReportView(report: report, notice: notice),
      SettingsPage(
        initial: settings,
        onSave: _save,
        extra: [
          const Divider(),
          ListTile(
            title: const Text('当前状态'),
            subtitle: Text(
                '连续跳过：喝水 ${skips?.skips(HabitKind.water) ?? 0} 次，走动 ${skips?.skips(HabitKind.walk) ?? 0} 次'),
          ),
          ListTile(
            title: const Text('发一条测试通知'),
            trailing: const Icon(Icons.notifications_active_outlined),
            onTap: () => MobileScheduler.plugin.show(
              id: 9999,
              title: '💧 测试',
              body: '能看到这条，说明通知正常',
              notificationDetails: const NotificationDetails(
                android: AndroidNotificationDetails('test', '测试'),
              ),
            ),
          ),
          const ListTile(
            subtitle: Text('如果提醒不准时：在系统设置里把本应用的电池优化设为「不限制」，并允许「闹钟和提醒」。'),
          ),
        ],
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('生活小助手')),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.bedtime_outlined), label: '作息'),
          NavigationDestination(icon: Icon(Icons.tune), label: '设置'),
        ],
      ),
    );
  }
}
