import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../core/settings.dart';

/// 可以键盘直接输入、也能用鼠标滚轮或 ↑↓ 键调整的「时:分」输入框。
/// 滚轮：小时每格 1，分钟每格 5；↑↓ 键每次 1。
class TimeBox extends StatelessWidget {
  const TimeBox({super.key, required this.value, required this.onChanged});
  final TimeOfDayMin value;
  final ValueChanged<TimeOfDayMin> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      _Part(
        value: value.hour,
        max: 23,
        wheelStep: 1,
        onChanged: (h) => onChanged(TimeOfDayMin.hm(h, value.minute)),
        semantic: '小时',
      ),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 4),
        child: Text(':'),
      ),
      _Part(
        value: value.minute,
        max: 59,
        wheelStep: 5,
        onChanged: (m) => onChanged(TimeOfDayMin.hm(value.hour, m)),
        semantic: '分钟',
      ),
    ]);
  }
}

class _Part extends StatefulWidget {
  const _Part({
    required this.value,
    required this.max,
    required this.wheelStep,
    required this.onChanged,
    required this.semantic,
  });
  final int value, max, wheelStep;
  final ValueChanged<int> onChanged;
  final String semantic;

  @override
  State<_Part> createState() => _PartState();
}

class _PartState extends State<_Part> {
  late final _c = TextEditingController(text: _fmt(widget.value));
  final _focus = FocusNode();

  static String _fmt(int v) => v.toString().padLeft(2, '0');

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) {
        _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length);
      } else {
        _commit();
      }
    });
  }

  @override
  void didUpdateWidget(_Part old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus) _c.text = _fmt(widget.value);
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final v = int.tryParse(_c.text);
    if (v == null || v < 0 || v > widget.max) {
      _c.text = _fmt(widget.value);
      return;
    }
    _c.text = _fmt(v);
    if (v != widget.value) widget.onChanged(v);
  }

  void _bump(int d) {
    final n = widget.max + 1;
    final v = ((widget.value + d) % n + n) % n; // 循环：59 → 00
    _c.text = _fmt(v);
    widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: (e) {
        if (e is PointerScrollEvent) {
          // 抢下这次滚动，别让外面的列表跟着滚。
          GestureBinding.instance.pointerSignalResolver.register(e, (_) {
            _bump(e.scrollDelta.dy < 0 ? widget.wheelStep : -widget.wheelStep);
          });
        }
      },
      child: Focus(
        onKeyEvent: (node, e) {
          if (e is KeyUpEvent) return KeyEventResult.ignored;
          if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
            _bump(1);
            return KeyEventResult.handled;
          }
          if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
            _bump(-1);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: SizedBox(
          width: 44,
          child: TextBox(
            controller: _c,
            focusNode: _focus,
            textAlign: TextAlign.center,
            maxLength: 2,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (_) => _commit(),
          ),
        ),
      ),
    );
  }
}

/// 分钟数：可直接输入，两侧带 +/- 按钮，也支持滚轮。
class MinutesBox extends StatelessWidget {
  const MinutesBox({
    super.key,
    required this.value,
    required this.onChanged,
    required this.min,
    required this.max,
    this.step = 5,
    this.unit = '分钟',
  });
  final int value, min, max, step;
  final ValueChanged<int> onChanged;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: 118,
        child: NumberBox<int>(
          value: value,
          min: min,
          max: max,
          smallChange: step,
          largeChange: step * 2,
          mode: SpinButtonPlacementMode.inline,
          clearButton: false,
          onChanged: (v) {
            if (v != null) onChanged(v.clamp(min, max));
          },
        ),
      ),
      const SizedBox(width: 6),
      SizedBox(width: 28, child: Text(unit)),
    ]);
  }
}

/// 一行设置：左边标题和说明，右边控件。
class SettingRow extends StatelessWidget {
  const SettingRow(
      {super.key, required this.title, this.hint, required this.trailing});
  final String title;
  final String? hint;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final t = FluentTheme.of(context).typography;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: t.body),
            if (hint != null)
              Text(hint!,
                  style: t.caption?.copyWith(
                      color: FluentTheme.of(context).resources.textFillColorSecondary)),
          ]),
        ),
        const SizedBox(width: 8),
        trailing,
      ]),
    );
  }
}

/// 分组卡片，类似 Windows 11 设置里的一块。
class Section extends StatelessWidget {
  const Section({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(title, style: theme.typography.bodyStrong),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: theme.resources.cardBackgroundFillColorDefault,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: theme.resources.cardStrokeColorDefault),
          ),
          child: Column(children: children),
        ),
      ]),
    );
  }
}
