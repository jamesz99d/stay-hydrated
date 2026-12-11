import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';

/// 两端共用的设置界面。[extra] 放平台专属的设置项。
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.initial,
    required this.onSave,
    this.isDesktop = false,
    this.extra = const [],
  });

  final Settings initial;
  final Future<void> Function(Settings) onSave;
  final bool isDesktop;
  final List<Widget> extra;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late Settings s = Settings.fromJson(widget.initial.toJson());
  bool _dirty = false;

  void _set(VoidCallback f) => setState(() {
        f();
        _dirty = true;
      });

  Future<TimeOfDayMin?> _pick(TimeOfDayMin t) async {
    final r = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: t.hour, minute: t.minute),
    );
    return r == null ? null : TimeOfDayMin.hm(r.hour, r.minute);
  }

  Widget _time(String label, TimeOfDayMin v, void Function(TimeOfDayMin) set,
          {String? hint}) =>
      ListTile(
        title: Text(label),
        subtitle: hint == null ? null : Text(hint),
        trailing: Text(v.toString(),
            style: Theme.of(context).textTheme.titleMedium),
        onTap: () async {
          final t = await _pick(v);
          if (t != null) _set(() => set(t));
        },
      );

  Widget _number(String label, int v, void Function(int) set,
          {required int min, required int max, int step = 5, String unit = '分钟', String? hint}) =>
      ListTile(
        title: Text(label),
        subtitle: hint == null ? null : Text(hint),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            icon: const Icon(Icons.remove),
            onPressed: v - step >= min ? () => _set(() => set(v - step)) : null,
          ),
          SizedBox(
              width: 64, child: Text('$v $unit', textAlign: TextAlign.center)),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: v + step <= max ? () => _set(() => set(v + step)) : null,
          ),
        ]),
      );

  Future<void> _addSupplement() async {
    final name = TextEditingController(text: '保健品');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('添加保健品'),
        content: TextField(
            controller: name,
            autofocus: true,
            decoration: const InputDecoration(labelText: '名字，比如 维生素D')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('选时间')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    final t = await _pick(TimeOfDayMin.hm(9, 0));
    if (t == null) return;
    _set(() => s.supplements = [...s.supplements, Supplement(name.text.trim(), t)]
      ..sort((a, b) => a.time.minutes.compareTo(b.time.minutes)));
  }

  @override
  Widget build(BuildContext context) {
    final header = Theme.of(context).textTheme.titleSmall?.copyWith(
        color: Theme.of(context).colorScheme.primary);
    Widget h(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(t, style: header));

    return Scaffold(
      body: ListView(children: [
        SwitchListTile(
          title: const Text('暂停所有提醒'),
          value: s.paused,
          onChanged: (v) => _set(() => s.paused = v),
        ),
        h('喝水和走动'),
        _number('喝水间隔', s.waterIntervalMin, (v) => s.waterIntervalMin = v,
            min: 15, max: 180,
            hint: widget.isDesktop ? '只在你在电脑前时计时' : null),
        _number(widget.isDesktop ? '连续坐多久提醒走动' : '走动提醒间隔',
            s.walkIntervalMin, (v) => s.walkIntervalMin = v,
            min: 15, max: 180),
        _time('每天开始提醒', s.activeStart, (v) => s.activeStart = v),
        _time('每天结束提醒', s.activeEnd, (v) => s.activeEnd = v),
        _number('连续跳过几次后不可跳过', s.forceAfterSkips,
            (v) => s.forceAfterSkips = v,
            min: 1, max: 10, step: 1, unit: '次'),
        if (widget.isDesktop) ...[
          _number('键鼠多久不动算离开', s.idleAwayMin, (v) => s.idleAwayMin = v,
              min: 2, max: 30, step: 1,
              hint: '离开后久坐计时清零，喝水计时暂停'),
          _number('强制走动至少多久', s.forcedWalkSeconds,
              (v) => s.forcedWalkSeconds = v,
              min: 30, max: 600, step: 30, unit: '秒',
              hint: '不可跳过时，按钮要等这么久才能点'),
        ],
        h('保健品'),
        for (final (i, sup) in s.supplements.indexed)
          ListTile(
            leading: const Icon(Icons.medication_outlined),
            title: Text(sup.name),
            subtitle: Text('每天 ${sup.time}'),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _set(() =>
                  s.supplements = [...s.supplements]..removeAt(i)),
            ),
            onTap: () async {
              final t = await _pick(sup.time);
              if (t != null) {
                _set(() => s.supplements = [...s.supplements]
                  ..[i] = Supplement(sup.name, t));
              }
            },
          ),
        ListTile(
          leading: const Icon(Icons.add),
          title: const Text('添加一种'),
          onTap: _addSupplement,
        ),
        h('早睡'),
        _time('早睡目标', s.bedtimeTarget, (v) => s.bedtimeTarget = v,
            hint: '在这之前睡算早睡，计入连续天数'),
        if (!widget.isDesktop)
          _time('早上推送作息报告', s.morningReportTime,
              (v) => s.morningReportTime = v),
        ...widget.extra,
        const SizedBox(height: 96),
      ]),
      floatingActionButton: _dirty
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.check),
              label: const Text('保存'),
              onPressed: () async {
                await widget.onSave(s);
                if (!context.mounted) return;
                setState(() => _dirty = false);
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('已保存')));
              },
            )
          : null,
    );
  }
}
