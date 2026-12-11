import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'desktop_controller.dart';

/// 电脑端提醒窗口的内容。
class ReminderView extends StatefulWidget {
  const ReminderView({super.key, required this.c, required this.r});
  final DesktopController c;
  final ActiveReminder r;

  @override
  State<ReminderView> createState() => _ReminderViewState();
}

class _ReminderViewState extends State<ReminderView> {
  Timer? _countdown;
  int _left = 0;

  @override
  void initState() {
    super.initState();
    // 强制走动：至少等一会儿才能点「回来了」，真的起身走一走。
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
    final limit = c.settings.forceAfterSkips;
    final (emoji, title, body, doneLabel) = switch (r.type) {
      ReminderType.water => (
          '💧',
          '该喝水啦',
          r.forced ? '已经连续跳过 $limit 次了，这次喝完再继续吧。' : '起身倒一杯，慢慢喝几口。',
          '喝了'
        ),
      ReminderType.walk => (
          '🚶',
          '起来走走',
          r.forced
              ? '已经连续跳过 $limit 次了。站起来活动一下，顺便喝口水，回来再点按钮。'
              : '已经坐了 ${c.settings.walkIntervalMin} 分钟，站起来伸个懒腰、走两步，顺便喝口水。',
          '我走回来了'
        ),
      ReminderType.supplement => (
          '💊',
          '吃${r.supplement!.name}',
          '${r.supplement!.time} 的${r.supplement!.name}，记得吃。',
          '吃了'
        ),
      ReminderType.morningReport => (
          '🌙',
          '早上好',
          '${r.report!.headline()}\n${r.report!.detail()}',
          '知道了'
        ),
    };
    final skipLabel = switch (r.type) {
      ReminderType.supplement => '10 分钟后再提醒',
      ReminderType.morningReport => null,
      _ => r.forced ? null : '跳过（已连续跳过 ${r.skips}/$limit）',
    };
    final waiting = _left > 0;

    final big = r.forced && r.type == ReminderType.walk;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: big ? scheme.primaryContainer : null,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(emoji, style: TextStyle(fontSize: big ? 96 : 48)),
              const SizedBox(height: 8),
              Text(title,
                  style: big
                      ? Theme.of(context).textTheme.displaySmall
                      : Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 12),
              Text(body, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: waiting ? null : c.complete,
                child: Text(waiting ? '$doneLabel（$_left 秒）' : doneLabel),
              ),
              if (skipLabel != null) ...[
                const SizedBox(height: 8),
                TextButton(onPressed: c.skip, child: Text(skipLabel)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
