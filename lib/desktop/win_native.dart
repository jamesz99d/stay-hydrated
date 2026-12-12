// Windows 系统调用（直接用 dart:ffi，避免额外依赖）。
// 只在 Windows 上调用；其他平台不会加载这些 DLL。
import 'dart:ffi';
import 'dart:ui' show Rect;

import 'package:ffi/ffi.dart';

final class _LastInputInfo extends Struct {
  @Uint32()
  external int cbSize;
  @Uint32()
  external int dwTime;
}

final class _Rect extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;
}

final _user32 = DynamicLibrary.open('user32.dll');
final _kernel32 = DynamicLibrary.open('kernel32.dll');
final _shell32 = DynamicLibrary.open('shell32.dll');
final _dwmapi = DynamicLibrary.open('dwmapi.dll');

final _getLastInputInfo = _user32.lookupFunction<
    Int32 Function(Pointer<_LastInputInfo>),
    int Function(Pointer<_LastInputInfo>)>('GetLastInputInfo');
final _getTickCount =
    _kernel32.lookupFunction<Uint32 Function(), int Function()>('GetTickCount');
final _getCurrentProcessId = _kernel32
    .lookupFunction<Uint32 Function(), int Function()>('GetCurrentProcessId');
final _shQueryUserNotificationState = _shell32.lookupFunction<
    Int32 Function(Pointer<Int32>),
    int Function(Pointer<Int32>)>('SHQueryUserNotificationState');
final _getForegroundWindow = _user32
    .lookupFunction<IntPtr Function(), int Function()>('GetForegroundWindow');
final _getWindowThreadProcessId = _user32.lookupFunction<
    Uint32 Function(IntPtr, Pointer<Uint32>),
    int Function(int, Pointer<Uint32>)>('GetWindowThreadProcessId');
final _findWindow = _user32.lookupFunction<
    IntPtr Function(Pointer<Utf16>, Pointer<Utf16>),
    int Function(Pointer<Utf16>, Pointer<Utf16>)>('FindWindowW');
final _systemParametersInfo = _user32.lookupFunction<
    Int32 Function(Uint32, Uint32, Pointer<Void>, Uint32),
    int Function(int, int, Pointer<Void>, int)>('SystemParametersInfoW');
final _getDpiForWindow = _user32
    .lookupFunction<Uint32 Function(IntPtr), int Function(int)>('GetDpiForWindow');
final _getSystemMetrics = _user32
    .lookupFunction<Int32 Function(Int32), int Function(int)>('GetSystemMetrics');
final _setWindowPos = _user32.lookupFunction<
    Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32),
    int Function(int, int, int, int, int, int, int)>('SetWindowPos');
final _showWindow = _user32.lookupFunction<Int32 Function(IntPtr, Int32),
    int Function(int, int)>('ShowWindow');
final _setForegroundWindow = _user32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('SetForegroundWindow');
final _getWindowLongPtr = _user32.lookupFunction<IntPtr Function(IntPtr, Int32),
    int Function(int, int)>('GetWindowLongPtrW');
final _setWindowLongPtr = _user32.lookupFunction<
    IntPtr Function(IntPtr, Int32, IntPtr),
    int Function(int, int, int)>('SetWindowLongPtrW');
final _dwmSetWindowAttribute = _dwmapi.lookupFunction<
    Int32 Function(IntPtr, Uint32, Pointer<Void>, Uint32),
    int Function(int, int, Pointer<Void>, int)>('DwmSetWindowAttribute');

/// 距离最后一次键盘/鼠标输入过了多久（系统级，不止本程序）。
Duration idleTime() {
  final info = calloc<_LastInputInfo>();
  try {
    info.ref.cbSize = sizeOf<_LastInputInfo>();
    if (_getLastInputInfo(info) == 0) return Duration.zero;
    // 都是 32 位毫秒计数，按无符号相减处理回绕。
    final ms = (_getTickCount() - info.ref.dwTime) & 0xFFFFFFFF;
    return Duration(milliseconds: ms);
  } finally {
    calloc.free(info);
  }
}

enum FullscreenState {
  none,

  /// 无边框全屏（大多数游戏的窗口化全屏、浏览器/播放器全屏视频）：
  /// 置顶小浮窗能显示在上面。
  borderless,

  /// 独占全屏（D3D 独占）：任何窗口都盖不上去，只能发系统通知。
  exclusive,
}

