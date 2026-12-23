import 'dart:math' as math;
import 'dart:typed_data';

import 'gray.dart';
import 'gray_image.dart';
import 'scan_plan.dart';

/// Where one LED was found in the photo.
class LedPoint {
  final int index;
  final double x;
  final double y;

  /// Number of photo pixels that voted for this LED.
  final int pixels;

  /// 0..1, how clearly the bits were read (worst bit of the LED).
  final double confidence;

  /// How many separate light spots shared this code (3 for WS2811 pixels).
  final int spots;

  /// true = not seen on the photos: placed between its strip neighbours
  /// ("completar").
  final bool guessed;

  const LedPoint(
    this.index,
    this.x,
    this.y, {
    required this.pixels,
    required this.confidence,
    this.spots = 1,
    this.guessed = false,
  });

  @override
  String toString() =>
      'LED $index @ (${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)})';
}

class DecodeSettings {
  /// Minimum brightness gain (full - dark) for a pixel to count as lit.
  /// If 0, a threshold is picked automatically (Otsu).
  final int minLit;

  /// A bit is only trusted when |pattern - inverse| is at least this share
  /// of the pixel's full-on brightness gain.
  final double minBitContrast;

  /// Light spots smaller than this (in pixels) are ignored as noise.
  final int minSpotPixels;

  /// Spots weaker than this share of the strongest spot with the same code
  /// are treated as reflections and dropped.
  final double reflectionRatio;

  const DecodeSettings({
    this.minLit = 0,
    this.minBitContrast = 0.35,
    this.minSpotPixels = 3,
    this.reflectionRatio = 0.25,
  });
}

class ScanResult {
  final int ledCount;
  final int imageWidth;
  final int imageHeight;
  final Map<int, LedPoint> found;

  /// Codes that were read but are >= ledCount (noise or a wrong LED count).
  final int invalidCodes;

  ScanResult(
    this.ledCount,
    this.imageWidth,
    this.imageHeight,
    this.found,
    this.invalidCodes,
  );

  List<int> get missing => [
    for (var i = 0; i < ledCount; i++)
      if (!found.containsKey(i)) i,
  ];

  double get foundRatio => found.length / ledCount;
}

/// Turns the scan photos into LED positions.
///
/// Works per pixel: every lit pixel reads its own Gray code from the
/// pattern/inverse pairs, so two LEDs whose glow touches still split
/// cleanly. Pixels with the same code are then grouped into spots.
class ScanDecoder {
  final ScanPlan plan;
  final DecodeSettings settings;

  ScanDecoder(this.plan, [this.settings = const DecodeSettings()]);

  /// [photos] must follow [ScanPlan.frames] order.
  ScanResult decode(List<GrayImage> photos) {
    if (photos.length != plan.photoCount) {
      throw ArgumentError(
        'expected ${plan.photoCount} photos, got ${photos.length}',
      );
    }
    final w = photos.first.width, h = photos.first.height;
    for (final p in photos) {
      if (p.width != w || p.height != h) {
        throw ArgumentError('all photos must have the same size');
      }
    }
    final dark = photos[0].data, full = photos[1].data;
    final n = w * h;

    // 1. Lit pixels.
    final gain = Int16List(n);
    for (var i = 0; i < n; i++) {
      final d = full[i] - dark[i];
      gain[i] = d > 0 ? d : 0;
    }
    final litThreshold = settings.minLit > 0
        ? settings.minLit
        : math.max(12, otsuThreshold(gain));

    // 2. Per-pixel code.
    final code = Int32List(n)..fillRange(0, n, -1);
    final conf = Float32List(n);
    for (var i = 0; i < n; i++) {
      final g = gain[i];
      if (g < litThreshold) continue;
      var gray = 0;
      var worst = 1.0;
      var ok = true;
      for (var b = 0; b < plan.bits; b++) {
        final pos = photos[2 + 2 * b].data[i];
        final neg = photos[3 + 2 * b].data[i];
        final c = (pos - neg) / g;
        final a = c.abs();
        if (a < settings.minBitContrast) {
          ok = false;
          break;
        }
        if (a < worst) worst = a;
        if (c > 0) gray |= 1 << b;
      }
      if (!ok) continue;
      code[i] = fromGray(gray);
      conf[i] = worst > 1 ? 1 : worst;
    }

    final (found, invalid) = ledsFromCodes(
      code: code,
      gain: gain,
      conf: conf,
      width: w,
      height: h,
      codeCount: plan.ledCount,
      settings: settings,
    );
    return ScanResult(plan.ledCount, w, h, found, invalid);
  }

