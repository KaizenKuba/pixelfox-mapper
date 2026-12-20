import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// One small picture of a part of the screen: 32-bit BGRA, top row first.
class ScreenFrame {
  final Uint8List pixels;
  final int width;
  final int height;
  const ScreenFrame(this.pixels, this.width, this.height);
  int get stride => width * 4;
}

/// A part of the screen in screen pixels.
class ScreenRect {
  final int x, y, width, height;
  const ScreenRect(this.x, this.y, this.width, this.height);
  bool get isValid => width > 0 && height > 0;
}

/// Grabs a part of the PC screen, already shrunk to [outW] x [outH]
/// (the sign has far fewer LEDs than the screen has pixels; see [shrunkSize]).
abstract class ScreenGrabber {
  /// The whole main screen.
  ScreenRect get screen;

  Future<ScreenFrame> grab(ScreenRect r, int outW, int outH);

  void dispose();

  static bool get supported => Platform.isWindows || Platform.isLinux;

  /// Windows: GDI (works with games, videos and browsers). Linux: only for
  /// tests (ImageMagick `import`).
  static ScreenGrabber create() => Platform.isWindows ? _GdiGrabber() : _ImportGrabber();
}

/// Output size for a part of the screen: same shape, longest side [maxSide].
(int, int) shrunkSize(ScreenRect r, {int maxSide = 320}) {
  final s = r.width >= r.height ? maxSide / r.width : maxSide / r.height;
  final f = s < 1 ? s : 1.0;
  return ((r.width * f).round().clamp(1, maxSide), (r.height * f).round().clamp(1, maxSide));
}

// ---------------------------------------------------------------- Windows

typedef _GetDCN = IntPtr Function(IntPtr);
typedef _GetDCD = int Function(int);
typedef _ReleaseDCN = Int32 Function(IntPtr, IntPtr);
typedef _ReleaseDCD = int Function(int, int);
typedef _MetricN = Int32 Function(Int32);
typedef _MetricD = int Function(int);
typedef _OneN = IntPtr Function(IntPtr);
typedef _OneD = int Function(int);
typedef _BitmapN = IntPtr Function(IntPtr, Int32, Int32);
typedef _BitmapD = int Function(int, int, int);
typedef _SelectN = IntPtr Function(IntPtr, IntPtr);
typedef _SelectD = int Function(int, int);
typedef _ModeN = Int32 Function(IntPtr, Int32);
typedef _ModeD = int Function(int, int);
typedef _StretchN = Int32 Function(IntPtr, Int32, Int32, Int32, Int32, IntPtr, Int32, Int32, Int32, Int32, Uint32);
typedef _StretchD = int Function(int, int, int, int, int, int, int, int, int, int, int);
typedef _DibN = Int32 Function(IntPtr, IntPtr, Uint32, Uint32, Pointer<Uint8>, Pointer<Uint8>, Uint32);
typedef _DibD = int Function(int, int, int, int, Pointer<Uint8>, Pointer<Uint8>, int);
typedef _DelN = Int32 Function(IntPtr);
typedef _DelD = int Function(int);

class _GdiGrabber implements ScreenGrabber {
  static const _smCxScreen = 0, _smCyScreen = 1;
  static const _halftone = 4;
  static const _srcCopy = 0x00CC0020;
  static const _dibRgbColors = 0;
  static const _bitmapInfoBytes = 44; // BITMAPINFOHEADER + one RGBQUAD

