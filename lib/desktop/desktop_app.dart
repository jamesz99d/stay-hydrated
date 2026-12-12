import 'dart:async';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart' as acrylic;
import 'package:window_manager/legacy.dart';

import '../core/settings.dart';
import '../core/skip_tracker.dart';
import '../core/sleep_report.dart';
import 'desktop_controller.dart';
import 'tray.dart';
import 'widgets.dart';

int get _winBuild {
  final m = RegExp(r'Build (\d+)').firstMatch(Platform.operatingSystemVersion);
  return int.tryParse(m?.group(1) ?? '') ?? 0;
}

Future<void> runDesktop(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();
  await acrylic.Window.initialize();
  await windowManager.setAsFrameless();
  await windowManager.setResizable(false);
  await windowManager.setSkipTaskbar(true);

  final c = await DesktopController.create();
  AppTray(c).init();
  runApp(DesktopApp(c: c));
  await c.start();
  // 首次手动打开（不是开机自启）时，把面板弹出来让人知道它在哪。
  if (!args.contains('--autostart')) {
    unawaited(c.togglePanel());
  }
}

class DesktopApp extends StatefulWidget {
  const DesktopApp({super.key, required this.c});
  final DesktopController c;

  @override
  State<DesktopApp> createState() => _DesktopAppState();
}

class _DesktopAppState extends State<DesktopApp> with WidgetsBindingObserver {
  Brightness _brightness =
      WidgetsBinding.instance.platformDispatcher.platformBrightness;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _applyEffect();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    setState(() => _brightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness);
    _applyEffect();
  }

  Future<void> _applyEffect() async {
    // 像 EarTrumpet 的弹出面板：新版 Win11 用系统亚克力（半透明磨砂），
    // 早期 Win11 用 Mica，Win10 用带底色的亚克力。
    final b = _winBuild;
    final dark = _brightness == Brightness.dark;
    await acrylic.Window.setEffect(
      effect: b >= 22523 || b < 22000
          ? acrylic.WindowEffect.acrylic
          : acrylic.WindowEffect.mica,
      color: b >= 22000
          ? const Color(0x00000000)
          : (dark ? const Color(0xCC202020) : const Color(0xCCF3F3F3)),
      dark: dark,
    );
  }

  FluentThemeData _theme(Brightness b) => FluentThemeData(
        brightness: b,
        fontFamily: 'MiSans',
        accentColor: Colors.blue,
        visualDensity: VisualDensity.standard,
        scaffoldBackgroundColor: Colors.transparent,
        micaBackgroundColor: Colors.transparent,
      );

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return FluentApp(
      title: '生活小助手',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final r = c.current;
          return switch (c.mode) {
            PanelMode.reminder when r != null =>
              ReminderCard(key: ObjectKey(r), c: c, r: r),
            PanelMode.fullscreenReminder when r != null =>
              BigWalkView(key: ObjectKey(r), c: c, r: r),
            _ => SettingsPanel(c: c),
          };
        },
      ),
    );
  }
}

// ======================================================================
// 托盘弹出面板

class SettingsPanel extends StatefulWidget {
  const SettingsPanel({super.key, required this.c});
  final DesktopController c;

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  final _newName = TextEditingController();
  TimeOfDayMin _newTime = TimeOfDayMin.hm(9, 0);
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    // 状态行（已坐多久）每半分钟刷新一次。
    _refresh = Timer.periodic(
        const Duration(seconds: 30), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _newName.dispose();
    super.dispose();
  }

  DesktopController get c => widget.c;
  Settings get s => c.settings;

  String _status() {
    if (!s.enabled) return '总开关已关闭，不会有任何提醒';
    final until = c.pausedUntil;
    if (until != null && DateTime.now().isBefore(until)) {
      return '已暂停到 ${TimeOfDayMin.hm(until.hour, until.minute)}';
    }
    if (c.pausedForFullscreen) return '全屏中，提醒已暂停';
    return '已连续坐 ${c.engine.sitting.inMinutes} 分钟 · '
        '距上次喝水 ${c.engine.sinceWater.inMinutes} 分钟';
  }

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final t = theme.typography;
    final secondary = theme.resources.textFillColorSecondary;
    final until = c.pausedUntil;
    final paused = until != null && DateTime.now().isBefore(until);

