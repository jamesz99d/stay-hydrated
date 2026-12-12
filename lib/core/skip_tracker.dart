import 'package:shared_preferences/shared_preferences.dart';

/// 可被「连续跳过 N 次后强制」约束的提醒类型。
enum HabitKind {
  water('喝水'),
  walk('起来走走');

  const HabitKind(this.label);
  final String label;
}

/// 记录每类提醒连续跳过的次数。完成一次就清零；
/// 连续跳过达到上限后，下一次提醒不可跳过。
class SkipTracker {
  SkipTracker(this.limit, [Map<HabitKind, int>? counts])
      : _counts = {for (final k in HabitKind.values) k: counts?[k] ?? 0};

  final int limit;
  final Map<HabitKind, int> _counts;

  int skips(HabitKind k) => _counts[k]!;
  bool isForced(HabitKind k) => _counts[k]! >= limit;

  /// 返回是否允许跳过；不允许时计数不变。
  bool skip(HabitKind k) {
    if (isForced(k)) return false;
    _counts[k] = _counts[k]! + 1;
    return true;
  }

  void done(HabitKind k) => _counts[k] = 0;

  static String _key(HabitKind k) => 'skips_${k.name}';

  static Future<SkipTracker> load(int limit) async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return SkipTracker(limit, {
      for (final k in HabitKind.values) k: p.getInt(_key(k)) ?? 0,
    });
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    for (final k in HabitKind.values) {
      await p.setInt(_key(k), _counts[k]!);
    }
  }
}
