import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';

/// 安卓端设置界面（Material 风格）。
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.initial,
    required this.onSave,
    this.extra = const [],
  });

  final Settings initial;
  final Future<void> Function(Settings) onSave;
  final List<Widget> extra;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late Settings s = widget.initial.copy();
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
          {required int min,
          required int max,
          int step = 5,
          String unit = '分钟',
          String? hint}) =>
      ListTile(
        title: Text(label),
        subtitle: hint == null ? null : Text(hint),
        trailing: NumberField(
          value: v,
          min: min,
          max: max,
          step: step,
          unit: unit,
          onChanged: (x) => _set(() => set(x)),
        ),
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
    _set(() => s.supplements = [
          ...s.supplements,
          Supplement(name.text.trim(), t)
        ]..sort((a, b) => a.time.minutes.compareTo(b.time.minutes)));
  }

  @override
  Widget build(BuildContext context) {
    final header = Theme.of(context)
        .textTheme
        .titleSmall
        ?.copyWith(color: Theme.of(context).colorScheme.primary);
    Widget h(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(t, style: header));

    return Scaffold(
      body: ListView(children: [
        SwitchListTile(
          title: const Text('提醒总开关'),
          subtitle: Text(s.enabled
              ? '从 ${s.anchor} 起按间隔提醒；${s.bedtimeTarget}–${s.morningReportTime} 夜间不打扰'
              : '已关闭，不会有任何提醒'),
          value: s.enabled,
          onChanged: (v) => _set(() {
            s.enabled = v;
            if (v) {
              // 打开的那一刻开始计时。
              final now = DateTime.now();
              s.anchor = TimeOfDayMin.hm(now.hour, now.minute);
            }
          }),
        ),
        h('喝水和走动'),
        _number('喝水间隔', s.waterIntervalMin, (v) => s.waterIntervalMin = v,
            min: 5, max: 600),
        _number('走动提醒间隔', s.walkIntervalMin, (v) => s.walkIntervalMin = v,
            min: 5, max: 600),
        _number('连续跳过几次后不可跳过', s.forceAfterSkips,
            (v) => s.forceAfterSkips = v,
            min: 1, max: 10, step: 1, unit: '次'),
        h('保健品'),
        for (final (i, sup) in s.supplements.indexed)
          ListTile(
            leading: const Icon(Icons.medication_outlined),
            title: Text(sup.name),
            subtitle: Text('每天 ${sup.time}'),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () =>
                  _set(() => s.supplements = [...s.supplements]..removeAt(i)),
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
            hint: '最后熄屏早于这个时间算早睡；之后到早上不再提醒'),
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

/// 可以直接输入数字、也能点 +/- 的分钟数输入框。
class NumberField extends StatefulWidget {
  const NumberField({
    super.key,
    required this.value,
    required this.onChanged,
    required this.min,
    required this.max,
    this.step = 5,
    this.unit = '分钟',
  });

  final int value;
  final ValueChanged<int> onChanged;
  final int min, max, step;
  final String unit;

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  late final _c = TextEditingController(text: '${widget.value}');
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(NumberField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _c.text != '${widget.value}') {
      _c.text = '${widget.value}';
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final v = (int.tryParse(_c.text) ?? widget.value)
        .clamp(widget.min, widget.max);
    _c.text = '$v';
    if (v != widget.value) widget.onChanged(v);
  }

  void _bump(int d) {
    final v = (widget.value + d).clamp(widget.min, widget.max);
    _c.text = '$v';
    widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
          icon: const Icon(Icons.remove),
          onPressed: widget.value > widget.min ? () => _bump(-widget.step) : null),
      SizedBox(
        width: 56,
        child: TextField(
          controller: _c,
          focusNode: _focus,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(isDense: true),
          onSubmitted: (_) => _commit(),
        ),
      ),
      Text(widget.unit),
      IconButton(
          icon: const Icon(Icons.add),
          onPressed: widget.value < widget.max ? () => _bump(widget.step) : null),
    ]);
  }
}
