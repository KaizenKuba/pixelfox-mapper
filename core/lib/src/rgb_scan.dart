import 'dart:math' as math;
import 'dart:typed_data';

import 'color_image.dart';
import 'decoder.dart';

/// Colour-coded scan: every LED is lit in every photo, red, green or
/// blue, and its number is read from the sequence of colours (a base-3
/// number) plus one check colour.
///
/// Compared with the on/off scan it needs about half the photos (190
/// LEDs: 8 instead of 18), works with the room light on (it reads colour,
/// not brightness) and a LED whose colours were misread is dropped by the
/// check colour instead of landing in the wrong place.
///
/// Photo order: dark, all green, the digit photos, the check photo.
class RgbScanPlan {
  /// The strip LEDs this scan reads, in code order. Code k is LED
  /// [leds][k]. A full scan reads 0..n-1; "scan only the missing ones"
  /// reads just those.
  final List<int> leds;

  /// LEDs on the strip (the rest of the strip stays dark).
  final int stripLength;

  /// Number of colour digits (without the check digit).
  final int digits;

  RgbScanPlan._(this.leds, this.stripLength, this.digits);

  /// All [ledCount] LEDs of the strip.
  factory RgbScanPlan(int ledCount) =>
      RgbScanPlan.only(List<int>.generate(ledCount, (i) => i), ledCount);

  /// Only [leds] of a strip of [stripLength] LEDs.
  factory RgbScanPlan.only(List<int> leds, int stripLength) {
    if (leds.isEmpty) throw ArgumentError('no LEDs to scan');
    for (final i in leds) {
      if (i < 0 || i >= stripLength) {
        throw RangeError.range(i, 0, stripLength - 1, 'led');
      }
    }
    return RgbScanPlan._(List.unmodifiable(leds), stripLength, digitsFor(leds.length));
  }

  /// Base-3 digits needed for [count] codes (at least 1).
  static int digitsFor(int count) {
    var d = 1, cap = 3;
    while (cap < count) {
      d++;
      cap *= 3;
    }
    return d;
  }

  int get codeCount => leds.length;

  /// dark + all green + digits + check.
  int get photoCount => digits + 3;

  /// Digit [d] (0 = lowest) of code [k].
  static int digitOf(int k, int d) {
    var x = k;
    for (var i = 0; i < d; i++) {
      x ~/= 3;
    }
    return x % 3;
  }

  /// The check colour of a code: weighted sum of its digits (weights 1,
  /// 2, 1, 2, ...), so any single wrong colour changes it.
  static int checkOf(List<int> digits) {
    var s = 0;
    for (var i = 0; i < digits.length; i++) {
      s += digits[i] * (i.isEven ? 1 : 2);
    }
    return s % 3;
  }

  /// Colour (0 red, 1 green, 2 blue, -1 off) of code [k] in photo [photo].
  int colourOf(int photo, int k) {
    if (photo == 0) return -1;
    if (photo == 1) return 1;
    final d = photo - 2;
    if (d < digits) return digitOf(k, d);
    return checkOf([for (var i = 0; i < digits; i++) digitOf(k, i)]);
  }

  /// RGB bytes (3 per strip LED) for photo [photo]. [level] is the scan
  /// brightness (0..255).
  Uint8List rgb(int photo, {int level = 120}) {
    final out = Uint8List(stripLength * 3);
    for (var k = 0; k < leds.length; k++) {
      final c = colourOf(photo, k);
      if (c >= 0) out[leds[k] * 3 + c] = level;
    }
    return out;
  }

  /// On/off mask of photo [photo] (for the simulator): every scanned LED
  /// is on except in the dark photo.
  List<bool> mask(int photo) {
    final on = List<bool>.filled(stripLength, false);
    if (photo == 0) return on;
    for (final i in leds) {
      on[i] = true;
    }
    return on;
  }
}

/// Settings of the colour decode.
class RgbDecodeSettings {
  /// Smallest colour change (U/V units) that counts as a colour.
  final int minChroma;

  /// A pixel's colour is trusted only if it is this much closer (cosine)
  /// to its colour than to the next best.
  final double minMargin;

  final DecodeSettings spots;

