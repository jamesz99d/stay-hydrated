import 'dart:io';

import 'desktop/desktop_app.dart';
import 'mobile/mobile_app.dart';

Future<void> main(List<String> args) async {
  if (Platform.isWindows) {
    await runDesktop(args);
  } else {
    await runMobile();
  }
}
