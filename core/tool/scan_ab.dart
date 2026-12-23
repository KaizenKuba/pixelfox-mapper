// A/B test of the scan methods on the colour simulator.
//
//   dart run tool/scan_ab.dart
//
// Prints how many of 190 LEDs each method finds (and how many land in the
// wrong place) in a dark room, a lit workshop with automatic exposure, a
// lit workshop with the exposure lowered by hand, and with a shaking hand.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';

List<math.Point<double>> signLeds() {
  final out = <math.Point<double>>[];
  // "Logo": 4 rings, 116 LEDs.
  const rings = [(130.0, 200.0, 70.0, 44), (130.0, 200.0, 40.0, 26), (230.0, 140.0, 35.0, 24), (230.0, 260.0, 30.0, 22)];
  for (final (cx, cy, r, n) in rings) {
    for (var i = 0; i < n; i++) {
      final a = 2 * math.pi * i / n;
      out.add(math.Point(cx + r * math.cos(a), cy + r * math.sin(a)));
    }
  }
  // "Text": 74 LEDs on short strokes.
  var x = 320.0;
  while (out.length < 190) {
    for (var k = 0; k < 9 && out.length < 190; k++) {
      out.add(math.Point(x, 150 + k * 11.0));
    }
    x += 30;
  }
  return out;
}

class Scene {
  final String name;
  final double ambient, exposure, shake, ledPeak, flicker;
  const Scene(this.name, this.ambient, this.exposure, this.shake,
      {this.ledPeak = 2000, this.flicker = 0});
}

(int, int) score(ScanResult r, List<math.Point<double>> truth) {
  var good = 0, wrong = 0;
  r.found.forEach((i, p) {
    final t = truth[i];
    final d = math.sqrt(math.pow(p.x - t.x, 2) + math.pow(p.y - t.y, 2));
    if (d < 4) {
      good++;
    } else {
      wrong++;
    }
  });
  return (good, wrong);
}

Uint8List white(List<bool> on) {
  final o = Uint8List(on.length * 3);
  for (var i = 0; i < on.length; i++) {
    if (on[i]) o.fillRange(i * 3, i * 3 + 3, 160);
  }
  return o;
}

void main() {
  final leds = signLeds();
  const scenes = [
    Scene('dark room, phone still', 3, 0.3, 0),
    Scene('dark room, hand-held', 3, 0.3, 2.0),
    Scene('lit workshop, auto exposure, still', 140, 0.5, 0, flicker: 0.12),
    Scene('lit workshop, auto exposure, hand-held', 140, 0.5, 2.0, flicker: 0.12),
    Scene('lit workshop, exposure lowered, still', 140, 0.06, 0, flicker: 0.12),
    Scene('lit workshop, exposure lowered, hand-held', 140, 0.06, 2.0, flicker: 0.12),
  ];
  const seeds = 3;
  print('190 LEDs, $seeds runs each. found / wrong place (average)');
  for (final s in scenes) {
    final res = <String, List<(int, int)>>{};
    for (var seed = 1; seed <= seeds; seed++) {
      final sim = SimulatedColorSign(leds,
          ambient: s.ambient, exposure: s.exposure, shake: s.shake, ledPeak: s.ledPeak,
          flicker: s.flicker, halo: 0.08, haloSigma: 5, seed: seed);
      // A: on/off white, brightness.
      final plan = ScanPlan(190);
      final a = [for (var i = 0; i < plan.photoCount; i++) sim.photo(white(plan.mask(plan.frames[i])), shot: i).gray];
      (res['A white on/off (${plan.photoCount} photos)'] ??= []).add(score(ScanDecoder(plan).decode(a), leds));
      // B: on/off green, colour signal (v0.32).
      final b = [
        for (var i = 0; i < plan.photoCount; i++)
          greenFromRgb(640, 400, sim.photoRgb(toGreenScan(white(plan.mask(plan.frames[i]))), shot: 100 + i))
      ];
      (res['B green on/off (${plan.photoCount} photos)'] ??= []).add(score(ScanDecoder(plan).decode(b), leds));
      // C: colour code.
      final rp = RgbScanPlan(190);
      final c = [for (var i = 0; i < rp.photoCount; i++) sim.photo(rp.rgb(i), shot: 200 + i)];
      (res['C colour code (${rp.photoCount} photos)'] ??= []).add(score(RgbScanDecoder(rp).decode(c).result, leds));
    }
    print('\n${s.name}');
    res.forEach((k, v) {
      final g = v.map((e) => e.$1).reduce((a, b) => a + b) / v.length;
      final wr = v.map((e) => e.$2).reduce((a, b) => a + b) / v.length;
      print('  ${k.padRight(34)} ${g.toStringAsFixed(1).padLeft(6)} / ${wr.toStringAsFixed(1)}');
    });
  }
}