/// 用 SHQueryUserNotificationState 判断现在是否有程序在全屏。
/// 开销很小（一次系统调用），每几秒查一次即可。
FullscreenState fullscreenState() {
  final p = calloc<Int32>();
  try {
    if (_shQueryUserNotificationState(p) != 0) return FullscreenState.none;
    final fg = foregroundIsOurs();
    switch (p.value) {
      case 3: // QUNS_RUNNING_D3D_FULL_SCREEN
        return FullscreenState.exclusive;
      case 2: // QUNS_BUSY：有全屏程序
      case 4: // QUNS_PRESENTATION_MODE
      case 7: // QUNS_APP：全屏的商店应用
        // 我们自己的全屏走动提醒不算。
        return fg ? FullscreenState.none : FullscreenState.borderless;
      default:
        return FullscreenState.none;
    }
  } finally {
    calloc.free(p);
  }
}

bool foregroundIsOurs() {
  final pid = calloc<Uint32>();
  try {
    _getWindowThreadProcessId(_getForegroundWindow(), pid);
    return pid.value == _getCurrentProcessId();
  } finally {
    calloc.free(pid);
  }
}

/// 本程序的主窗口（runner 里的窗口类名和标题）。
int findMainWindow() {
  final cls = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
  final title = '生活小助手'.toNativeUtf16();
  try {
    return _findWindow(cls, title);
  } finally {
    calloc.free(cls);
    calloc.free(title);
  }
}

double dpiScale(int hwnd) {
  final dpi = hwnd == 0 ? 96 : _getDpiForWindow(hwnd);
  return (dpi == 0 ? 96 : dpi) / 96.0;
}

/// 主显示器去掉任务栏后的区域（物理像素）。
Rect workArea() {
  final r = calloc<_Rect>();
  try {
    _systemParametersInfo(0x0030 /* SPI_GETWORKAREA */, 0, r.cast(), 0);
    return Rect.fromLTRB(r.ref.left.toDouble(), r.ref.top.toDouble(),
        r.ref.right.toDouble(), r.ref.bottom.toDouble());
  } finally {
    calloc.free(r);
  }
}

/// 主显示器整块屏幕（物理像素）。
Rect screenRect() => Rect.fromLTWH(0, 0, _getSystemMetrics(0).toDouble(),
    _getSystemMetrics(1).toDouble());

const _gwlExStyle = -20;
const _wsExNoActivate = 0x08000000;
const _wsExToolWindow = 0x00000080;
const _wsExAppWindow = 0x00040000;
const _hwndTopmost = -1;
const _hwndNoTopmost = -2;
const _swpNoActivate = 0x0010;
const _swpShowWindow = 0x0040;
const _swpFrameChanged = 0x0020;

/// 设置「点它也不抢焦点」：全屏游戏时的提醒浮窗用，鼠标还能点按钮，
/// 但游戏不会被切到后台。
void setNoActivate(int hwnd, bool on) {
  if (hwnd == 0) return;
  final ex = _getWindowLongPtr(hwnd, _gwlExStyle);
  final next = on ? (ex | _wsExNoActivate) : (ex & ~_wsExNoActivate);
  if (next != ex) _setWindowLongPtr(hwnd, _gwlExStyle, next);
}

/// 工具窗口样式：不在任务栏和 Alt+Tab 里出现（像 EarTrumpet 那样只在托盘）。
void setToolWindow(int hwnd) {
  if (hwnd == 0) return;
  final ex = _getWindowLongPtr(hwnd, _gwlExStyle);
  _setWindowLongPtr(
      hwnd, _gwlExStyle, (ex | _wsExToolWindow) & ~_wsExAppWindow);
}

/// Windows 11 圆角。
void setRoundCorners(int hwnd) {
  if (hwnd == 0) return;
  final v = calloc<Int32>()..value = 2; // DWMWCP_ROUND
  try {
    _dwmSetWindowAttribute(hwnd, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */,
        v.cast(), sizeOf<Int32>());
  } finally {
    calloc.free(v);
  }
}

/// 把窗口放到 [rect]（物理像素）并显示。[activate] 为 false 时不抢焦点。
void placeAndShow(int hwnd, Rect rect,
    {required bool activate, required bool topmost}) {
  if (hwnd == 0) return;
  _setWindowPos(
    hwnd,
    topmost ? _hwndTopmost : _hwndNoTopmost,
    rect.left.round(),
    rect.top.round(),
    rect.width.round(),
    rect.height.round(),
    _swpShowWindow | _swpFrameChanged | (activate ? 0 : _swpNoActivate),
  );
  if (activate) {
    _showWindow(hwnd, 5 /* SW_SHOW */);
    _setForegroundWindow(hwnd);
  } else {
    _showWindow(hwnd, 4 /* SW_SHOWNOACTIVATE */);
  }
}

void hideWindow(int hwnd) {
  if (hwnd == 0) return;
  _showWindow(hwnd, 0 /* SW_HIDE */);
}
