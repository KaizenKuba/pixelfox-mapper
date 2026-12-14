/// The Pixel Fox effects + Studio show player (the C++ code that runs on
/// the ESP32), loaded as a native library: pf_engine.dll on Windows,
/// libpf_engine.so on Linux. Kept out of pixelfox_core.dart so the rest of
/// the core stays usable where there is no native library.
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _LayoutC = Int32 Function(Int32, Pointer<Float>, Pointer<Float>, Int32);
typedef _LayoutD = int Function(int, Pointer<Float>, Pointer<Float>, int);
typedef _LoadC = Int32 Function(Pointer<Uint8>, Int32);
typedef _LoadD = int Function(Pointer<Uint8>, int);
typedef _RenderC = Void Function(Int32, Pointer<Uint8>, Int32);
typedef _RenderD = void Function(int, Pointer<Uint8>, int);
typedef _AudioC = Void Function(Int32, Float, Pointer<Uint8>, Int32);
typedef _AudioD = void Function(int, double, Pointer<Uint8>, int);

class PfEngine {
  final DynamicLibrary _lib;
  late final int Function() _count =
      _lib.lookupFunction<Int32 Function(), int Function()>('pf_effect_count');
  late final Pointer<Utf8> Function(int) _name =
      _lib.lookupFunction<Pointer<Utf8> Function(Int32), Pointer<Utf8> Function(int)>('pf_effect_name');
  late final _LayoutD _layout = _lib.lookupFunction<_LayoutC, _LayoutD>('pf_layout');
  late final void Function(Pointer<Uint8>) _zones =
      _lib.lookupFunction<Void Function(Pointer<Uint8>), void Function(Pointer<Uint8>)>('pf_layout_zones');
  late final _LoadD _load = _lib.lookupFunction<_LoadC, _LoadD>('pf_show_load');
  late final _RenderD _render = _lib.lookupFunction<_RenderC, _RenderD>('pf_show_render');
  late final _AudioD _audio = _lib.lookupFunction<_AudioC, _AudioD>('pf_audio');
  late final void Function(Pointer<Int16>) _parts =
      _lib.lookupFunction<Void Function(Pointer<Int16>), void Function(Pointer<Int16>)>('pf_layout_parts');
  late final int Function() _outputs =
      _lib.lookupFunction<Int32 Function(), int Function()>('pf_show_outputs');

  int _n = 0;
  Pointer<Uint8> _rgb = nullptr;

  PfEngine._(this._lib);

  static PfEngine? _instance;

  /// Opens the library (next to the app, or [path]). Throws when missing.
  static PfEngine open([String? path]) {
    if (_instance != null && path == null) return _instance!;
    final name = path ??
        (Platform.isWindows
            ? 'pf_engine.dll'
            : Platform.isMacOS
                ? 'libpf_engine.dylib'
                : 'libpf_engine.so');
    return _instance = PfEngine._(DynamicLibrary.open(name));
  }

  int get effectCount => _count();
  String effectName(int fx) => _name(fx).toDartString();
  List<String> get effectNames => [for (var i = 0; i < effectCount; i++) effectName(i)];

  /// LED positions in strip order (null = not on the map). Returns the
  /// number of parts found (letters, shapes), -1 on error.
  int layout(List<math.Point<double>?> leds, {int textFrom = 0}) {
    final n = leds.length;
    final xs = calloc<Float>(math.max(1, n)), ys = calloc<Float>(math.max(1, n));
    try {
      for (var i = 0; i < n; i++) {
        final p = leds[i];
        xs[i] = p?.x ?? double.nan;
        ys[i] = p?.y ?? double.nan;
      }
      final parts = _layout(n, xs, ys, textFrom);
      if (_rgb != nullptr) calloc.free(_rgb);
      _n = n;
      _rgb = calloc<Uint8>(math.max(1, n * 3));
      return parts;
    } finally {
      calloc.free(xs);
      calloc.free(ys);
    }
  }

  int get ledCount => _n;

  /// Zone per LED: 0 = logo, 1 = text, 255 = not on the map.
  Uint8List zones() {
    final p = calloc<Uint8>(math.max(1, _n));
    try {
      _zones(p);
      return Uint8List.fromList(p.asTypedList(_n));
    } finally {
      calloc.free(p);
    }
  }

  /// Part (letter / shape) number per LED, -1 = not on the map.
  Int16List parts() {
    final p = calloc<Int16>(math.max(1, _n));
    try {
      _parts(p);
      return Int16List.fromList(p.asTypedList(_n));
    } finally {
      calloc.free(p);
    }
  }

  /// LEDs on the map for the whole sign, the logo and the text.
  List<int> zoneCounts() {
    final z = zones();
    var logo = 0, text = 0;
    for (final v in z) {
      if (v == 0) logo++;
      if (v == 1) text++;
    }
    return [logo + text, logo, text];
  }

  /// Loads a show (/pfstudio.bin). Returns its length in ms, -1 if bad.
  int loadShow(Uint8List bytes) {
    final p = calloc<Uint8>(math.max(1, bytes.length));
    try {
      p.asTypedList(bytes.length).setAll(0, bytes);
      return _load(p, bytes.length);
    } finally {
      calloc.free(p);
    }
  }

  /// Sound for the preview of the sound effects.
  void audio({required bool on, double volume = 0, List<int>? bands, bool peak = false}) {
    final p = calloc<Uint8>(16);
    try {
      if (bands != null) {
        for (var i = 0; i < 16 && i < bands.length; i++) {
          p[i] = bands[i].clamp(0, 255);
        }
      }
      _audio(on ? 1 : 0, volume, p, peak ? 1 : 0);
    } finally {
      calloc.free(p);
    }
  }

  /// Colours of all LEDs at [ms] (RGB bytes). [led] = the bytes the LEDs
  /// get (gamma), otherwise colours for the screen.
  Uint8List render(int ms, {bool led = false}) {
    if (_n == 0) return Uint8List(0);
    _render(ms, _rgb, led ? 1 : 0);
    return Uint8List.fromList(_rgb.asTypedList(_n * 3));
  }

  /// Outputs (relays) on at the last [render]: bit k = output k.
  int get outputs => _outputs();
}
