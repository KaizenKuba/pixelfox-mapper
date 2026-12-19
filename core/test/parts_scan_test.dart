import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

/// A big sign scanned part by part: close-ups of each part, one photo from
/// far away, then the parts put together.
void main() {
  final j = jsonDecode(File('test/data/fox_map.json').readAsStringSync());
  final leds = [
    for (final p in j['leds'] as List) math.Point((p[0] as num).toDouble(), (p[1] as num).toDouble())
  ];
  final n = leds.length;

  test('part plan lights only its LEDs, codes start at 0', () {
    final plan = ScanPlan.part(100, 40, 20);
    expect(plan.ledCount, 20);
    final full = plan.mask(const ScanFrame.full());
    expect(full.length, 100);
    expect([for (var i = 0; i < 100; i++) if (full[i]) i], List.generate(20, (k) => 40 + k));
    expect(plan.rgb(const ScanFrame.full()).length, 300);
  });

  test('parts from LED counts follow the strip', () {
    final p = ScanPart.fromCounts(['P', '', 'X'], [10, 5, 7]);
    expect([for (final x in p) '${x.name}:${x.first}-${x.last}'], ['P:0-9', 'Parte 2:10-14', 'X:15-21']);
  });

  test('4 close-ups + overview = the same map as one big photo', () {
    final parts = ScanPart.fromCounts(['a', 'b', 'c', 'd'], [150, 150, 146, n - 446]);
    // Overview: the whole sign, small (from far away).
    final far = SimulatedSign(leds, imageWidth: 360, imageHeight: 240, glow: 1.1, peak: 200);
    final ov = OverviewPlan(n, parts);
    final ovPhotos = [for (var s = 0; s < ov.photoCount; s++) far.photo(ov.mask(s), shot: 50 + s)];
    final boxes = [for (var k = 0; k < parts.length; k++) litBox(ovPhotos[0], ovPhotos[2 + k])];
    expect(boxes.every((b) => b != null), isTrue);

    final results = <ScanResult>[];
    for (final part in parts) {
      // Close-up: the camera frames only this part's LEDs.
      final mine = leds.sublist(part.first, part.last + 1);
      var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
      for (final p in mine) {
        minX = math.min(minX, p.x);
        minY = math.min(minY, p.y);
        maxX = math.max(maxX, p.x);
        maxY = math.max(maxY, p.y);
      }
      final near = SimulatedSign(leds,
          imageWidth: 900, imageHeight: 700, view: math.Rectangle(minX, minY, maxX - minX, maxY - minY));
      final plan = ScanPlan.part(n, part.first, part.count);
      var shot = 0;
      final photos = [for (final f in plan.frames) near.photo(plan.mask(f), shot: shot++)];
      final r = ScanDecoder(plan).decode(photos);
      expect(r.foundRatio, greaterThan(0.97), reason: part.name);
      results.add(r);
    }

    final merged = mergeParts(
        stripLength: n, parts: parts, results: results, boxes: boxes, width: 360, height: 240);
    expect(merged.found.length, greaterThan(n * 0.97));
    // Compare with where the far camera sees each LED.
    final exp = far.expected;
    final spacing = 360 / 60; // rough LED spacing on the overview
    var sum = 0.0;
    merged.found.forEach((i, p) => sum += exp[i].distanceTo(math.Point(p.x, p.y)));
    final mean = sum / merged.found.length;
    expect(mean, lessThan(spacing), reason: 'mean error ${mean.toStringAsFixed(2)} px');
    // And it makes a normal map.
    final map = const LedMapBuilder().build('big', merged.found);
    expect(map.dropped.length, lessThan(n * 0.02));

    // Hand correction moves one part.
    final moved = mergeParts(
        stripLength: n,
        parts: parts,
        results: results,
        boxes: boxes,
        width: 360,
        height: 240,
        adjust: [PartAdjust(dx: 10), PartAdjust(), PartAdjust(), PartAdjust()]);
    expect(moved.found[0]!.x - merged.found[0]!.x, closeTo(10, 1e-6));
    expect(moved.found[200]!.x, merged.found[200]!.x);
  });
}
