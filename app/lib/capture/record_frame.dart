import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'screen_grab.dart';

/// "Grabar pantalla" frame (v0.37): a small window that always stays on top,
/// with a title bar to move it and edges to stretch it. Its inside is see-
/// through, so the video under it shows (and takes clicks: play, pause),
/// and whatever is inside it is what gets recorded. Windows only; [open]
/// returns null elsewhere or when Windows refuses the window, and the
/// dialog then falls back to typing X, Y, width and height.
abstract class RecordFrame {
  /// The inside of the frame on the screen, or null once the user closed it.
  ScreenRect? get rect;

  bool get isOpen;

  /// Text in the frame's title bar.
  set title(String text);

  void close();

  /// [onClosed] runs once when the user closes the frame with its X.
  static RecordFrame? open(ScreenRect start, String title, {void Function()? onClosed}) {
    if (!Platform.isWindows) return null;
    try {
      return _Win32Frame.create(start, title, onClosed);
    } on Object {
      return null;
    }
  }
}

typedef _CreateN = IntPtr Function(
  Uint32,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Uint32,
  Int32,
  Int32,
  Int32,
  Int32,
  IntPtr,
  IntPtr,
  IntPtr,
  Pointer<Void>,
);
typedef _CreateD = int Function(
  int,
  Pointer<Utf16>,
  Pointer<Utf16>,
  int,
  int,
  int,
  int,
  int,
  int,
  int,
  int,
  Pointer<Void>,
);
typedef _LayeredN = Int32 Function(IntPtr, Uint32, Uint8, Uint32);
typedef _LayeredD = int Function(int, int, int, int);
typedef _HwndPtrN = Int32 Function(IntPtr, Pointer<Int32>);
typedef _HwndPtrD = int Function(int, Pointer<Int32>);
typedef _HwndN = Int32 Function(IntPtr);
typedef _HwndD = int Function(int);
typedef _TextN = Int32 Function(IntPtr, Pointer<Utf16>);
typedef _TextD = int Function(int, Pointer<Utf16>);
typedef _PeekN = Int32 Function(Pointer<Uint8>, IntPtr, Uint32, Uint32, Uint32);
typedef _PeekD = int Function(Pointer<Uint8>, int, int, int, int);
typedef _MsgN = IntPtr Function(Pointer<Uint8>);
typedef _MsgD = int Function(Pointer<Uint8>);
typedef _RegisterN = Uint16 Function(Pointer<Uint8>);
typedef _RegisterD = int Function(Pointer<Uint8>);
typedef _ModuleN = IntPtr Function(Pointer<Utf16>);
typedef _ModuleD = int Function(Pointer<Utf16>);
typedef _CursorN = IntPtr Function(IntPtr, IntPtr);
typedef _CursorD = int Function(int, int);
typedef _BrushN = IntPtr Function(Uint32);
typedef _BrushD = int Function(int);

class _Win32Frame implements RecordFrame {
  static const _wsPopup = 0x80000000, _wsCaption = 0x00C00000, _wsThickFrame = 0x00040000;
  static const _wsSysMenu = 0x00080000, _wsVisible = 0x10000000;
  static const _wsExLayered = 0x00080000, _wsExTopmost = 0x8, _wsExToolWindow = 0x80;
  static const _lwaColorKey = 0x1, _pmRemove = 1, _idcArrow = 32512;
  // The inside is painted in this colour, which Windows then makes see-
  // through and click-through (COLORREF 0x00BBGGRR; nobody draws it).
  static const _keyColour = 0x00030201;
  static const _className = 'PixelFoxRecordFrame';
  static const _wndClassBytes = 80; // WNDCLASSEXW on 64-bit Windows
  static bool _registered = false;
  static const _msgBytes = 64; // MSG is 48 bytes on 64-bit Windows
  static const _pump = Duration(milliseconds: 15);

  final DynamicLibrary _user;
  final int _hwnd;
  final void Function()? _onClosed;
  final Pointer<Uint8> _msg = calloc<Uint8>(_msgBytes);
  late final Timer _timer;
  bool _closed = false;

  late final _isWindow = _user.lookupFunction<_HwndN, _HwndD>('IsWindow');
  late final _destroy = _user.lookupFunction<_HwndN, _HwndD>('DestroyWindow');
  late final _clientRect = _user.lookupFunction<_HwndPtrN, _HwndPtrD>('GetClientRect');
  late final _toScreen = _user.lookupFunction<_HwndPtrN, _HwndPtrD>('ClientToScreen');
  late final _setText = _user.lookupFunction<_TextN, _TextD>('SetWindowTextW');
  late final _peek = _user.lookupFunction<_PeekN, _PeekD>('PeekMessageW');
  late final _translate = _user.lookupFunction<_MsgN, _MsgD>('TranslateMessage');
  late final _dispatch = _user.lookupFunction<_MsgN, _MsgD>('DispatchMessageW');