  /// Brightness gain that best splits lit from dark pixels (Otsu).
  static int otsuThreshold(Int16List v) {
    final hist = List<int>.filled(256, 0);
    for (final x in v) {
      hist[x > 255 ? 255 : x]++;
    }
    final total = v.length;
    var sum = 0.0;
    for (var t = 0; t < 256; t++) {
      sum += t * hist[t];
    }
    var sumB = 0.0, wB = 0, best = 0.0, thr = 0;
    for (var t = 0; t < 256; t++) {
      wB += hist[t];
      if (wB == 0) continue;
      final wF = total - wB;
      if (wF == 0) break;
      sumB += t * hist[t];
      final mB = sumB / wB, mF = (sum - sumB) / wF;
      final between = wB * wF * (mB - mF) * (mB - mF);
      if (between > best) {
        best = between;
        thr = t;
      }
    }
    return thr + 1;
  }
}

/// Groups pixels that read the same code into light spots and makes one
/// point per code (steps shared by every scan kind).
///
/// [code] holds each pixel's code (-1 = none), [gain] its full-on
/// brightness gain and [conf] how clearly it was read. Codes >=
/// [codeCount] are counted as invalid. [ledOf] turns a code into the LED
/// number (identity when null).
(Map<int, LedPoint>, int) ledsFromCodes({
  required Int32List code,
  required Int16List gain,
  required Float32List conf,
  required int width,
  required int height,
  required int codeCount,
  DecodeSettings settings = const DecodeSettings(),
  int Function(int code)? ledOf,
}) {
  final w = width, h = height, n = w * h;
  // 3. Group same-code neighbours into spots (8-connected).
  final spotsByCode = <int, List<_Spot>>{};
  var invalid = 0;
  final seen = Uint8List(n);
  final stack = <int>[];
  for (var start = 0; start < n; start++) {
    final c = code[start];
    if (c < 0 || seen[start] == 1) continue;
    final spot = _Spot();
    seen[start] = 1;
    stack.add(start);
    while (stack.isNotEmpty) {
      final p = stack.removeLast();
      final px = p % w, py = p ~/ w;
      spot.add(px, py, gain[p].toDouble(), conf[p]);
      for (var dy = -1; dy <= 1; dy++) {
        final y = py + dy;
        if (y < 0 || y >= h) continue;
        for (var dx = -1; dx <= 1; dx++) {
          final x = px + dx;
          if (x < 0 || x >= w || (dx == 0 && dy == 0)) continue;
          final q = y * w + x;
          if (seen[q] == 0 && code[q] == c) {
            seen[q] = 1;
            stack.add(q);
          }
        }
      }
    }
    if (spot.count < settings.minSpotPixels) continue;
    if (c >= codeCount) {
      invalid++;
      continue;
    }
    (spotsByCode[c] ??= []).add(spot);
  }

  // 4. One point per LED. Drop weak reflections, merge the rest
  //    (WS2811 = 3 LEDs on one code).
  final found = <int, LedPoint>{};
  spotsByCode.forEach((c, spots) {
    final strongest = spots.map((s) => s.weight).reduce(math.max);
    final keep = spots.where(
      (s) => s.weight >= strongest * settings.reflectionRatio,
    );
    var sw = 0.0, sx = 0.0, sy = 0.0, px = 0, k = 0;
    var cf = 1.0;
    for (final s in keep) {
      sw += s.weight;
      sx += s.sx;
      sy += s.sy;
      px += s.count;
      if (s.minConf < cf) cf = s.minConf;
      k++;
    }
    final led = ledOf == null ? c : ledOf(c);
    found[led] = LedPoint(
      led,
      sx / sw,
      sy / sw,
      pixels: px,
      confidence: cf,
      spots: k,
    );
  });
  return (found, invalid);
}

class _Spot {
  int count = 0;
  double weight = 0, sx = 0, sy = 0, minConf = 1;
  void add(int x, int y, double wgt, double c) {
    count++;
    weight += wgt;
    sx += x * wgt;
    sy += y * wgt;
    if (c < minConf) minConf = c;
  }
}