  const RgbDecodeSettings({
    this.minChroma = 6,
    this.minMargin = 0.15,
    this.spots = const DecodeSettings(),
  });
}

/// The colour directions (in the U/V plane) found on the photos, for
/// the scan report.
class RgbCalibration {
  final List<(double, double)> centres;
  const RgbCalibration(this.centres);

  Map<String, Object> toJson() => {
        for (var c = 0; c < 3; c++)
          ['red', 'green', 'blue'][c]: [
            double.parse(centres[c].$1.toStringAsFixed(3)),
            double.parse(centres[c].$2.toStringAsFixed(3)),
          ],
      };
}

/// The result of a colour scan with what the decoder saw.
class RgbScanOutcome {
  final ScanResult result;
  final int litThreshold;
  final int litPixels;

  /// Pixels dropped because their colours failed the check colour.
  final int checkFailures;
  final RgbCalibration calibration;

  /// How far each colour photo had moved (photo pixels), for the report.
  final List<(int, int)> shifts;

  const RgbScanOutcome(this.result, this.litThreshold, this.litPixels,
      this.checkFailures, this.calibration, this.shifts);
}

/// Reads LED positions from the photos of an [RgbScanPlan].
class RgbScanDecoder {
  final RgbScanPlan plan;
  final RgbDecodeSettings settings;

  RgbScanDecoder(this.plan, [this.settings = const RgbDecodeSettings()]);

  /// Ideal U/V directions of red, green and blue LEDs (BT.601).
  static const _ideal = [(-0.32, 0.95), (-0.62, -0.78), (0.99, -0.16)];

  /// [photos] must follow the plan's photo order.
  RgbScanOutcome decode(List<ColorImage> photos) {
    if (photos.length != plan.photoCount) {
      throw ArgumentError('expected ${plan.photoCount} photos, got ${photos.length}');
    }
    final w = photos.first.width, h = photos.first.height;
    for (final p in photos) {
      if (p.width != w || p.height != h) {
        throw ArgumentError('all photos must have the same size');
      }
    }
    final n = w * h;
    final dark = photos[0], full = photos[1];
    final gain = Int16List(n);
    for (var i = 0; i < n; i++) {
      final d = full.y[i] - dark.y[i];
      gain[i] = d > 0 ? d : 0;
    }
    final thr = settings.spots.minLit > 0
        ? settings.spots.minLit
        : math.max(12, ScanDecoder.otsuThreshold(gain));
    final lit = <int>[];
    for (var i = 0; i < n; i++) {
      if (gain[i] >= thr) lit.add(i);
    }
    final colourPhotos = photos.sublist(2);
    // A phone in the hand moves a little between photos. Every colour
    // photo has all LEDs lit, so it can be lined up with the all-green
    // one first.
    final shifts = [for (final p in colourPhotos) _shiftOf(p, dark, lit, w, h)];
    final centres = _calibrate(lit, dark, colourPhotos, shifts, w, h);

    final code = Int32List(n)..fillRange(0, n, -1);
    final conf = Float32List(n);
    var checkFailures = 0;
    final digits = List<int>.filled(plan.digits, 0);
    for (final i in lit) {
      var worst = 1.0;
      var ok = true;
      var check = -1;
      for (var f = 0; f < colourPhotos.length; f++) {
        final j = _moved(i, shifts[f], w, h);
        final (c, margin) = j < 0 ? (-1, 0.0) : _classify(colourPhotos[f], dark, j, centres);
        if (c < 0) {
          ok = false;
          break;
        }
        if (margin < worst) worst = margin;
        if (f < plan.digits) {
          digits[f] = c;
        } else {
          check = c;
        }
      }
      if (!ok) continue;
      if (RgbScanPlan.checkOf(digits) != check) {
        checkFailures++;
        continue;
      }
      var k = 0;
      for (var d = plan.digits - 1; d >= 0; d--) {
        k = k * 3 + digits[d];
      }
      code[i] = k;
      conf[i] = worst;
    }
    final (found, invalid) = ledsFromCodes(
      code: code,
      gain: gain,
      conf: conf,
      width: w,
      height: h,
      codeCount: plan.codeCount,
      settings: settings.spots,
      ledOf: (k) => plan.leds[k],
    );
    final result = ScanResult(plan.stripLength, w, h, found, invalid);
    return RgbScanOutcome(
        result, thr, lit.length, checkFailures, RgbCalibration(centres), shifts);
  }