  final _user = DynamicLibrary.open('user32.dll');
  final _gdi = DynamicLibrary.open('gdi32.dll');
  late final _getDC = _user.lookupFunction<_GetDCN, _GetDCD>('GetDC');
  late final _releaseDC = _user.lookupFunction<_ReleaseDCN, _ReleaseDCD>('ReleaseDC');
  late final _metric = _user.lookupFunction<_MetricN, _MetricD>('GetSystemMetrics');
  late final _createDC = _gdi.lookupFunction<_OneN, _OneD>('CreateCompatibleDC');
  late final _createBitmap = _gdi.lookupFunction<_BitmapN, _BitmapD>('CreateCompatibleBitmap');
  late final _select = _gdi.lookupFunction<_SelectN, _SelectD>('SelectObject');
  late final _setMode = _gdi.lookupFunction<_ModeN, _ModeD>('SetStretchBltMode');
  late final _stretch = _gdi.lookupFunction<_StretchN, _StretchD>('StretchBlt');
  late final _dib = _gdi.lookupFunction<_DibN, _DibD>('GetDIBits');
  late final _deleteObject = _gdi.lookupFunction<_DelN, _DelD>('DeleteObject');
  late final _deleteDC = _gdi.lookupFunction<_DelN, _DelD>('DeleteDC');

  @override
  ScreenRect get screen => ScreenRect(0, 0, _metric(_smCxScreen), _metric(_smCyScreen));

  @override
  Future<ScreenFrame> grab(ScreenRect r, int outW, int outH) async {
    final screenDC = _getDC(0);
    if (screenDC == 0) throw StateError('GetDC failed');
    final memDC = _createDC(screenDC);
    final bmp = _createBitmap(screenDC, outW, outH);
    final info = calloc<Uint8>(_bitmapInfoBytes);
    final bits = calloc<Uint8>(outW * outH * 4);
    try {
      if (memDC == 0 || bmp == 0) throw StateError('GDI out of memory');
      final old = _select(memDC, bmp);
      _setMode(memDC, _halftone);
      final ok = _stretch(memDC, 0, 0, outW, outH, screenDC, r.x, r.y, r.width, r.height, _srcCopy);
      _select(memDC, old);
      if (ok == 0) throw StateError('StretchBlt failed');
      _writeHeader(info.asTypedList(_bitmapInfoBytes), outW, outH);
      final lines = _dib(memDC, bmp, 0, outH, bits, info, _dibRgbColors);
      if (lines != outH) throw StateError('GetDIBits failed');
      return ScreenFrame(Uint8List.fromList(bits.asTypedList(outW * outH * 4)), outW, outH);
    } finally {
      calloc.free(bits);
      calloc.free(info);
      if (bmp != 0) _deleteObject(bmp);
      if (memDC != 0) _deleteDC(memDC);
      _releaseDC(0, screenDC);
    }
  }

  /// BITMAPINFOHEADER for a top-down 32-bit picture.
  static void _writeHeader(Uint8List b, int w, int h) {
    final d = ByteData.sublistView(b);
    d.setUint32(0, 40, Endian.little); // biSize
    d.setInt32(4, w, Endian.little);
    d.setInt32(8, -h, Endian.little); // negative = top row first
    d.setUint16(12, 1, Endian.little); // planes
    d.setUint16(14, 32, Endian.little); // bits per pixel
    d.setUint32(16, 0, Endian.little); // BI_RGB
  }

  @override
  void dispose() {}
}

// ------------------------------------------------------------ Linux (tests)

class _ImportGrabber implements ScreenGrabber {
  ScreenRect? _screen;

  @override
  ScreenRect get screen {
    if (_screen != null) return _screen!;
    final r = Process.runSync('xdotool', ['getdisplaygeometry']);
    final m = RegExp(r'(\d+)\s+(\d+)').firstMatch('${r.stdout}');
    return _screen = m == null
        ? const ScreenRect(0, 0, 1280, 720)
        : ScreenRect(0, 0, int.parse(m.group(1)!), int.parse(m.group(2)!));
  }

  @override
  Future<ScreenFrame> grab(ScreenRect r, int outW, int outH) async {
    final p = await Process.run(
        'import',
        ['-window', 'root', '-crop', '${r.width}x${r.height}+${r.x}+${r.y}', '+repage', '-resize', '${outW}x$outH!',
            '-depth', '8', 'bgra:-'],
        stdoutEncoding: null);
    final out = p.stdout as List<int>;
    if (p.exitCode != 0 || out.length < outW * outH * 4) throw StateError('import failed');
    return ScreenFrame(Uint8List.fromList(out.sublist(0, outW * outH * 4)), outW, outH);
  }

  @override
  void dispose() {}
}
