import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// 距离最后一次键盘/鼠标输入过了多久（Windows 系统级，不止本程序）。
Duration windowsIdleTime() {
  final info = calloc<LASTINPUTINFO>();
  try {
    info.ref.cbSize = sizeOf<LASTINPUTINFO>();
    if (!GetLastInputInfo(info)) return Duration.zero;
    // 两个都是 32 位毫秒计数，按无符号相减处理回绕（约 49.7 天一圈）。
    final ms = (GetTickCount() - info.ref.dwTime) & 0xFFFFFFFF;
    return Duration(milliseconds: ms);
  } finally {
    calloc.free(info);
  }
}