  _Win32Frame._(this._user, this._hwnd, this._onClosed) {
    // The Dart thread may not run a Windows message loop: keep the frame
    // alive (paint, move, stretch, close) by handling its messages here.
    _timer = Timer.periodic(_pump, (_) => _handleMessages());
  }

  /// A window class whose window procedure is Windows' own default one:
  /// title bar, edges and X then behave like any window (a STATIC control
  /// would ignore the mouse everywhere).
  static void _registerClass(DynamicLibrary user) {
    if (_registered) return;
    final kernel = DynamicLibrary.open('kernel32.dll');
    final gdi = DynamicLibrary.open('gdi32.dll');
    final module = kernel.lookupFunction<_ModuleN, _ModuleD>('GetModuleHandleW');
    final register = user.lookupFunction<_RegisterN, _RegisterD>('RegisterClassExW');
    final cursor = user.lookupFunction<_CursorN, _CursorD>('LoadCursorW');
    final brush = gdi.lookupFunction<_BrushN, _BrushD>('CreateSolidBrush');
    final defProc = user.lookup<Void>('DefWindowProcW');
    final wc = calloc<Uint8>(_wndClassBytes);
    final name = _className.toNativeUtf16();
    try {
      ByteData.sublistView(wc.asTypedList(_wndClassBytes))
        ..setUint32(0, _wndClassBytes, Endian.little)
        ..setInt64(8, defProc.address, Endian.little)
        ..setInt64(24, module(nullptr), Endian.little)
        ..setInt64(40, cursor(0, _idcArrow), Endian.little)
        ..setInt64(48, brush(_keyColour), Endian.little)
        ..setInt64(64, name.address, Endian.little);
      // 0 also when the class is already there (a second app window): fine.
      register(wc);
      _registered = true;
    } finally {
      calloc.free(wc);
      calloc.free(name);
    }
  }

  static _Win32Frame create(ScreenRect r, String title, void Function()? onClosed) {
    final user = DynamicLibrary.open('user32.dll');
    _registerClass(user);
    final createWindow = user.lookupFunction<_CreateN, _CreateD>('CreateWindowExW');
    final setLayered = user.lookupFunction<_LayeredN, _LayeredD>('SetLayeredWindowAttributes');
    final cls = _className.toNativeUtf16();
    final text = title.toNativeUtf16();
    try {
      final hwnd = createWindow(
        _wsExLayered | _wsExTopmost | _wsExToolWindow,
        cls,
        text,
        _wsPopup | _wsCaption | _wsThickFrame | _wsSysMenu | _wsVisible,
        r.x,
        r.y,
        r.width,
        r.height,
        0,
        0,
        0,
        nullptr,
      );
      if (hwnd == 0) throw StateError('CreateWindowExW failed');
      setLayered(hwnd, _keyColour, 255, _lwaColorKey);
      return _Win32Frame._(user, hwnd, onClosed);
    } finally {
      calloc.free(cls);
      calloc.free(text);
    }
  }

  void _handleMessages() {
    if (_closed) return;
    if (_isWindow(_hwnd) == 0) {
      _release();
      _onClosed?.call();
      return;
    }
    while (_peek(_msg, _hwnd, 0, 0, _pmRemove) != 0) {
      _translate(_msg);
      _dispatch(_msg);
    }
  }

  @override
  bool get isOpen => !_closed && _isWindow(_hwnd) != 0;

  @override
  ScreenRect? get rect {
    if (!isOpen) return null;
    final p = calloc<Int32>(4);
    try {
      if (_clientRect(_hwnd, p) == 0) return null;
      final w = p[2] - p[0], h = p[3] - p[1];
      p[0] = 0;
      p[1] = 0;
      if (_toScreen(_hwnd, p) == 0) return null;
      final r = ScreenRect(p[0], p[1], w, h);
      return r.isValid ? r : null;
    } finally {
      calloc.free(p);
    }
  }

  @override
  set title(String text) {
    if (!isOpen) return;
    final t = text.toNativeUtf16();
    try {
      _setText(_hwnd, t);
    } finally {
      calloc.free(t);
    }
  }

  @override
  void close() {
    if (_closed) return;
    if (_isWindow(_hwnd) != 0) _destroy(_hwnd);
    _release();
  }

  void _release() {
    _closed = true;
    _timer.cancel();
    calloc.free(_msg);
  }
}
