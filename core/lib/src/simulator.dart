import 'dart:math' as math;
import 'dart:typed_data';

import 'gray_image.dart';

/// A fake camera looking at a fake sign. Lets us test the whole scan on
/// the PC before any real LED is wired.
class SimulatedSign {
  /// LED positions in sign units (any scale).
  final List<math.Point<double>> leds;

  final int imageWidth;
  final int imageHeight;

  /// Glow radius of one LED on the photo, in pixels (Gaussian sigma).
  final double glow;

  /// Peak brightness gain of a lit LED (0..255).
  final double peak;

  /// Room light level and camera noise.
  final double ambient;
  final double noise;

  /// Camera tilt in degrees (the photo is not perfectly straight).
  final double rotationDeg;

  /// WS2811 12 V: one pixel = 3 LEDs in a row, [subSpacing] px apart.
  final int ledsPerPixel;
  final double subSpacing;

  /// LEDs that are broken (never light).
  final Set<int> dead;

  /// Adds a weak mirror image of every lit LED (shop window glass).
  final bool reflection;

  final int seed;

  /// Part of the sign the camera frames (sign units); null = all of it.
  /// LEDs outside fall off the photo, like a close-up of one letter.
  final math.Rectangle<double>? view;

  late final List<List<math.Point<double>>> _spots = _place();

  SimulatedSign(
    this.leds, {
    this.imageWidth = 1200,
    this.imageHeight = 800,
    this.glow = 1.6,
    this.peak = 190,
    this.ambient = 30,
    this.noise = 4,
    this.rotationDeg = 0,
    this.ledsPerPixel = 1,
    this.subSpacing = 3,
    this.dead = const {},
    this.reflection = false,
    this.seed = 1,
    this.view,
  });

  /// Where each LED lands on the photo (centre of its spots).
  List<math.Point<double>> get expected => [
        for (final s in _spots)
          math.Point(
            s.map((p) => p.x).reduce((a, b) => a + b) / s.length,
            s.map((p) => p.y).reduce((a, b) => a + b) / s.length,
          )
      ];

  List<List<math.Point<double>>> _place() {
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    for (final p in leds) {
      minX = math.min(minX, p.x);
      minY = math.min(minY, p.y);
      maxX = math.max(maxX, p.x);
      maxY = math.max(maxY, p.y);
    }
    final v = view;
    if (v != null) {
      minX = v.left;
      minY = v.top;
      maxX = v.right;
      maxY = v.bottom;
    }
    final margin = 0.08;
    final sx = imageWidth * (1 - 2 * margin) / math.max(1e-9, maxX - minX);
    final sy = imageHeight * (1 - 2 * margin) / math.max(1e-9, maxY - minY);
    final s = math.min(sx, sy);
    final cx = (minX + maxX) / 2, cy = (minY + maxY) / 2;
    final a = rotationDeg * math.pi / 180;
    final ca = math.cos(a), sa = math.sin(a);
    final out = <List<math.Point<double>>>[];
    for (var i = 0; i < leds.length; i++) {
      final dx = (leds[i].x - cx) * s, dy = (leds[i].y - cy) * s;
      final x = imageWidth / 2 + dx * ca - dy * sa;
      final y = imageHeight / 2 + dx * sa + dy * ca;
      // Sub-LEDs run along the strip direction (towards the next LED).
      final j = i + 1 < leds.length ? i + 1 : i - 1;
      var ux = 1.0, uy = 0.0;
      if (j >= 0) {
        final ddx = leds[j].x - leds[i].x, ddy = leds[j].y - leds[i].y;
        final l = math.sqrt(ddx * ddx + ddy * ddy);
        if (l > 0) {
          ux = (ddx * ca - ddy * sa) / l;
          uy = (ddx * sa + ddy * ca) / l;
        }
      }
      final spots = <math.Point<double>>[];
      for (var k = 0; k < ledsPerPixel; k++) {
        final o = (k - (ledsPerPixel - 1) / 2) * subSpacing;
        spots.add(math.Point(x + ux * o, y + uy * o));
      }
      out.add(spots);
    }
    return out;
  }

  /// The photo the camera would take with [on] LEDs lit.
  GrayImage photo(List<bool> on, {int shot = 0}) {
    final w = imageWidth, h = imageHeight;
    final acc = Float32List(w * h)..fillRange(0, w * h, ambient);
    final r = (glow * 3).ceil();
    final inv = 1 / (2 * glow * glow);
    void splat(double x, double y, double amp) {
      final x0 = math.max(0, x.floor() - r), x1 = math.min(w - 1, x.ceil() + r);
      final y0 = math.max(0, y.floor() - r), y1 = math.min(h - 1, y.ceil() + r);
      for (var py = y0; py <= y1; py++) {
        final dy = py - y;
        for (var px = x0; px <= x1; px++) {
          final dx = px - x;
          acc[py * w + px] += amp * math.exp(-(dx * dx + dy * dy) * inv);
        }
      }
    }

    for (var i = 0; i < _spots.length && i < on.length; i++) {
      if (!on[i] || dead.contains(i)) continue;
      for (final p in _spots[i]) {
        splat(p.x, p.y, peak);
        if (reflection) splat(w - p.x, p.y + 6, peak * 0.12);
      }
    }
    final rnd = math.Random(seed * 7919 + shot);
    final out = Uint8List(w * h);
    for (var i = 0; i < out.length; i++) {
      // Cheap approx. Gaussian noise (sum of 3 uniforms).
      final n = (rnd.nextDouble() + rnd.nextDouble() + rnd.nextDouble() - 1.5) *
          noise *
          1.4;
      final v = acc[i] + n;
      out[i] = v < 0 ? 0 : (v > 255 ? 255 : v.round());
    }
    return GrayImage(w, h, out);
  }
}
