import 'dart:math' as math;
import 'dart:typed_data';

import 'decoder.dart';
import 'gray_image.dart';

/// Scan by parts, for signs too big for one photo (letters of a metre or
/// more): every part (a letter, the logo...) is scanned close up on its
/// own, then one photo from far away shows where each part sits on the
/// sign, and the parts are put together into one map. Each part also
/// becomes an LED group for the studio.
///
/// Parts follow the strip: part 1 = the first LEDs, part 2 = the next...
class ScanPart {
  final String name;

  /// First strip LED of the part and how many LEDs it has.
  final int first;
  final int count;

  const ScanPart(this.name, this.first, this.count);

  int get last => first + count - 1;

  /// Parts one after another along the strip, from their LED counts.
  static List<ScanPart> fromCounts(List<String> names, List<int> counts) {
    final out = <ScanPart>[];
    var at = 0;
    for (var i = 0; i < counts.length; i++) {
      out.add(ScanPart(i < names.length && names[i].trim().isNotEmpty ? names[i].trim() : 'Parte ${i + 1}', at,
          counts[i]));
      at += counts[i];
    }
    return out;
  }

  Map<String, dynamic> toJson() => {'name': name, 'first': first, 'count': count};

  factory ScanPart.fromJson(Map<String, dynamic> j) =>
      ScanPart('${j['name'] ?? ''}', (j['first'] as num).toInt(), (j['count'] as num).toInt());
}

/// The photos from far away: dark, everything on, then each part alone.
class OverviewPlan {
  final int stripLength;
  final List<ScanPart> parts;

  const OverviewPlan(this.stripLength, this.parts);

  int get photoCount => 2 + parts.length;

  /// Which LEDs are on in photo [shot].
  List<bool> mask(int shot) => List<bool>.generate(stripLength, (i) {
        if (shot == 0) return false;
        if (shot == 1) return true;
        final p = parts[shot - 2];
        return i >= p.first && i <= p.last;
      }, growable: false);

  /// RGB bytes for photo [shot] (dimmer than the scan: many LEDs at once).
  Uint8List rgb(int shot, {int level = 120}) {
    final m = mask(shot);
    final out = Uint8List(stripLength * 3);
    for (var i = 0; i < stripLength; i++) {
      if (m[i]) out[i * 3] = out[i * 3 + 1] = out[i * 3 + 2] = level;
    }
    return out;
  }
}

/// Where the lit LEDs are on [lit] compared with [dark]: the box around
/// the bright cores (glow left out), or null when nothing lit up.
math.Rectangle<double>? litBox(GrayImage dark, GrayImage lit) {
  final w = lit.width, h = lit.height, n = w * h;
  final d = Uint8List(n);
  final hist = List<int>.filled(256, 0);
  for (var i = 0; i < n; i++) {
    final v = lit.data[i] - dark.data[i];
    final c = v < 0 ? 0 : v;
    d[i] = c;
    hist[c]++;
  }
  // Brightest 0.1 % of the photo = the LED cores; keep pixels over half of it.
  var top = 255, seen = 0;
  while (top > 0 && seen + hist[top] < n * 0.001) {
    seen += hist[top];
    top--;
  }
  final thr = math.max(20, top ~/ 2);
  final xs = <int>[], ys = <int>[];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (d[y * w + x] >= thr) {
        xs.add(x);
        ys.add(y);
      }
    }
  }
  if (xs.length < 4) return null;
  xs.sort();
  ys.sort();
  double pick(List<int> v, double q) => v[(q * (v.length - 1)).round()].toDouble();
  final l = pick(xs, 0.003), r = pick(xs, 0.997), t = pick(ys, 0.003), b = pick(ys, 0.997);
  return math.Rectangle(l, t, math.max(1, r - l), math.max(1, b - t));
}

/// Hand correction of one part on the overview (move in photo pixels,
/// grow / shrink).
class PartAdjust {
  double dx, dy, scale;
  PartAdjust({this.dx = 0, this.dy = 0, this.scale = 1});
}

/// Puts the parts together: every part's close-up points are scaled and
/// moved into the part's box on the overview photo. Returns one scan
/// result for the whole strip, in overview photo pixels (so the overview
/// "all on" photo is the sign photo for the studio).
ScanResult mergeParts({
  required int stripLength,
  required List<ScanPart> parts,
  required List<ScanResult?> results,
  required List<math.Rectangle<double>?> boxes,
  required int width,
  required int height,
  List<PartAdjust>? adjust,
}) {
  final found = <int, LedPoint>{};
  var invalid = 0;
  for (var k = 0; k < parts.length; k++) {
    final r = k < results.length ? results[k] : null;
    final box = k < boxes.length ? boxes[k] : null;
    if (r == null || r.found.isEmpty || box == null) continue;
    invalid += r.invalidCodes;
    final pl = placePart(r.found.values, box);
    final a = adjust != null && k < adjust.length ? adjust[k] : null;
    final cx = box.left + box.width / 2, cy = box.top + box.height / 2;
    for (final p in r.found.values) {
      if (p.index >= parts[k].count) continue;
      var (x, y) = pl(p.x, p.y);
      if (a != null) {
        x = cx + (x - cx) * a.scale + a.dx;
        y = cy + (y - cy) * a.scale + a.dy;
      }
      final i = parts[k].first + p.index;
      if (i >= stripLength) continue;
      found[i] = LedPoint(i, x, y, pixels: p.pixels, confidence: p.confidence, spots: p.spots, guessed: p.guessed);
    }
  }
  return ScanResult(stripLength, width, height, found, invalid);
}

/// Maps close-up points into [box]: one scale for both directions (the
/// camera keeps the proportions), centred in the box. A part that is
/// almost a line (a thin letter "I") takes the scale of its long side.
(double, double) Function(double, double) placePart(Iterable<LedPoint> pts, math.Rectangle<double> box) {
  var minX = double.infinity, minY = double.infinity;
  var maxX = -double.infinity, maxY = -double.infinity;
  for (final p in pts) {
    minX = math.min(minX, p.x);
    minY = math.min(minY, p.y);
    maxX = math.max(maxX, p.x);
    maxY = math.max(maxY, p.y);
  }
  final lw = maxX - minX, lh = maxY - minY;
  final long = math.max(lw, lh);
  double s;
  if (long <= 0) {
    s = 1;
  } else if (lw < long * 0.2) {
    s = box.height / lh;
  } else if (lh < long * 0.2) {
    s = box.width / lw;
  } else {
    s = math.sqrt((box.width / lw) * (box.height / lh));
  }
  final lcx = (minX + maxX) / 2, lcy = (minY + maxY) / 2;
  final bcx = box.left + box.width / 2, bcy = box.top + box.height / 2;
  return (x, y) => (bcx + (x - lcx) * s, bcy + (y - lcy) * s);
}
