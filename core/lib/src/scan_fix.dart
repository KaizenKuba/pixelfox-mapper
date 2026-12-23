import 'dart:math' as math;

import 'decoder.dart';

/// Adds the LEDs found by a second scan ([extra], e.g. "scan only the
/// missing ones") to [base]. LEDs already in [base] keep their place.
/// Both scans must come from the same camera position.
ScanResult mergeScans(ScanResult base, ScanResult extra) {
  if (base.imageWidth != extra.imageWidth || base.imageHeight != extra.imageHeight) {
    throw ArgumentError('the two scans have different photo sizes');
  }
  final found = Map<int, LedPoint>.of(base.found);
  extra.found.forEach((i, p) {
    if (i < base.ledCount) found.putIfAbsent(i, () => p);
  });
  return ScanResult(base.ledCount, base.imageWidth, base.imageHeight, found,
      base.invalidCodes + extra.invalidCodes);
}

/// "Completar": a strip is continuous, so a LED that was not seen but sits
/// between two found LEDs goes in between them, evenly spaced.
///
/// Only gaps of at most [maxGap] LEDs are filled, and only where the two
/// found ends are no further apart than a normal LED step allows (median
/// step between found neighbours x (gap + 1) x [stretch]): a gap where
/// the strip jumps to another letter stays empty. Filled LEDs are marked
/// [LedPoint.guessed].
ScanResult fillGaps(ScanResult scan, {int maxGap = 3, double stretch = 1.8}) {
  final f = scan.found;
  final step = _medianStep(f);
  if (step == null) return scan;
  final out = Map<int, LedPoint>.of(f);
  final ids = f.keys.toList()..sort();
  for (var k = 0; k + 1 < ids.length; k++) {
    final a = ids[k], b = ids[k + 1];
    final gap = b - a - 1;
    if (gap < 1 || gap > maxGap) continue;
    final pa = f[a]!, pb = f[b]!;
    final dist = math.sqrt(math.pow(pb.x - pa.x, 2) + math.pow(pb.y - pa.y, 2));
    if (dist > step * (gap + 1) * stretch) continue;
    for (var j = 1; j <= gap; j++) {
      final t = j / (gap + 1);
      out[a + j] = LedPoint(a + j, pa.x + (pb.x - pa.x) * t, pa.y + (pb.y - pa.y) * t,
          pixels: 0, confidence: 0, guessed: true);
    }
  }
  return ScanResult(scan.ledCount, scan.imageWidth, scan.imageHeight, out, scan.invalidCodes);
}

/// Typical distance between two neighbouring LEDs that were both found.
double? _medianStep(Map<int, LedPoint> f) {
  final d = <double>[];
  f.forEach((i, p) {
    final q = f[i + 1];
    if (q != null) d.add(math.sqrt(math.pow(q.x - p.x, 2) + math.pow(q.y - p.y, 2)));
  });
  if (d.isEmpty) return null;
  d.sort();
  return d[d.length ~/ 2];
}

/// How many LEDs [fillGaps] would place.
int guessedCount(ScanResult scan) => scan.found.values.where((p) => p.guessed).length;