  /// Largest hand movement the decoder lines up, in photo pixels.
  static const maxShift = 6;

  /// Index of pixel [i] moved by [s], or -1 when it falls off the photo.
  static int _moved(int i, (int, int) s, int w, int h) {
    if (s.$1 == 0 && s.$2 == 0) return i;
    final x = i % w + s.$1, y = i ~/ w + s.$2;
    if (x < 0 || y < 0 || x >= w || y >= h) return -1;
    return y * w + x;
  }

  /// How far [photo] moved against the all-green photo: the shift that
  /// puts the most LED light on the pixels that were lit there.
  (int, int) _shiftOf(ColorImage photo, ColorImage dark, List<int> lit, int w, int h) {
    if (lit.isEmpty) return (0, 0);
    final step = math.max(1, lit.length ~/ 3000);
    var best = -1 << 62;
    var bs = (0, 0);
    for (var dy = -maxShift; dy <= maxShift; dy++) {
      for (var dx = -maxShift; dx <= maxShift; dx++) {
        var sum = 0;
        for (var k = 0; k < lit.length; k += step) {
          final j = _moved(lit[k], (dx, dy), w, h);
          if (j >= 0) sum += photo.y[j] - dark.y[j];
        }
        // Prefer no movement on a tie.
        final score = sum * 64 - (dx.abs() + dy.abs());
        if (score > best) {
          best = score;
          bs = (dx, dy);
        }
      }
    }
    return bs;
  }

  /// (colour, margin) of pixel [i] in [photo]; colour -1 = unreadable.
  (int, double) _classify(ColorImage photo, ColorImage dark, int i, List<(double, double)> centres) {
    final du = (photo.u[i] - dark.u[i]).toDouble();
    final dv = (photo.v[i] - dark.v[i]).toDouble();
    final m = math.sqrt(du * du + dv * dv);
    if (m < settings.minChroma) return (-1, 0);
    final x = du / m, y = dv / m;
    var best = -2.0, second = -2.0, bc = -1;
    for (var c = 0; c < 3; c++) {
      final s = x * centres[c].$1 + y * centres[c].$2;
      if (s > best) {
        second = best;
        best = s;
        bc = c;
      } else if (s > second) {
        second = s;
      }
    }
    final margin = best - second;
    if (margin < settings.minMargin) return (-1, margin);
    return (bc, margin > 1 ? 1 : margin);
  }

  /// Finds the real red / green / blue directions of this camera (white
  /// balance turns them a little): a few rounds of k-means over the lit
  /// pixels' colour changes, starting from the ideal directions.
  List<(double, double)> _calibrate(List<int> lit, ColorImage dark,
      List<ColorImage> photos, List<(int, int)> shifts, int w, int h) {
    var centres = List<(double, double)>.of(_ideal);
    if (lit.isEmpty) return centres;
    final step = math.max(1, lit.length ~/ 4000);
    final xs = <double>[], ys = <double>[];
    for (var f = 0; f < photos.length; f++) {
      final p = photos[f];
      for (var j = 0; j < lit.length; j += step) {
        final i = _moved(lit[j], shifts[f], w, h);
        if (i < 0) continue;
        final du = (p.u[i] - dark.u[i]).toDouble(), dv = (p.v[i] - dark.v[i]).toDouble();
        final m = math.sqrt(du * du + dv * dv);
        if (m < settings.minChroma) continue;
        xs.add(du / m);
        ys.add(dv / m);
      }
    }
    for (var round = 0; round < 5; round++) {
      final sx = List<double>.filled(3, 0), sy = List<double>.filled(3, 0);
      final cnt = List<int>.filled(3, 0);
      for (var k = 0; k < xs.length; k++) {
        var best = -2.0, bc = 0;
        for (var c = 0; c < 3; c++) {
          final s = xs[k] * centres[c].$1 + ys[k] * centres[c].$2;
          if (s > best) {
            best = s;
            bc = c;
          }
        }
        sx[bc] += xs[k];
        sy[bc] += ys[k];
        cnt[bc]++;
      }
      centres = [
        for (var c = 0; c < 3; c++)
          if (cnt[c] == 0)
            centres[c]
          else
            _unit(sx[c], sy[c], centres[c]),
      ];
    }
    return centres;
  }

