import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'studio.dart';

/// Draws a show as video frames: the LEDs glowing in their colours, on the
/// scan photo (darkened like at night) or on black. Pure Dart, so it can
/// run in a background isolate.
class ShowVideo {
  /// Below this sum of R+G+B a LED counts as off.
  static const int _offLevel = 6;

  /// How dark the photo gets behind the lit LEDs (0 = black, 1 = as is).
  static const double _photoLight = 0.35;

  final int width;
  final int height;
  final List<math.Point<int>?> _leds;
  final int _radius;
  final img.Image _background;

  ShowVideo._(this.width, this.height, this._leds, this._radius, this._background);

  /// Frames for [map], at most [maxWidth] pixels wide (sizes are even, as
  /// video encoders need). Throws [StateError] when no LED has a position.
  factory ShowVideo.of(SignMap map, {int maxWidth = 720}) {
    final photo = map.photo != null && map.photoLeds != null ? img.decodeImage(map.photo!) : null;
    final pts = photo != null ? map.photoLeds! : map.leds;
    final lit = pts.whereType<math.Point<double>>().toList();
    if (lit.isEmpty) throw StateError('No LED positions');

    double minX, minY, maxX, maxY;
    if (photo != null) {
      minX = 0;
      minY = 0;
      maxX = photo.width.toDouble();
      maxY = photo.height.toDouble();
    } else {
      minX = lit.map((p) => p.x).reduce(math.min);
      minY = lit.map((p) => p.y).reduce(math.min);
      maxX = lit.map((p) => p.x).reduce(math.max);
      maxY = lit.map((p) => p.y).reduce(math.max);
      final pad = math.max(maxX - minX, maxY - minY) * 0.06 + 1;
      minX -= pad;
      minY -= pad;
      maxX += pad;
      maxY += pad;
    }
    final w = maxX - minX, h = maxY - minY;
    final scale = math.min(maxWidth / w, 1.0e6);
    final width = _even(w * scale), height = _even(h * scale);
    final s = math.min(width / w, height / h);
    final leds = [
      for (final p in pts) p == null ? null : math.Point(((p.x - minX) * s).round(), ((p.y - minY) * s).round()),
    ];
    final spacing = math.sqrt(w * h / lit.length) * s;
    final radius = math.max(1, math.min(9, (spacing * 0.22).round()));

    final bg = photo != null
        ? img.adjustColor(img.copyResize(photo, width: width, height: height), brightness: _photoLight)
        : (img.Image(width: width, height: height)..clear(img.ColorRgb8(8, 8, 10)));
    return ShowVideo._(width, height, leds, radius, bg);
  }

  static int _even(double v) => math.max(2, (v.round() ~/ 2) * 2);

  /// Pixel position of LED [i] in the frame.
  math.Point<int> ledAt(int i) => _leds[i]!;

  /// One frame from the LED colours (RGB bytes, LED by LED).
  img.Image frame(Uint8List rgb) {
    final f = img.Image.from(_background);
    final dim = img.ColorRgba8(255, 255, 255, 30);
    for (var i = 0; i < _leds.length; i++) {
      final p = _leds[i];
      if (p == null) continue;
      if (i * 3 + 2 >= rgb.length || rgb[i * 3] + rgb[i * 3 + 1] + rgb[i * 3 + 2] < _offLevel) {
        img.fillCircle(f, x: p.x, y: p.y, radius: math.max(1, _radius ~/ 2), color: dim);
        continue;
      }
      final r = rgb[i * 3], g = rgb[i * 3 + 1], b = rgb[i * 3 + 2];
      img.fillCircle(f, x: p.x, y: p.y, radius: _radius * 3, color: img.ColorRgba8(r, g, b, 40));
      img.fillCircle(f, x: p.x, y: p.y, radius: _radius * 2, color: img.ColorRgba8(r, g, b, 70));
      img.fillCircle(f, x: p.x, y: p.y, radius: _radius, color: img.ColorRgb8(r, g, b), antialias: true);
    }
    return f;
  }

  /// Animated GIF that loops (plays on any phone; WhatsApp turns it into a
  /// video). [frames] = LED colours per frame.
  Uint8List gif(List<Uint8List> frames, {int fps = 15}) {
    final enc = img.GifEncoder(delay: (100 / fps).round(), repeat: 0, dither: img.DitherKernel.none);
    for (final rgb in frames) {
      enc.addFrame(frame(rgb));
    }
    return enc.finish() ?? Uint8List(0);
  }

  /// PNG of one frame (for video tools such as ffmpeg).
  Uint8List png(Uint8List rgb) => img.encodePng(frame(rgb), level: 1);
}