    return ScaffoldPage(
      padding: EdgeInsets.zero,
      content: Column(children: [
        // 标题栏：图标 + 名字 + 总开关
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 4),
          child: Row(children: [
            const Text('💧', style: TextStyle(fontSize: 20)),
            const SizedBox(width: 8),
            Expanded(child: Text('生活小助手', style: t.subtitle)),
            ToggleSwitch(
              checked: s.enabled,
              onChanged: (v) => c.updateSettings((s) => s.enabled = v),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(_status(), style: t.caption?.copyWith(color: secondary)),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            children: [
              Section(title: '喝水和走动', children: [
                SettingRow(
                  title: '喝水间隔',
                  hint: '离开电脑时暂停计时',
                  trailing: MinutesBox(
                    value: s.waterIntervalMin,
                    min: 5,
                    max: 600,
                    onChanged: (v) => c.updateSettings((s) => s.waterIntervalMin = v),
                  ),
                ),
                SettingRow(
                  title: '连续坐多久提醒走动',
                  trailing: MinutesBox(
                    value: s.walkIntervalMin,
                    min: 5,
                    max: 600,
                    onChanged: (v) => c.updateSettings((s) => s.walkIntervalMin = v),
                  ),
                ),
                SettingRow(
                  title: '键鼠多久不动算离开',
                  hint: '离开后久坐计时清零',
                  trailing: MinutesBox(
                    value: s.idleAwayMin,
                    min: 1,
                    max: 60,
                    step: 1,
                    onChanged: (v) => c.updateSettings((s) => s.idleAwayMin = v),
                  ),
                ),
                SettingRow(
                  title: '连续跳过几次后不可跳过',
                  hint: '现在：喝水 ${c.skips.skips(HabitKind.water)} 次，走动 ${c.skips.skips(HabitKind.walk)} 次',
                  trailing: MinutesBox(
                    value: s.forceAfterSkips,
                    min: 1,
                    max: 10,
                    step: 1,
                    unit: '次',
                    onChanged: (v) => c.updateSettings((s) => s.forceAfterSkips = v),
                  ),
                ),
                SettingRow(
                  title: '不可跳过的走动至少',
                  hint: '按钮要等这么久才能点',
                  trailing: MinutesBox(
                    value: s.forcedWalkSeconds,
                    min: 10,
                    max: 600,
                    step: 10,
                    unit: '秒',
                    onChanged: (v) => c.updateSettings((s) => s.forcedWalkSeconds = v),
                  ),
                ),
              ]),
              Section(title: '保健品', children: [
                for (final (i, sup) in s.supplements.indexed)
                  SettingRow(
                    title: sup.name,
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      TimeBox(
                        value: sup.time,
                        onChanged: (v) => c.updateSettings((s) => s.supplements =
                            [...s.supplements]..[i] = Supplement(sup.name, v)),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        icon: const Icon(FluentIcons.delete),
                        onPressed: () => c.updateSettings((s) =>
                            s.supplements = [...s.supplements]..removeAt(i)),
                      ),
                    ]),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    Expanded(
                      child: TextBox(
                        controller: _newName,
                        placeholder: '添加一种，比如 鱼油',
                      ),
                    ),
                    const SizedBox(width: 6),
                    TimeBox(
                        value: _newTime,
                        onChanged: (v) => setState(() => _newTime = v)),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: const Icon(FluentIcons.add),
                      onPressed: () {
                        final name = _newName.text.trim();
                        if (name.isEmpty) return;
                        c.updateSettings((s) => s.supplements = [
                              ...s.supplements,
                              Supplement(name, _newTime)
                            ]..sort((a, b) => a.time.minutes.compareTo(b.time.minutes)));
                        _newName.clear();
                      },
                    ),
                  ]),
                ),
              ]),
              Section(title: '全屏时（游戏、看视频）', children: [
                SettingRow(
                  title: '进入全屏时',
                  hint: '提示都在右下角，不会把游戏切出去',
                  trailing: ComboBox<FullscreenMode>(
                    value: s.fullscreenMode,
                    items: [
                      for (final m in FullscreenMode.values)
                        ComboBoxItem(value: m, child: Text(m.label)),
                    ],
                    onChanged: (m) {
                      if (m != null) c.updateSettings((s) => s.fullscreenMode = m);
                    },
                  ),
                ),
              ]),
              Section(title: '早睡', children: [
                _ReportCard(report: c.sleepReport),
                SettingRow(
                  title: '在这段时间内关机算早睡',
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    TimeBox(
                        value: s.shutdownStart,
                        onChanged: (v) => c.updateSettings((s) => s.shutdownStart = v)),
                    const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Text('–')),
                    TimeBox(
                        value: s.shutdownEnd,
                        onChanged: (v) => c.updateSettings((s) => s.shutdownEnd = v)),
                  ]),
                ),
                SettingRow(
                  title: '到下次开机至少隔',
                  hint: '关机后很快又开机不算',
                  trailing: _HoursBox(
                    minutes: s.minSleepMinutes,
                    onChanged: (v) => c.updateSettings((s) => s.minSleepMinutes = v),
                  ),
                ),
              ]),
              Section(title: '系统', children: [
                SettingRow(
                  title: '开机自动启动',
                  hint: '启动后只在托盘里，不弹窗口',
                  trailing: ToggleSwitch(
                    checked: c.autostartEnabled,
                    onChanged: c.setLaunchAtStartup,
                  ),
                ),
              ]),
            ],
          ),
        ),
        // 底部操作栏
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Row(children: [
            Button(
              onPressed: paused
                  ? c.resume
                  : () => c.pauseFor(const Duration(hours: 1)),
              child: Text(paused ? '恢复提醒' : '暂停 1 小时'),
            ),
            const Spacer(),
            // 退出程序只放在托盘右键菜单里，这里只是保存并收起面板。
            FilledButton(onPressed: c.saveAndClose, child: const Text('保存')),
          ]),
        ),
      ]),
    );
  }
}

