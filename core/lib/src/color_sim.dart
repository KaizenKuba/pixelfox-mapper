import 'dart:math' as math;
import 'dart:typed_data';

import 'color_image.dart';

/// A fake colour camera looking at a fake sign, for testing scans in the
/// conditions that break them: a lit workshop, LEDs that burn out to
/// white on the photo, and a phone held in the hand.
///
/// Light is added per colour channel; [exposure] scales everything (the
/// camera's exposure), channels over 255 spill into the other two
/// ([bloom]) before clipping, as phone sensors do.
class SimulatedColorSign {
  /// LED positions on the photo, in pixels.
  final List<math.Point<double>> leds;
  final int width;
  final int height;

  /// Glow radius of a LED (Gaussian sigma, pixels).
  final double glow;

  /// Light of a LED driven at 255, before [exposure].
  final double ledPeak;

  /// Room light before [exposure] (warm white, with a wall texture).
  final double ambient;

  /// Camera exposure: 1 = as set; lower = darker photo.
  final double exposure;

  /// Share of an overflowing channel that spills into the others.
  final double bloom;

  /// Camera noise (sigma, 0..255 units).
  final double noise;

  /// Hand shake: random offset of every photo (sigma, pixels).
  final double shake;

  /// Lens glare: a wide, weak halo around every LED ([halo] share of the
  /// LED light, spread over [haloSigma] pixels). Bright LEDs blur into
  /// each other through it.
  final double halo;
  final double haloSigma;

  /// Mains flicker of the room lamps: the room light changes by up to
  /// this share from photo to photo, in bands (rolling shutter).
  final double flicker;

  final int seed;

  late final Float32List _room = _makeRoom();

  SimulatedColorSign(
    this.leds, {
    this.width = 640,
    this.height = 400,
    this.glow = 1.6,
    this.ledPeak = 200,
    this.ambient = 4,
    this.exposure = 1,
    this.bloom = 0.35,
    this.noise = 3,
    this.shake = 0,
    this.halo = 0,
    this.haloSigma = 6,
    this.flicker = 0,
    this.seed = 1,
  });

  /// Room brightness per pixel (smooth stripes and blobs, 0.4..1.6).
  Float32List _makeRoom() {
    final r = math.Random(seed * 31 + 7);
    final out = Float32List(width * height);
    final fx = 0.01 + r.nextDouble() * 0.03, fy = 0.01 + r.nextDouble() * 0.03;
    final px = r.nextDouble() * 6, py = r.nextDouble() * 6;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        out[y * width + x] =
            1 + 0.35 * math.sin(x * fx + px) + 0.25 * math.sin(y * fy + py);
      }
    }
    return out;
  }

  /// The photo with every LED showing [rgb] (3 bytes per LED).
  ColorImage photo(Uint8List rgb, {int shot = 0}) =>
      ColorImage.fromRgb(width, height, photoRgb(rgb, shot: shot));

  /// Interleaved RGB bytes of the photo.
  Uint8List photoRgb(Uint8List rgb, {int shot = 0}) {
    final w = width, h = height, n = w * h;
    final rnd = math.Random(seed * 7919 + shot * 104729);
    double gauss() =>
        (rnd.nextDouble() + rnd.nextDouble() + rnd.nextDouble() - 1.5) * 1.41;
    final ox = shake * gauss(), oy = shake * gauss();
    final acc = Float32List(n * 3);
    const warm = [1.0, 0.86, 0.66];
    final fl = flicker * (2 * rnd.nextDouble() - 1);
    final phase = rnd.nextDouble() * 6;
    for (var i = 0; i < n; i++) {
      final band = 1 + fl * math.sin((i ~/ w) * 0.05 + phase);
      final a = ambient * _room[i] * band;
      acc[i * 3] = a * warm[0];
      acc[i * 3 + 1] = a * warm[1];
      acc[i * 3 + 2] = a * warm[2];
    }
    final rad = math.max((glow * 4).ceil(), halo > 0 ? (haloSigma * 3).ceil() : 0);
    final inv = 1 / (2 * glow * glow);
    final hinv = 1 / (2 * haloSigma * haloSigma);
    for (var k = 0; k < leds.length && k * 3 + 2 < rgb.length; k++) {
      final cr = rgb[k * 3] / 255, cg = rgb[k * 3 + 1] / 255, cb = rgb[k * 3 + 2] / 255;
      if (cr == 0 && cg == 0 && cb == 0) continue;
      // Sensor colour filters overlap: a pure colour also reaches the
      // other channels a little.
      final lr = ledPeak * (cr + 0.06 * cg + 0.02 * cb);
      final lg = ledPeak * (cg + 0.10 * cr + 0.12 * cb);
      final lb = ledPeak * (cb + 0.10 * cg + 0.01 * cr);
      final x = leds[k].x + ox, y = leds[k].y + oy;
      final x0 = math.max(0, x.floor() - rad), x1 = math.min(w - 1, x.ceil() + rad);
      final y0 = math.max(0, y.floor() - rad), y1 = math.min(h - 1, y.ceil() + rad);
      for (var py = y0; py <= y1; py++) {
        final dy = py - y;
        for (var px = x0; px <= x1; px++) {
          final dx = px - x;
          final r2 = dx * dx + dy * dy;
          final g = math.exp(-r2 * inv) + (halo > 0 ? halo * math.exp(-r2 * hinv) : 0);
          final j = (py * w + px) * 3;
          acc[j] += lr * g;
          acc[j + 1] += lg * g;
          acc[j + 2] += lb * g;
        }
      }
    }
    final out = Uint8List(n * 3);
    for (var i = 0; i < n; i++) {
      var r = acc[i * 3] * exposure, g = acc[i * 3 + 1] * exposure, b = acc[i * 3 + 2] * exposure;
      final spill = (math.max(0, r - 255) + math.max(0, g - 255) + math.max(0, b - 255)) * bloom;
      r += spill;
      g += spill;
      b += spill;
      out[i * 3] = _c(r + noise * gauss());
      out[i * 3 + 1] = _c(g + noise * gauss());
      out[i * 3 + 2] = _c(b + noise * gauss());
    }
    return out;
  }

  static int _c(double v) => v < 0 ? 0 : (v > 255 ? 255 : v.round());
}
