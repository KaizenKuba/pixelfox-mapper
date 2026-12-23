import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

/// 60 LEDs on two rings and a line, 320 x 200 photo.
List<math.Point<double>> _leds() => [
      for (var i = 0; i < 24; i++)
        math.Point(80 + 40 * math.cos(2 * math.pi * i / 24), 100 + 40 * math.sin(2 * math.pi * i / 24)),
      for (var i = 0; i < 16; i++)
        math.Point(80 + 20 * math.cos(2 * math.pi * i / 16), 100 + 20 * math.sin(2 * math.pi * i / 16)),
      for (var i = 0; i < 20; i++) math.Point(170.0 + i * 7, 100),
    ];

(int, int) _score(ScanResult r, List<math.Point<double>> truth) {
  var good = 0, wrong = 0;
  r.found.forEach((i, p) {
    final d = math.sqrt(math.pow(p.x - truth[i].x, 2) + math.pow(p.y - truth[i].y, 2));
    d < 3 ? good++ : wrong++;
  });
  return (good, wrong);
}

List<ColorImage> _shoot(RgbScanPlan plan, SimulatedColorSign sim) =>
    [for (var i = 0; i < plan.photoCount; i++) sim.photo(plan.rgb(i), shot: i)];

void main() {
  group('RgbScanPlan', () {
    test('needs 8 photos for 190 LEDs (18 with the on/off scan)', () {
      expect(RgbScanPlan(190).photoCount, 8);
      expect(ScanPlan(190).photoCount, 18);
      expect(RgbScanPlan.digitsFor(1), 1);
      expect(RgbScanPlan.digitsFor(3), 1);
      expect(RgbScanPlan.digitsFor(4), 2);
      expect(RgbScanPlan.digitsFor(4000), 8);
    });

    test('the check colour catches any single wrong colour', () {
      for (var k = 0; k < 243; k++) {
        final d = [for (var i = 0; i < 5; i++) RgbScanPlan.digitOf(k, i)];
        final check = RgbScanPlan.checkOf(d);
        for (var pos = 0; pos < 5; pos++) {
          for (var e = 1; e < 3; e++) {
            final bad = List<int>.of(d)..[pos] = (d[pos] + e) % 3;
            expect(RgbScanPlan.checkOf(bad), isNot(check), reason: 'code $k digit $pos');
          }
        }
      }
    });

    test('lights every scanned LED in one pure colour, the rest stay dark', () {
      final p = RgbScanPlan.only([2, 5], 8);
      expect(p.rgb(0), everyElement(0));
      final full = p.rgb(1, level: 100);
      expect(full.sublist(6, 9), [0, 100, 0]);
      expect(full.sublist(15, 18), [0, 100, 0]);
      expect(full.sublist(0, 6), everyElement(0));
      for (var photo = 2; photo < p.photoCount; photo++) {
        final b = p.rgb(photo);
        expect(b.sublist(6, 9).where((v) => v > 0).length, 1);
      }
    });

    test('rejects LEDs outside the strip', () {
      expect(() => RgbScanPlan.only([9], 8), throwsRangeError);
      expect(() => RgbScanPlan.only([], 8), throwsArgumentError);
    });
  });

  group('RgbScanDecoder', () {
    final leds = _leds();

    test('finds every LED in a dark room', () {
      final plan = RgbScanPlan(leds.length);
      final sim = SimulatedColorSign(leds, width: 320, height: 200, ledPeak: 400, exposure: 0.5);
      final (good, wrong) = _score(RgbScanDecoder(plan).decode(_shoot(plan, sim)).result, leds);
      expect(good, leds.length);
      expect(wrong, 0);
    });

    test('finds every LED in a lit workshop with a shaking hand', () {
      final plan = RgbScanPlan(leds.length);
      final sim = SimulatedColorSign(leds,
          width: 320, height: 200, ambient: 140, exposure: 0.06, ledPeak: 2000,
          shake: 2, flicker: 0.12, halo: 0.08, haloSigma: 5, seed: 3);
      final out = RgbScanDecoder(plan).decode(_shoot(plan, sim));
      final (good, wrong) = _score(out.result, leds);
      expect(good, greaterThanOrEqualTo(leds.length - 1));
      expect(wrong, 0);
      expect(out.shifts.any((s) => s != (0, 0)), isTrue, reason: 'hand movement is measured');
    });

    test('the on/off scan loses LEDs in the same conditions (why we changed)', () {
      final plan = ScanPlan(leds.length);
      final sim = SimulatedColorSign(leds,
          width: 320, height: 200, ambient: 140, exposure: 0.06, ledPeak: 2000,
          shake: 2, flicker: 0.12, halo: 0.08, haloSigma: 5, seed: 3);
      Uint8List white(List<bool> on) {
        final o = Uint8List(on.length * 3);
        for (var i = 0; i < on.length; i++) {
          if (on[i]) o.fillRange(i * 3, i * 3 + 3, 160);
        }
        return o;
      }

      final photos = [
        for (var i = 0; i < plan.photoCount; i++) sim.photo(white(plan.mask(plan.frames[i])), shot: i).gray
      ];
      final (good, _) = _score(ScanDecoder(plan).decode(photos), leds);
      expect(good, lessThan(leds.length - 5));
    });

    test('a scan of only some LEDs reports them by their strip number', () {
      final missing = [3, 17, 41, 59];
      final plan = RgbScanPlan.only(missing, leds.length);
      final sim = SimulatedColorSign(leds, width: 320, height: 200, ledPeak: 400, exposure: 0.5);
      final r = RgbScanDecoder(plan).decode(_shoot(plan, sim)).result;
      expect(r.found.keys.toSet(), missing.toSet());
      final (good, wrong) = _score(r, leds);
      expect((good, wrong), (4, 0));
    });
  });

  group('mergeScans and fillGaps', () {
    LedPoint p(int i, double x) => LedPoint(i, x, 10, pixels: 5, confidence: 1);
    ScanResult scan(Map<int, LedPoint> f, [int n = 10]) => ScanResult(n, 100, 50, f, 0);

    test('merge keeps old LEDs and adds the new ones', () {
      final a = scan({0: p(0, 0), 1: p(1, 10)});
      final b = scan({1: p(1, 99), 2: p(2, 20)});
      final m = mergeScans(a, b);
      expect(m.found.keys.toSet(), {0, 1, 2});
      expect(m.found[1]!.x, 10);
    });

    test('align moves a second scan by the shared LEDs\' offset', () {
      final a = scan({0: p(0, 0), 1: p(1, 10), 2: p(2, 20)});
      final b = scan({1: p(1, 13), 2: p(2, 23), 5: p(5, 53)});
      final m = mergeScans(a, alignScan(a, b));
      expect(m.found[5]!.x, closeTo(50, 1e-9));
      expect(m.found[1]!.x, 10);
    });

    test('anchors are spread along the strip', () {
      final s = scan({for (var i = 0; i < 100; i++) i: p(i, i * 1.0)}, 100);
      expect(anchorLeds(s, count: 4), [0, 33, 66, 99]);
      expect(anchorLeds(scan({1: p(1, 0)}), count: 4), [1]);
    });

    test('merge refuses scans with different photo sizes', () {
      expect(() => mergeScans(scan({}), ScanResult(10, 99, 50, {}, 0)), throwsArgumentError);
    });

    test('fills a short gap evenly and marks it as guessed', () {
      final s = scan({0: p(0, 0), 1: p(1, 10), 4: p(4, 40), 5: p(5, 50)});
      final f = fillGaps(s);
      expect(f.found[2]!.x, closeTo(20, 1e-9));
      expect(f.found[3]!.x, closeTo(30, 1e-9));
      expect(f.found[2]!.guessed, isTrue);
      expect(f.found[0]!.guessed, isFalse);
      expect(guessedCount(f), 2);
    });

    test('does not fill a gap where the strip jumps far away', () {
      final s = scan({0: p(0, 0), 1: p(1, 10), 3: p(3, 90), 4: p(4, 100)});
      expect(fillGaps(s).found.containsKey(2), isFalse);
    });

    test('does not fill gaps longer than maxGap', () {
      final s = scan({0: p(0, 0), 1: p(1, 10), 6: p(6, 60), 7: p(7, 70)});
      expect(fillGaps(s, maxGap: 3).found.length, 4);
      expect(fillGaps(s, maxGap: 4).found.length, 8);
    });
  });

  group('ColorImage', () {
    test('RGB -> YUV -> RGB keeps colours', () {
      final rgb = Uint8List.fromList([200, 30, 40, 20, 180, 60, 10, 40, 220, 128, 128, 128]);
      final back = ColorImage.fromRgb(4, 1, rgb).toRgb();
      for (var i = 0; i < rgb.length; i++) {
        expect((back[i] - rgb[i]).abs(), lessThanOrEqualTo(6), reason: 'byte $i');
      }
    });

    test('reads a YUV 4:2:0 frame at the colour planes\' size', () {
      final y = Uint8List.fromList(List.filled(4 * 4, 100));
      final u = Uint8List.fromList([10, 20, 30, 40]);
      final v = Uint8List.fromList([200, 201, 202, 203]);
      final img = ColorImage.fromYuv420(
          width: 4, height: 4, yPlane: y, yRowStride: 4, u: u, v: v, uRowStride: 2, vRowStride: 2);
      expect((img.width, img.height), (2, 2));
      expect(img.y, everyElement(100));
      expect(img.u, [10, 20, 30, 40]);
      expect(img.v, [200, 201, 202, 203]);
    });

    test('stretches iPhone video-range frames to full range', () {
      final img = ColorImage.fromYuv420(
          width: 2, height: 2, yPlane: Uint8List.fromList([16, 16, 235, 235]), yRowStride: 2,
          u: Uint8List.fromList([240]), v: Uint8List.fromList([16]), uRowStride: 1, vRowStride: 1,
          videoRange: true);
      expect(img.y.single, 126);
      expect(img.u.single, 255);
      expect(img.v.single, lessThanOrEqualTo(1));
    });
  });

  group('ScanReport', () {
    test('tells found, guessed, missing, movement and burnt-out pixels', () {
      final leds = _leds();
      final plan = RgbScanPlan(leds.length);
      final sim = SimulatedColorSign(leds, width: 320, height: 200, ledPeak: 3000, exposure: 0.5, shake: 1.5, seed: 2);
      final photos = _shoot(plan, sim);
      final out = RgbScanDecoder(plan).decode(photos);
      final fixed = fillGaps(out.result);
      final lit = [for (var i = 0; i < photos[1].y.length; i++) if (photos[1].y[i] > 200) i];
      final r = ScanReport(
        appVersion: '0.34.0', method: 'rgb', ledCount: leds.length, result: fixed,
        colour: out, photos: [for (final p in photos) PhotoStats.of(p, lit)],
        exposureOffset: -2.5, level: 120);
      final j = r.toJson();
      expect(j['leds'], 60);
      expect((j['found'] as int) + (j['guessed'] as int) + (j['missing'] as List).length, 60);
      expect((j['photos'] as List).length, plan.photoCount);
      expect((j['moved'] as List).length, plan.photoCount - 2);
      expect(((j['photos'] as List)[1] as Map)['burnt'], greaterThan(0.5));
      expect(r.toJsonText(), contains('"method": "rgb"'));
      final jpg = scanContactSheet(photos, tileWidth: 160);
      expect(jpg.sublist(0, 2), [0xFF, 0xD8]);
      final html = scanReportHtml(r, jpg);
      expect(html, startsWith('<!DOCTYPE html>'));
      expect(html, contains('data:image/jpeg;base64,'));
      expect(html, contains('de 60 LED'));
    });
  });

  group('PreviewCheck', () {
    final leds = _leds();
    final allGreen = RgbScanPlan(leds.length).rgb(1);

    test('counts the green LEDs and says the room is dark at low exposure', () {
      final sim = SimulatedColorSign(leds, width: 320, height: 200, ambient: 140, exposure: 0.06, ledPeak: 2000);
      final c = PreviewCheck.of(sim.photo(allGreen));
      expect(c.spots, inInclusiveRange(leds.length - 2, leds.length));
      expect(c.roomDark, isTrue);
      expect(c.tooBright, isFalse);
    });

    test('says the room is too bright and the LEDs burnt out with auto exposure', () {
      final sim = SimulatedColorSign(leds, width: 320, height: 200, ambient: 140, exposure: 0.5, ledPeak: 2000);
      final c = PreviewCheck.of(sim.photo(allGreen));
      expect(c.roomDark, isFalse);
      expect(c.tooBright, isTrue);
    });
  });
}

