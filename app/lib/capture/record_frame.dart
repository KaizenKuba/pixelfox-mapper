import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'screen_grab.dart';

/// Buttons on the frame's own bar (Mamfred 26.12: record, pause and go on
/// without going back to the app).
enum FrameButton { record, pause, save }

/// "Grabar pantalla" frame (v0.37): a small window that always stays on top,
/// with a title bar to move it and edges to stretch it. Its inside is see-
/// through, so the video under it shows (and takes clicks: play, pause),
/// and whatever is inside it is what gets recorded. A thick orange border
/// shows where it is over any video, and a bar on top holds Grabar, Pausa
/// and Guardar (v0.38). Windows only; [open] returns null elsewhere or when
/// Windows refuses the window, and the dialog then falls back to typing X,
/// Y, width and height.
abstract class RecordFrame {
  /// The inside of the frame on the screen, or null once the user closed it.
  ScreenRect? get rect;

  bool get isOpen;

  /// Text in the frame's title bar.
  set title(String text);

  /// Text of one of the frame's buttons (Pausa <-> Seguir).
  void setButton(FrameButton b, String text);

  void close();

  /// [onClosed] runs once when the user closes the frame with its X;
  /// [onButton] when a button on its bar is clicked; [labels] are the
  /// buttons' first texts.
  static RecordFrame? open(
    ScreenRect start,
    String title, {
    void Function()? onClosed,
    void Function(FrameButton)? onButton,
    Map<FrameButton, String> labels = const {},
  }) {
    if (!Platform.isWindows) return null;
    try {
      return _Win32Frame.create(start, title, onClosed, onButton, labels);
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
typedef _SendN = IntPtr Function(IntPtr, Uint32, IntPtr, IntPtr);
typedef _SendD = int Function(int, int, int, int);
typedef _MoveN = Int32 Function(IntPtr, Int32, Int32, Int32, Int32, Int32);
typedef _MoveD = int Function(int, int, int, int, int, int);

class _Win32Frame implements RecordFrame {
  static const _wsPopup = 0x80000000, _wsCaption = 0x00C00000, _wsThickFrame = 0x00040000;
  static const _wsSysMenu = 0x00080000, _wsVisible = 0x10000000, _wsChild = 0x40000000;
  static const _wsExLayered = 0x00080000, _wsExTopmost = 0x8, _wsExToolWindow = 0x80;
  static const _lwaColorKey = 0x1, _pmRemove = 1, _idcArrow = 32512;
  // Buttons that stay pressed until read: whoever runs the window's
  // messages (the app's own loop on Flutter's merged thread, or this
  // pump), a click flips their state and the timer reads it.
  static const _bsAutoCheckbox = 0x3, _bsPushLike = 0x1000, _bmGetCheck = 0xF0, _bmSetCheck = 0xF1;
  // The inside is painted in this colour, which Windows then makes see-
  // through and click-through (COLORREF 0x00BBGGRR; nobody draws it).
  static const _keyColour = 0x00030201;
  // Pixel Fox orange (255, 122, 30) around the inside, easy to see on any video.
  static const _borderColour = 0x001E7AFF;
  static const _border = 6, _bar = 38, _buttonW = 118, _buttonH = 28, _gap = 6;
  static const _className = 'PixelFoxRecordFrame', _insideClass = 'PixelFoxRecordInside';
  static const _wndClassBytes = 80; // WNDCLASSEXW on 64-bit Windows
  static bool _registered = false;
  static const _msgBytes = 64; // MSG is 48 bytes on 64-bit Windows
  static const _pump = Duration(milliseconds: 15);

  final DynamicLibrary _user;
  final int _hwnd, _inside;
  final Map<FrameButton, int> _buttons;
  final void Function()? _onClosed;
  final void Function(FrameButton)? _onButton;
  final Pointer<Uint8> _msg = calloc<Uint8>(_msgBytes);
  final Pointer<Int32> _box = calloc<Int32>(4);
  late final Timer _timer;
  bool _closed = false;
  int _lastW = -1, _lastH = -1;

  late final _isWindow = _user.lookupFunction<_HwndN, _HwndD>('IsWindow');
  late final _destroy = _user.lookupFunction<_HwndN, _HwndD>('DestroyWindow');
  late final _clientRect = _user.lookupFunction<_HwndPtrN, _HwndPtrD>('GetClientRect');
  late final _toScreen = _user.lookupFunction<_HwndPtrN, _HwndPtrD>('ClientToScreen');
  late final _setText = _user.lookupFunction<_TextN, _TextD>('SetWindowTextW');
  late final _peek = _user.lookupFunction<_PeekN, _PeekD>('PeekMessageW');
  late final _translate = _user.lookupFunction<_MsgN, _MsgD>('TranslateMessage');
  late final _dispatch = _user.lookupFunction<_MsgN, _MsgD>('DispatchMessageW');
  late final _move = _user.lookupFunction<_MoveN, _MoveD>('MoveWindow');
  late final _send = _user.lookupFunction<_SendN, _SendD>('SendMessageW');

  _Win32Frame._(this._user, this._hwnd, this._inside, this._buttons, this._onClosed, this._onButton) {
    // The Dart thread may not run a Windows message loop: keep the frame
    // alive (paint, move, stretch, close) by handling its messages here.
    _timer = Timer.periodic(_pump, (_) => _handleMessages());
    _layout();
  }

  /// Window classes whose window procedure is Windows' own default one:
  /// title bar, edges and X then behave like any window (a STATIC control
  /// would ignore the mouse everywhere). The frame is orange, its inside
  /// the see-through colour.
  static void _registerClasses(DynamicLibrary user) {
    if (_registered) return;
    final kernel = DynamicLibrary.open('kernel32.dll');
    final gdi = DynamicLibrary.open('gdi32.dll');
    final module = kernel.lookupFunction<_ModuleN, _ModuleD>('GetModuleHandleW');
    final register = user.lookupFunction<_RegisterN, _RegisterD>('RegisterClassExW');
    final cursor = user.lookupFunction<_CursorN, _CursorD>('LoadCursorW');
    final brush = gdi.lookupFunction<_BrushN, _BrushD>('CreateSolidBrush');
    final defProc = user.lookup<Void>('DefWindowProcW');
    for (final (cls, colour) in [(_className, _borderColour), (_insideClass, _keyColour)]) {
      final wc = calloc<Uint8>(_wndClassBytes);
      final name = cls.toNativeUtf16();
      try {
        ByteData.sublistView(wc.asTypedList(_wndClassBytes))
          ..setUint32(0, _wndClassBytes, Endian.little)
          ..setInt64(8, defProc.address, Endian.little)
          ..setInt64(24, module(nullptr), Endian.little)
          ..setInt64(40, cursor(0, _idcArrow), Endian.little)
          ..setInt64(48, brush(colour), Endian.little)
          ..setInt64(64, name.address, Endian.little);
        // 0 also when the class is already there (a second app window): fine.
        register(wc);
      } finally {
        calloc.free(wc);
        calloc.free(name);
      }
    }
    _registered = true;
  }

  static _Win32Frame create(
    ScreenRect r,
    String title,
    void Function()? onClosed,
    void Function(FrameButton)? onButton,
    Map<FrameButton, String> labels,
  ) {
    final user = DynamicLibrary.open('user32.dll');
    _registerClasses(user);
    final createWindow = user.lookupFunction<_CreateN, _CreateD>('CreateWindowExW');
    final setLayered = user.lookupFunction<_LayeredN, _LayeredD>('SetLayeredWindowAttributes');
    int make(int ex, String cls, String text, int style, int parent, int id) {
      final c = cls.toNativeUtf16(), t = text.toNativeUtf16();
      try {
        final h = createWindow(ex, c, t, style, r.x, r.y, r.width, r.height, parent, id, 0, nullptr);
        if (h == 0) throw StateError('CreateWindowExW failed ($cls)');
        return h;
      } finally {
        calloc.free(c);
        calloc.free(t);
      }
    }

    final hwnd = make(
      _wsExLayered | _wsExTopmost | _wsExToolWindow,
      _className,
      title,
      _wsPopup | _wsCaption | _wsThickFrame | _wsSysMenu | _wsVisible,
      0,
      0,
    );
    try {
      final inside = make(0, _insideClass, '', _wsChild | _wsVisible, hwnd, 1);
      final buttons = <FrameButton, int>{
        for (final b in FrameButton.values)
          b: make(
            0,
            'BUTTON',
            labels[b] ?? b.name,
            _wsChild | _wsVisible | _bsAutoCheckbox | _bsPushLike,
            hwnd,
            10 + b.index,
          ),
      };
      setLayered(hwnd, _keyColour, 255, _lwaColorKey);
      return _Win32Frame._(user, hwnd, inside, buttons, onClosed, onButton);
    } on Object {
      user.lookupFunction<_HwndN, _HwndD>('DestroyWindow')(hwnd);
      rethrow;
    }
  }

  /// Puts the buttons on the bar and the see-through inside under it, again
  /// whenever the frame is stretched.
  void _layout() {
    if (_clientRect(_hwnd, _box) == 0) return;
    final w = _box[2] - _box[0], h = _box[3] - _box[1];
    if (w == _lastW && h == _lastH) return;
    _lastW = w;
    _lastH = h;
    for (final b in FrameButton.values) {
      _move(_buttons[b]!, _gap + b.index * (_buttonW + _gap), (_bar - _buttonH) ~/ 2, _buttonW, _buttonH, 1);
    }
    _move(_inside, _border, _bar, (w - 2 * _border).clamp(1, 1 << 20), (h - _bar - _border).clamp(1, 1 << 20), 1);
  }

  void _handleMessages() {
    if (_closed) return;
    if (_isWindow(_hwnd) == 0) {
      _release();
      _onClosed?.call();
      return;
    }
    // The frame's own messages (a window filter includes its children);
    // never the app's.
    while (_peek(_msg, _hwnd, 0, 0, _pmRemove) != 0) {
      _translate(_msg);
      _dispatch(_msg);
    }
    if (_closed || _isWindow(_hwnd) == 0) return;
    _layout();
    for (final e in _buttons.entries) {
      if (_send(e.value, _bmGetCheck, 0, 0) != 0) {
        _send(e.value, _bmSetCheck, 0, 0);
        _onButton?.call(e.key);
      }
    }
  }

  @override
  bool get isOpen => !_closed && _isWindow(_hwnd) != 0;

  @override
  ScreenRect? get rect {
    if (!isOpen) return null;
    if (_clientRect(_inside, _box) == 0) return null;
    final w = _box[2] - _box[0], h = _box[3] - _box[1];
    _box[0] = 0;
    _box[1] = 0;
    if (_toScreen(_inside, _box) == 0) return null;
    final r = ScreenRect(_box[0], _box[1], w, h);
    return r.isValid ? r : null;
  }

  @override
  set title(String text) => _text(_hwnd, text);

  @override
  void setButton(FrameButton b, String text) => _text(_buttons[b]!, text);

  void _text(int hwnd, String text) {
    if (!isOpen) return;
    final t = text.toNativeUtf16();
    try {
      _setText(hwnd, t);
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
    calloc.free(_box);
  }
}
