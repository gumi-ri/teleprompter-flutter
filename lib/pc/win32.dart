import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _FindWindowWNative = IntPtr Function(Pointer<Utf16>, Pointer<Utf16>);
typedef _FindWindowWDart = int Function(Pointer<Utf16>, Pointer<Utf16>);

typedef _SetWindowPosNative = Int32 Function(
    IntPtr hWnd, IntPtr hWndInsertAfter, Int32 x, Int32 y, Int32 cx, Int32 cy, Uint32 flags);
typedef _SetWindowPosDart = int Function(
    int hWnd, int hWndInsertAfter, int x, int y, int cx, int cy, int flags);

typedef _GetSystemMetricsNative = Int32 Function(Int32 index);
typedef _GetSystemMetricsDart = int Function(int index);

typedef _SetWindowTextWNative = Int32 Function(IntPtr hWnd, Pointer<Utf16> text);
typedef _SetWindowTextWDart = int Function(int hWnd, Pointer<Utf16> text);

/// Windows 窗口控制：不依赖插件，直接调 user32.dll
/// （本机没有开发者模式，Flutter 插件符号链接建不了，所以全部走 FFI）
class Win {
  static DynamicLibrary? _u32;
  static DynamicLibrary get _user32 => _u32 ??= DynamicLibrary.open('user32.dll');

  static const int _swpNoActivate = 0x0010;
  static const int _swpShowWindow = 0x0040;
  static const int _hwndTopMost = -1;
  static const int _smCxScreen = 0;
  static const int _smCyScreen = 1;

  static int? _hwnd;

  /// Flutter Windows runner 的窗口类名
  static const String _kClass = 'FLUTTER_RUNNER_WIN32_WINDOW';

  static int findWindow() {
    if (_hwnd != null && _hwnd != 0) return _hwnd!;
    try {
      final f = _user32.lookupFunction<_FindWindowWNative, _FindWindowWDart>('FindWindowW');
      final name = _kClass.toNativeUtf16();
      try {
        final h = f(name, nullptr);
        _hwnd = h;
        return h;
      } finally {
        calloc.free(name);
      }
    } catch (_) {
      return 0;
    }
  }

  static bool setTopmost(bool on) {
    final h = findWindow();
    if (h == 0) return false;
    try {
      final p = _user32.lookupFunction<_SetWindowPosNative, _SetWindowPosDart>('SetWindowPos');
      final r = p(h, on ? _hwndTopMost : 0, 0, 0, 0, 0, _swpNoActivate | 0x0001 /*NOSIZE*/ | 0x0002 /*NOMOVE*/);
      return r != 0;
    } catch (_) {
      return false;
    }
  }

  /// 默认右半屏、贴顶、置顶
  static bool halfRightTop() {
    final h = findWindow();
    if (h == 0) return false;
    try {
      final m = _user32.lookupFunction<_GetSystemMetricsNative, _GetSystemMetricsDart>('GetSystemMetrics');
      final w = m(_smCxScreen);
      final ht = m(_smCyScreen);
      if (w <= 0 || ht <= 0) return false;
      final p = _user32.lookupFunction<_SetWindowPosNative, _SetWindowPosDart>('SetWindowPos');
      final half = w ~/ 2;
      final r = p(h, _hwndTopMost, half, 0, half, ht, _swpShowWindow | _swpNoActivate);
      return r != 0;
    } catch (_) {
      return false;
    }
  }

  static void setTitle(String title) {
    final h = findWindow();
    if (h == 0) return;
    try {
      final f = _user32.lookupFunction<_SetWindowTextWNative, _SetWindowTextWDart>('SetWindowTextW');
      final t = title.toNativeUtf16();
      try {
        f(h, t);
      } finally {
        calloc.free(t);
      }
    } catch (_) {}
  }

  static bool get isWindows => Platform.isWindows;
}