  static (double, double) _unit(double x, double y, (double, double) fallback) {
    final m = math.sqrt(x * x + y * y);
    return m < 1e-9 ? fallback : (x / m, y / m);
  }
}

/// LED light of the colour scan (of 255): bright dots, not white ones.
const int scanLevelMax = 120;

/// Dimmest LED light the scan goes down to.
const int scanLevelMin = 50;

/// Share of burnt-out dot pixels above which the LEDs are dimmed.
const double scanBurntLimit = 0.10;

/// LED light for the next preview frame. When the camera is already at
/// its darkest ([sliderAtMin]) and the dots still come out partly white,
/// the colours mix up (Mamfred's A34 at -2 EV: 13 % burnt in the preview,
/// up to 22 % in the scan photos), so the sign shows them dimmer, a step
/// at a time, never below [scanLevelMin].
int nextScanLevel(int level, PreviewCheck c, {required bool sliderAtMin}) {
  if (!sliderAtMin || c.burnt <= scanBurntLimit || level <= scanLevelMin) return level;
  return math.max(scanLevelMin, (level * 0.75).round());
}

/// What the camera sees before a colour scan, while the sign shows all
/// green: how many green light spots, how bright the room is and how many
/// spot pixels are burnt out. Drives the live counter of the preparation
/// screen ("veo 187 puntos").
class PreviewCheck {
  final int spots;

  /// Average brightness of the photo (0..255): above ~40 the room is
  /// still too bright on the photo.
  final double room;

  /// Share of the spot pixels where a colour channel is at 250+.
  final double burnt;

  const PreviewCheck(this.spots, this.room, this.burnt);

  /// The room is dark enough on the photo for a clean scan.
  bool get roomDark => room < 40;

  /// LEDs are so strong on the photo that colours get lost.
  bool get tooBright => burnt > 0.25;

  /// Counts the green spots of [p] (4-connected, at least [minPixels]).
  factory PreviewCheck.of(ColorImage p, {int minGreen = 30, int minPixels = 2}) {
    final w = p.width, h = p.height, n = w * h;
    final mask = Uint8List(n);
    var sum = 0;
    for (var i = 0; i < n; i++) {
      sum += p.y[i];
      final g = (128 - p.u[i]) + (128 - p.v[i]);
      // Burnt-out green turns white-ish: count it as a spot by brightness.
      if (g >= minGreen || p.y[i] >= 245) mask[i] = 1;
    }
    var spots = 0, spotPx = 0, hot = 0;
    final stack = <int>[];
    for (var s = 0; s < n; s++) {
      if (mask[s] != 1) continue;
      mask[s] = 2;
      stack.add(s);
      var size = 0, hotHere = 0;
      while (stack.isNotEmpty) {
        final i = stack.removeLast();
        size++;
        final yy = p.y[i], du = p.u[i] - 128, dv = p.v[i] - 128;
        if (yy + 1.402 * dv >= 250 || yy - 0.344 * du - 0.714 * dv >= 250 || yy + 1.772 * du >= 250) {
          hotHere++;
        }
        final x = i % w;
        if (x > 0 && mask[i - 1] == 1) {
          mask[i - 1] = 2;
          stack.add(i - 1);
        }
        if (x < w - 1 && mask[i + 1] == 1) {
          mask[i + 1] = 2;
          stack.add(i + 1);
        }
        if (i >= w && mask[i - w] == 1) {
          mask[i - w] = 2;
          stack.add(i - w);
        }
        if (i + w < n && mask[i + w] == 1) {
          mask[i + w] = 2;
          stack.add(i + w);
        }
      }
      if (size >= minPixels) {
        spots++;
        spotPx += size;
        hot += hotHere;
      }
    }
    return PreviewCheck(spots, sum / n, spotPx == 0 ? 0 : hot / spotPx);
  }
}
