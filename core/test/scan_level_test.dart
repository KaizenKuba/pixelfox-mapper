import 'dart:math' as math;

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  group('LED light of the scan', () {
    test('LEDs still white at the darkest camera setting are dimmed (A34 report, 23.12)', () {
      // At -2 EV (the A34's lowest) 13% of the dot pixels were burnt out.
      const c = PreviewCheck(172, 27, 0.131);
      expect(nextScanLevel(scanLevelMax, c, sliderAtMin: true), lessThan(scanLevelMax));
    });

    test('while the slider can still go lower the LEDs stay as they are', () {
      const c = PreviewCheck(172, 27, 0.3);
      expect(nextScanLevel(scanLevelMax, c, sliderAtMin: false), scanLevelMax);
    });

    test('clean dots keep the LED light', () {
      const c = PreviewCheck(190, 20, 0.02);
      expect(nextScanLevel(scanLevelMax, c, sliderAtMin: true), scanLevelMax);
    });

    test('never dimmer than the lowest level', () {
      const c = PreviewCheck(190, 20, 0.6);
      var level = scanLevelMax;
      for (var i = 0; i < 20; i++) {
        level = nextScanLevel(level, c, sliderAtMin: true);
      }
      expect(level, scanLevelMin);
    });
  });

  test('dimmer LEDs put fewer LEDs in the wrong place when the dots burn out (A/B, simulator)', () {
    // Like the A34 report: about 20 % of the dot pixels white at the
    // darkest camera setting, 190 LEDs, lit workshop, phone in the hand.
    final rnd = math.Random(5);
    final leds = [for (var i = 0; i < 190; i++) math.Point(20 + rnd.nextDouble() * 500, 20 + rnd.nextDouble() * 260)];
    (int, int) scan(int level) {
      final plan = RgbScanPlan(leds.length);
      final sim = SimulatedColorSign(leds,
          width: 540, height: 300, ambient: 60, exposure: 0.3, ledPeak: 5000,
          shake: 2, flicker: 0.12, halo: 0.15, haloSigma: 5, seed: 0);
      final photos = [for (var i = 0; i < plan.photoCount; i++) sim.photo(plan.rgb(i, level: level), shot: i)];
      var good = 0, wrong = 0;
      RgbScanDecoder(plan).decode(photos).result.found.forEach((i, p) {
        math.sqrt(math.pow(p.x - leds[i].x, 2) + math.pow(p.y - leds[i].y, 2)) < 3 ? good++ : wrong++;
      });
      return (good, wrong);
    }

    final (goodFull, wrongFull) = scan(scanLevelMax);
    final (goodDim, wrongDim) = scan(scanLevelMin);
    expect(goodDim, greaterThan(goodFull));
    expect(wrongDim, lessThan(wrongFull));
  });
}