/// 小时数（可带一位小数，比如 7.5），内部存分钟。
class _HoursBox extends StatelessWidget {
  const _HoursBox({required this.minutes, required this.onChanged});
  final int minutes;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: 118,
        child: NumberBox<double>(
          value: minutes / 60,
          min: 1,
          max: 14,
          smallChange: 0.5,
          precision: 1,
          mode: SpinButtonPlacementMode.inline,
          clearButton: false,
          onChanged: (v) {
            if (v != null) onChanged((v * 60).round().clamp(60, 14 * 60));
          },
        ),
      ),
      const SizedBox(width: 6),
      const SizedBox(width: 28, child: Text('小时')),
    ]);
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.report});
  final SleepReport report;

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final t = theme.typography;
    String hm(DateTime d) =>
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${report.streak}', style: t.title),
          const SizedBox(width: 6),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('天连续早睡', style: t.body),
          ),
        ]),
        const SizedBox(height: 4),
        Text(report.headline(), style: t.caption),
        Text(report.detail(),
            style: t.caption?.copyWith(color: theme.resources.textFillColorSecondary)),
        if (report.nights.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final n in report.nights.take(7).toList().reversed)
              Tooltip(
                message:
                    '${n.wakeDate.month}月${n.wakeDate.day}日：${hm(n.sleepAt)} 关机 → ${hm(n.wakeAt)} 开机',
                child: Container(
                  width: 34,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    color: n.isEarly(report.target)
                        ? theme.accentColor.withValues(alpha: 0.85)
                        : theme.resources.subtleFillColorSecondary,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text('${n.wakeDate.day}',
                      textAlign: TextAlign.center,
                      style: t.caption?.copyWith(
                          color: n.isEarly(report.target) ? Colors.white : null)),
                ),
              ),
          ]),
        ],
      ]),
    );
  }
}

// ======================================================================
// 右下角提醒浮窗（不抢焦点）

class ReminderCard extends StatefulWidget {
  const ReminderCard({super.key, required this.c, required this.r});
  final DesktopController c;
  final ActiveReminder r;

  @override
  State<ReminderCard> createState() => _ReminderCardState();
}

class _ReminderCardState extends State<ReminderCard> {
  Timer? _countdown;
  int _left = 0;

  @override
  void initState() {
    super.initState();
    // 不可跳过的走动（全屏游戏里只能用小浮窗时）也要等一会儿。
    if (widget.r.forced && widget.r.type == ReminderType.walk) {
      _left = widget.c.settings.forcedWalkSeconds;
      _countdown = Timer.periodic(const Duration(seconds: 1), (t) {
        setState(() => _left--);
        if (_left <= 0) t.cancel();
      });
    }
  }

