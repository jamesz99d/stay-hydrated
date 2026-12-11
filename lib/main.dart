import 'dart:io';

import 'desktop/desktop_app.dart';
import 'mobile/mobile_app.dart';

Future<void> main() async {
  if (Platform.isWindows) {
    await runDesktop();
  } else {
    await runMobile();
  }
}
