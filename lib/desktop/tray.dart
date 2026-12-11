import 'package:tray_manager/tray_manager.dart' as tray;

import 'desktop_controller.dart';

/// 系统托盘图标：左键打开设置，右键菜单。
class AppTray {
  AppTray(this.c);
  final DesktopController c;
  tray.TrayIcon? _icon;
  tray.MenuItem? _pauseItem;

  void init() {
    final icon = tray.TrayIcon.create();
    if (icon == null) return;
    _icon = icon;
    icon.icon = tray.ImageAsset.fromAsset('assets/tray.ico');
    icon.setTooltip('生活小助手');

    final menu = tray.Menu.create()!;
    tray.MenuItem item(String label, void Function() onTap) {
      final m = tray.MenuItem.createWithLabelAndType(
          label, tray.MenuItemType.normal)!;
      m.addListener((e) {
        if (e is tray.MenuItemClickedEvent) onTap();
      });
      menu.addItem(m);
      return m;
    }

    item('打开设置 / 作息报告', c.openSettings);
    _pauseItem = item('暂停 1 小时', () {
      if (c.pausedUntil != null && DateTime.now().isBefore(c.pausedUntil!)) {
        c.resume();
      } else {
        c.pauseFor(const Duration(hours: 1));
      }
    });
    menu.addSeparator();
    item('退出', c.quit);

    icon.setContextMenu(menu);
    icon.setContextMenuTrigger(tray.ContextMenuTrigger.rightClicked);
    icon.addListener((e) {
      if (e is tray.TrayIconClickedEvent) c.openSettings();
    });
    icon.setVisible(true);

    c.addListener(_refresh);
  }

  void _refresh() {
    final until = c.pausedUntil;
    final paused = until != null && DateTime.now().isBefore(until);
    _pauseItem?.label = paused ? '恢复提醒' : '暂停 1 小时';
    _icon?.setTooltip(paused
        ? '生活小助手（已暂停到 ${until.hour}:${until.minute.toString().padLeft(2, '0')}）'
        : '生活小助手');
  }
}
