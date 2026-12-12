import 'package:material_ui/material_ui.dart';

import '../core/sleep_report.dart';

/// 作息报告：昨晚几点睡、连续早睡天数、最近几晚。
class ReportView extends StatelessWidget {
  const ReportView({super.key, required this.report, this.notice});
  final SleepReport report;
  final Widget? notice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String hm(DateTime t) =>
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return ListView(padding: const EdgeInsets.all(16), children: [
      ?notice,
      Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('🌙 ${report.streak} 天', style: theme.textTheme.displaySmall),
            const Text('连续早睡'),
            const SizedBox(height: 12),
            Text(report.headline(), style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(report.detail()),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      for (final n in report.nights.take(14))
        ListTile(
          dense: true,
          leading: Icon(
            n.isEarly(report.target) ? Icons.check_circle : Icons.schedule,
            color: n.isEarly(report.target)
                ? theme.colorScheme.primary
                : theme.colorScheme.outline,
          ),
          title: Text('${n.wakeDate.month}月${n.wakeDate.day}日'),
          subtitle: Text('${hm(n.sleepAt)} 睡 → ${hm(n.wakeAt)} 起'),
          trailing: Text(
              '${n.length.inHours}h${(n.length.inMinutes % 60).toString().padLeft(2, '0')}'),
        ),
      const Padding(
        padding: EdgeInsets.all(8),
        child: Text('推算方法：取前一晚 18 点到当天 14 点之间最长的一段没在用设备的时间。'
            '半夜醒来看一眼不影响结果。'),
      ),
    ]);
  }
}
