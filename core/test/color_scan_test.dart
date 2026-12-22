import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

/// A lit workshop seen by a phone camera, as YUV 4:2:0 colour planes
/// (chroma size [cw] x [ch]): warm lamp light everywhere, a big bright
/// neutral lamp in one corner, camera noise, and every LED that is on as a
/// small green glow.
({Uint8List u, Uint8List v}) _litRoom(int cw, int ch, List<math.Point<double>> leds, List<bool> on, int seed) {
  final rnd = math.Random(seed);
  final u = Uint8List(cw * ch), v = Uint8List(cw * ch);
  for (var y = 0; y < ch; y++) {
    for (var x = 0; x < cw; x++) {
      // Warm light: U below 128, V above 128 (no green in it).
      var cu = 112.0 + rnd.nextDouble() * 6 - 3;
      var cv = 150.0 + rnd.nextDouble() * 6 - 3;
      // White lamp in the corner: very bright but neutral colour.
      if (x < 12 && y < 10) {
        cu = 128;
        cv = 128;
      }
      for (var i = 0; i < leds.length; i++) {
        if (!on[i]) continue;
        final d2 = math.pow(x - leds[i].x, 2) + math.pow(y - leds[i].y, 2);
        final k = math.exp(-d2 / 2.0);
        cu -= 80 * k;
        cv -= 110 * k;
      }
      u[y * cw + x] = cu.round().clamp(0, 255);
      v[y * cw + x] = cv.round().clamp(0, 255);
    }
  }
  return (u: u, v: v);
}

void main() {
  test('green scan frame: lit LEDs turn green at 3/4 of their brightness', () {
    final out = toGreenScan(Uint8List.fromList([160, 160, 160, 0, 0, 0, 200, 40, 0]));
    expect(out, [0, 120, 0, 0, 0, 0, 0, 150, 0]);
  });

  test('white and warm light give no green signal, a green LED does', () {
    final rgb = Uint8List.fromList([255, 255, 255, 255, 200, 150, 60, 250, 110]);
    final g = greenFromRgb(3, 1, rgb);
    expect(g.data[0], 0);
    expect(g.data[1], 0);
    expect(g.data[2], greaterThan(200));
  });

  test('colour planes with a pixel stride of 2 (interleaved UV) are read right', () {
    // 4 x 2 brightness plane -> 2 x 1 colour plane. Interleaved U,V bytes.
    final uv = Uint8List.fromList([128, 128, 40, 30]);
    final g = greenFromYuv420(
        width: 4, height: 2, u: uv, v: Uint8List.sublistView(uv, 1), uRowStride: 4, vRowStride: 4,
        uPixelStride: 2, vPixelStride: 2);
    expect(g.width, 2);
    expect(g.height, 1);
    expect(g.data[0], 0);
    expect(g.data[1], 255);
  });

  test('colour scan finds every LED in a lit workshop', () {
    const cw = 90, ch = 60;
    final leds = <math.Point<double>>[
      for (var r = 0; r < 5; r++)
        for (var c = 0; c < 8; c++) math.Point(16.0 + c * 9, 12.0 + r * 9)
    ];
    final plan = ScanPlan(leds.length);
    final photos = <GrayImage>[];
    for (var i = 0; i < plan.frames.length; i++) {
      final room = _litRoom(cw, ch, leds, plan.mask(plan.frames[i]), i + 7);
      photos.add(greenFromYuv420(
          width: cw * 2, height: ch * 2, u: room.u, v: room.v, uRowStride: cw, vRowStride: cw));
    }
    final result = ScanDecoder(plan).decode(photos);
    expect(result.found.length, leds.length);
    expect(result.invalidCodes, 0);
    for (final p in result.found.values) {
      expect((p.x - leds[p.index].x).abs(), lessThan(1.0));
      expect((p.y - leds[p.index].y).abs(), lessThan(1.0));
    }
  });
}