  @override
  void dispose() {
    _countdown?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    final c = widget.c;
    final theme = FluentTheme.of(context);
    final t = theme.typography;
    final limit = c.settings.forceAfterSkips;

    final (emoji, title, body) = reminderText(r, c.settings);
    final List<Widget> actions;
    switch (r.type) {
      case ReminderType.fullscreenAsk:
        actions = [
          FilledButton(
              onPressed: () => c.answerFullscreen(pause: true),
              child: const Text('暂停提醒')),
          Button(
              onPressed: () => c.answerFullscreen(pause: false),
              child: const Text('继续提醒')),
        ];
      case ReminderType.fullscreenNote:
        actions = [Button(onPressed: c.complete, child: const Text('好'))];
      case ReminderType.morningReport:
        actions = [FilledButton(onPressed: c.complete, child: const Text('知道了'))];
      case ReminderType.supplement:
        actions = [
          FilledButton(onPressed: c.complete, child: const Text('吃了')),
          Button(onPressed: c.skip, child: const Text('10 分钟后')),
        ];
      case ReminderType.water || ReminderType.walk:
        final done = r.type == ReminderType.water ? '喝了' : '走回来了';
        actions = [
          FilledButton(
            onPressed: _left > 0 ? null : c.complete,
            child: Text(_left > 0 ? '$done（$_left）' : done),
          ),
          if (!r.forced)
            Button(
                onPressed: c.skip,
                child: Text('跳过 ${r.skips}/$limit')),
        ];
    }

    return ScaffoldPage(
      padding: EdgeInsets.zero,
      content: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(emoji, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: t.subtitle)),
            Text('生活小助手',
                style: t.caption?.copyWith(color: theme.resources.textFillColorTertiary)),
          ]),
          const SizedBox(height: 10),
          Expanded(
            child: SingleChildScrollView(child: Text(body, style: t.body)),
          ),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            for (final (i, a) in actions.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              a,
            ],
          ]),
        ]),
      ),
    );
  }
}

(String, String, String) reminderText(ActiveReminder r, Settings s) {
  final limit = s.forceAfterSkips;
  return switch (r.type) {
    ReminderType.water => (
        '💧',
        r.forced ? '这次不能跳过了' : '该喝水啦',
        r.forced ? '已经连续跳过 $limit 次，喝完再继续吧。' : '起身倒一杯，慢慢喝几口。'
      ),
    ReminderType.walk => (
        '🚶',
        r.forced ? '这次不能跳过了' : '起来走走',
        r.forced
            ? '已经连续跳过 $limit 次。站起来活动一下，顺便喝口水，回来再点按钮。'
            : '已经坐了 ${s.walkIntervalMin} 分钟，站起来伸个懒腰、走两步，顺便喝口水。'
      ),
    ReminderType.supplement => (
        '💊',
        '吃${r.supplement!.name}',
        '${r.supplement!.time} 的${r.supplement!.name}，记得吃。'
      ),
    ReminderType.morningReport => (
        '🌙',
        '早上好',
        '${r.report!.headline()}\n${r.report!.detail()}'
      ),
    ReminderType.fullscreenAsk => (
        '🎮',
        '要暂停提醒吗？',
        '检测到全屏。开始前先喝口水 💧\n暂停的话，退出全屏后自动恢复。'
      ),
    ReminderType.fullscreenNote => ('🎮', '开始前先喝口水', r.note ?? ''),
  };
}

// ======================================================================
// 不可跳过的走动：铺满屏幕（只在没有全屏程序时这样做）

class BigWalkView extends StatefulWidget {
  const BigWalkView({super.key, required this.c, required this.r});
  final DesktopController c;
  final ActiveReminder r;

  @override
  State<BigWalkView> createState() => _BigWalkViewState();
}

class _BigWalkViewState extends State<BigWalkView> {
  Timer? _t;
  late int _left = widget.c.settings.forcedWalkSeconds;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => _left--);
      if (_left <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final (emoji, title, body) = reminderText(widget.r, widget.c.settings);
    return Container(
      color: theme.brightness == Brightness.dark
          ? const Color(0xF0101418)
          : const Color(0xF0F3F6FA),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(emoji, style: const TextStyle(fontSize: 96)),
          const SizedBox(height: 12),
          Text(title, style: theme.typography.display),
          const SizedBox(height: 12),
          SizedBox(
            width: 480,
            child: Text(body,
                textAlign: TextAlign.center, style: theme.typography.bodyLarge),
          ),
          const SizedBox(height: 32),
          FilledButton(
            onPressed: _left > 0 ? null : widget.c.complete,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
              child: Text(_left > 0 ? '走回来了（$_left 秒）' : '走回来了'),
            ),
          ),
        ]),
      ),
    );
  }
}
