import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../wled/wled_client.dart';

/// Shows a scan frame on the sign and takes the photo of it.
abstract class ScanRig {
  Future<void> prepare();
  Future<GrayImage> shoot(ScanPlan plan, ScanFrame frame, int shot);

  /// Shows any LED pattern ([rgb] for the sign, [on] for the simulator)
  /// and takes its photo (overview photos of the scan by parts).
  Future<GrayImage> shootPattern(Uint8List rgb, List<bool> on, int shot);

  /// A normal (brightness) photo of shot [shot] for the map background,
  /// when the scan photos themselves are not one (colour scan). Null =
  /// use the scan photo.
  GrayImage? backgroundFor(int shot);
  Future<void> finish();
}

/// Phone camera + real WLED sign.
///
/// Uses the camera's live stream: the Y plane is already a brightness
/// image, so nothing needs decoding. Exposure and focus are locked after
/// the first frame so every photo is comparable.
class CameraRig implements ScanRig {
  final CameraController camera;
  final WledClient wled;
  final Duration settle;
  final int downscale;

  /// Clockwise quarter turns that make the camera frame match what the
  /// user sees on the screen (the stream comes in the sensor's own,
  /// usually sideways, orientation).
  final int quarterTurns;

  /// Colour scan (works with the room lights on): the sign shows green
  /// and the app reads the camera's green signal, see [toGreenScan].
  final bool colour;

  CameraImage? _latest;
  int _frameNo = 0;
  final Map<int, GrayImage> _background = {};

  CameraRig(this.camera, this.wled,
      {this.settle = const Duration(milliseconds: 350),
      this.downscale = 2,
      this.quarterTurns = 0,
      this.colour = false});

  /// Shots whose brightness photo is kept as the map background (the
  /// "all on" photo of a scan and of the overview of a scan by parts).
  static const _backgroundShots = {1, 101};

  @override
  GrayImage? backgroundFor(int shot) => _background[shot];

  @override
  Future<void> prepare() async {
    // Live pixels must go straight to the LED number, even when an old
    // map is still on the board (else a re-scan finds only a few LEDs).
    await wled.prepareLive();
    // Light everything, let auto-exposure find a level, then lock it.
    await camera.setExposureMode(ExposureMode.auto);
    await camera.setFocusMode(FocusMode.auto);
    await camera.startImageStream((img) {
      _latest = img;
      _frameNo++;
    });
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    await camera.setExposureOffset(-1.0);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await camera.setExposureMode(ExposureMode.locked);
    await camera.setFocusMode(FocusMode.locked);
  }

  @override
  Future<GrayImage> shoot(ScanPlan plan, ScanFrame frame, int shot) =>
      shootPattern(plan.rgb(frame), const [], shot);

  @override
  Future<GrayImage> shootPattern(Uint8List rgb, List<bool> on, int shot) async {
    await wled.show(colour ? toGreenScan(rgb) : rgb);
    await Future<void>.delayed(settle);
    // Take a frame that started after the LEDs changed.
    final after = _frameNo + 2;
    final sw = Stopwatch()..start();
    while (_frameNo < after) {
      if (sw.elapsedMilliseconds > 3000) throw TimeoutException('camera stalled');
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    final img = _latest!;
    if (!colour) return _toGray(img).downscale(downscale).rotate(quarterTurns);
    if (_backgroundShots.contains(shot)) {
      _background[shot] = _toGray(img).downscale(downscale).rotate(quarterTurns);
    }
    return _toGreen(img).rotate(quarterTurns);
  }

  /// The green signal of the frame, at the same size as the brightness
  /// photo after [downscale].
  GrayImage _toGreen(CameraImage img) {
    final w = img.width, h = img.height;
    if (img.format.group == ImageFormatGroup.bgra8888) {
      final p = img.planes.first;
      return greenFromRgb(w, h, _bgraToRgb(p.bytes, w, h, p.bytesPerRow)).downscale(downscale);
    }
    if (img.planes.length == 2) {
      // iPhone: one plane with U and V interleaved (CbCr).
      final uv = img.planes[1];
      return greenFromYuv420(
        width: w,
        height: h,
        u: uv.bytes,
        v: Uint8List.sublistView(uv.bytes, 1),
        uRowStride: uv.bytesPerRow,
        vRowStride: uv.bytesPerRow,
        uPixelStride: 2,
        vPixelStride: 2,
      ).downscale(downscale ~/ 2);
    }
    final u = img.planes[1], v = img.planes[2];
    // The colour planes are already half size.
    return greenFromYuv420(
      width: w,
      height: h,
      u: u.bytes,
      v: v.bytes,
      uRowStride: u.bytesPerRow,
      vRowStride: v.bytesPerRow,
      uPixelStride: u.bytesPerPixel ?? 1,
      vPixelStride: v.bytesPerPixel ?? 1,
    ).downscale(downscale ~/ 2);
  }

  static GrayImage _toGray(CameraImage img) {
    final y = img.planes.first;
    final w = img.width, h = img.height;
    if (img.format.group == ImageFormatGroup.bgra8888) {
      return GrayImage.fromRgb(w, h, _bgraToRgb(y.bytes, w, h, y.bytesPerRow), channels: 3);
    }
    final out = Uint8List(w * h);
    for (var row = 0; row < h; row++) {
      out.setRange(row * w, row * w + w, y.bytes, row * y.bytesPerRow);
    }
    return GrayImage(w, h, out);
  }

  static Uint8List _bgraToRgb(Uint8List b, int w, int h, int stride) {
    final out = Uint8List(w * h * 3);
    for (var row = 0; row < h; row++) {
      for (var x = 0; x < w; x++) {
        final s = row * stride + x * 4, d = (row * w + x) * 3;
        out[d] = b[s + 2];
        out[d + 1] = b[s + 1];
        out[d + 2] = b[s];
      }
    }
    return out;
  }

  @override
  Future<void> finish() async {
    wled.release();
    if (camera.value.isStreamingImages) await camera.stopImageStream();
    await camera.setExposureMode(ExposureMode.auto);
    await camera.setFocusMode(FocusMode.auto);
  }
}

/// Fake sign + fake camera, for trying the app without hardware.
class SimRig implements ScanRig {
  final SimulatedSign sign;
  final Duration delay;
  SimRig(this.sign, {this.delay = const Duration(milliseconds: 120)});

  factory SimRig.fromPoints(List<math.Point<double>> leds, {bool hard = false}) =>
      SimRig(SimulatedSign(leds,
          imageWidth: 960,
          imageHeight: 640,
          ambient: hard ? 90 : 30,
          noise: hard ? 9 : 4,
          peak: hard ? 120 : 190,
          rotationDeg: hard ? 3 : 0,
          reflection: hard));

  @override
  Future<void> prepare() async {}

  @override
  GrayImage? backgroundFor(int shot) => null;

  @override
  Future<GrayImage> shoot(ScanPlan plan, ScanFrame frame, int shot) async {
    await Future<void>.delayed(delay);
    return sign.photo(plan.mask(frame), shot: shot);
  }

  @override
  Future<GrayImage> shootPattern(Uint8List rgb, List<bool> on, int shot) async {
    await Future<void>.delayed(delay);
    return sign.photo(on, shot: shot);
  }

  @override
  Future<void> finish() async {}
}
