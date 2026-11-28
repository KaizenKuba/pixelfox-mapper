import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  final j = jsonDecode(File('test/data/fox_map.json').readAsStringSync());
  final leds = [for (final p in j['leds']) math.Point<double>((p[0] as num).toDouble(), (p[1] as num).toDouble())];
  final layout = ShapeLayout.fromPoints(leds.length, {for (var i = 0; i < leds.length; i++) i: leds[i]});

  test('fox map splits into parts', () {
    // fox polygons + letters: clearly more than a handful, fewer than LEDs/5
    expect(layout.shapeCount, greaterThan(8));
    expect(layout.shapeCount, lessThan(120));
    for (final s in layout.shapes) {
      expect(s.length, greaterThanOrEqualTo(3));
    }
    // ignore: avoid_print
    print('shapes: ${layout.shapeCount}');
  });

  for (final fx in pixelFoxEffects()) {
    test('effect ${fx.id} stays in range and moves', () {
      final a = Float32List(leds.length * 3), b = Float32List(leds.length * 3);
      var lit = 0;
      for (var t = 0.0; t < 30; t += 0.7) {
        a.fillRange(0, a.length, 0);
        fx.render(layout, t, a);
        for (final v in a) {
          expect(v, inInclusiveRange(0, 1));
          if (v > 0.2) lit++;
        }
      }
      expect(lit, greaterThan(0));
      fx.render(layout, 1.0, a);
      fx.render(layout, 2.3, b);
      var diff = 0.0;
      for (var k = 0; k < a.length; k++) {
        diff += (a[k] - b[k]).abs();
      }
      expect(diff, greaterThan(1));
    });
  }

  test('ledmap json round trip', () {
    final m = LedMap('x', 3, 2, [0, -1, 1, 2, -1, 3]);
    final r = LedMap.fromWledJson(m.toWledJson());
    expect(r.width, 3);
    expect(r.cells, m.cells);
  });

  test('rgb bytes', () {
    final b = toRgbBytes(Float32List.fromList([0, 1, 0.5]), brightness: 1);
    expect(b[0], 0);
    expect(b[1], 255);
    expect(b[2], inInclusiveRange(40, 70));
  });
}
