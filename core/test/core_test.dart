import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

List<math.Point<double>> loadFox() {
  final j = jsonDecode(File('test/data/fox_map.json').readAsStringSync());
  return [
    for (final p in j['leds'] as List)
      math.Point((p[0] as num).toDouble(), (p[1] as num).toDouble())
  ];
}

ScanResult runScan(SimulatedSign sign, int ledCount,
    [DecodeSettings s = const DecodeSettings()]) {
  final plan = ScanPlan(ledCount);
  var shot = 0;
  final photos = [for (final f in plan.frames) sign.photo(plan.mask(f), shot: shot++)];
  return ScanDecoder(plan, s).decode(photos);
}

double maxError(ScanResult r, SimulatedSign sign) {
  final exp = sign.expected;
  var worst = 0.0;
  r.found.forEach((i, p) {
    worst = math.max(worst, exp[i].distanceTo(math.Point(p.x, p.y)));
  });
  return worst;
}

void main() {
  group('gray code', () {
    test('round trip', () {
      for (var n = 0; n < 5000; n++) {
        expect(fromGray(toGray(n)), n);
      }
    });
    test('neighbours differ in one bit', () {
      for (var n = 0; n < 4096; n++) {
        final d = toGray(n) ^ toGray(n + 1);
        expect(d & (d - 1), 0);
      }
    });
    test('bits and photo count', () {
      expect(bitsFor(1), 1);
      expect(bitsFor(586), 10);
      expect(ScanPlan(600).photoCount, 22);
      expect(ScanPlan(4000).photoCount, 26);
    });
    test('pattern and inverse are opposite', () {
      final plan = ScanPlan(100);
      for (var b = 0; b < plan.bits; b++) {
        final pos = plan.mask(ScanFrame.bit(b));
        final neg = plan.mask(ScanFrame.bit(b, inverted: true));
        for (var i = 0; i < 100; i++) {
          expect(pos[i], isNot(neg[i]));
        }
      }
    });
  });

  group('DDP', () {
    test('splits 586 LEDs into 2 packets, push on last', () {
      final rgb = ScanPlan(586).rgb(const ScanFrame.full());
      final p = Ddp.packets(rgb);
      expect(p.length, 2);
      expect(p[0][0], 0x40);
      expect(p[1][0], 0x41);
      expect((p[1][6] << 8) | p[1][7], 1440);
      expect((p[1][8] << 8) | p[1][9], 586 * 3 - 1440);
      expect(p[0].length, 1450);
    });
  });

  group('scan on the Pixel Fox map (586 LEDs)', () {
    final fox = loadFox();

    test('clean photo: every LED found within 0.5 px', () {
      final sign = SimulatedSign(fox);
      final r = runScan(sign, fox.length);
      expect(r.missing, isEmpty);
      expect(maxError(r, sign), lessThan(0.5));
    });

    test('noisy, bright room, tilted camera', () {
      final sign = SimulatedSign(fox,
          ambient: 90, noise: 9, peak: 120, rotationDeg: 4, seed: 3);
      final r = runScan(sign, fox.length);
      expect(r.foundRatio, greaterThan(0.99));
      expect(maxError(r, sign), lessThan(1.0));
    });

    test('broken LEDs are reported as missing', () {
      final sign = SimulatedSign(fox, dead: {5, 200, 400});
      final r = runScan(sign, fox.length);
      expect(r.missing, [5, 200, 400]);
    });

    test('shop window reflection does not move LEDs', () {
      final sign = SimulatedSign(fox, reflection: true);
      final r = runScan(sign, fox.length);
      expect(r.foundRatio, greaterThan(0.99));
      expect(maxError(r, sign), lessThan(0.8));
    });

    test('WS2811 12 V: 3 LEDs per pixel give one point', () {
      final sign = SimulatedSign(fox,
          imageWidth: 2400, imageHeight: 1600, ledsPerPixel: 3, subSpacing: 7);
      final r = runScan(sign, fox.length);
      expect(r.foundRatio, greaterThan(0.99));
      // Neighbouring pixels are only ~10 px apart here, so a few outer
      // LEDs overlap a neighbour. Still well under half the spacing.
      expect(maxError(r, sign), lessThan(4.0));
      final triple = r.found.values.where((p) => p.spots == 3).length;
      expect(triple, greaterThan(fox.length * 0.9));
    });

    test('ledmap.json holds every LED exactly once', () {
      final sign = SimulatedSign(fox);
      final r = runScan(sign, fox.length);
      final map = const LedMapBuilder().build('Pixel Fox', r.found);
      expect(map.dropped, isEmpty);
      final j = jsonDecode(map.toWledJson()) as Map<String, dynamic>;
      final cells = (j['map'] as List).cast<int>();
      expect(cells.length, j['width'] * j['height']);
      final leds = cells.where((c) => c >= 0).toList()..sort();
      expect(leds, List.generate(fox.length, (i) => i));
      expect(map.width * map.height, lessThanOrEqualTo(1800));
      expect(math.max(map.width, map.height), lessThanOrEqualTo(128));
    });
  });

  test('turnPoints: 4 quarter turns give the same points', () {
    final pts = {0: const LedPoint(0, 10, 20, pixels: 1, confidence: 1)};
    var p = pts;
    var w = 100, h = 50;
    for (var k = 0; k < 4; k++) {
      p = turnPoints(p, w, h, quarterTurns: 1);
      final t = w;
      w = h;
      h = t;
    }
    expect(p[0]!.x, closeTo(10, 1e-9));
    expect(p[0]!.y, closeTo(20, 1e-9));
    final one = turnPoints(pts, 100, 50, quarterTurns: 1)[0]!;
    expect([one.x, one.y], [29, 10]);
  });

  test('big sign: 4000 LEDs, 26 photos', () {
    final pts = <math.Point<double>>[];
    for (var i = 0; i < 4000; i++) {
      pts.add(math.Point((i % 100) * 10.0 + (i ~/ 100).isOdd.hashCode % 3,
          (i ~/ 100) * 10.0));
    }
    final sign = SimulatedSign(pts, imageWidth: 2000, imageHeight: 1000);
    final r = runScan(sign, pts.length);
    expect(r.foundRatio, greaterThan(0.995));
    expect(maxError(r, sign), lessThan(0.8));
    // Stock WLED can't load a map this big; our own firmware will.
    final map = const LedMapBuilder(maxCells: 16384).build('Big', r.found);
    expect(map.dropped, isEmpty);
    final small = const LedMapBuilder().build('Big', r.found);
    expect(small.width * small.height, lessThanOrEqualTo(1800));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('GrayImage.rotate turns clockwise', () {
    // 3 x 2 image:  1 2 3
    //               4 5 6
    final g = GrayImage(3, 2, Uint8List.fromList([1, 2, 3, 4, 5, 6]));
    final r = g.rotate(1);
    expect([r.width, r.height], [2, 3]);
    expect(r.data, [4, 1, 5, 2, 6, 3]);
    expect(g.rotate(2).data, [6, 5, 4, 3, 2, 1]);
    expect(g.rotate(3).data, [3, 6, 2, 5, 1, 4]);
    expect(g.rotate(4).data, g.data);
  });
}
