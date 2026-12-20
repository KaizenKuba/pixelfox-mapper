import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  test('the sign is fitted inside the picture keeping its shape', () {
    // A wide sign (10 x 2) in a square picture: centred vertically.
    final pts = ledSamplePoints([const math.Point(0, 0), const math.Point(10, 2), null], 101, 101);
    expect(pts[0], const math.Point(0, 40));
    expect(pts[1], const math.Point(100, 60));
    expect(pts[2], isNull);
  });

  test('no positions or an empty picture give no points', () {
    expect(ledSamplePoints([null, null], 10, 10), [null, null]);
    expect(ledSamplePoints([const math.Point(1, 1)], 0, 10), [null]);
  });

  test('colours are read from BGRA and averaged around the point', () {
    const w = 4, h = 4;
    final px = Uint8List(w * h * 4);
    for (var i = 0; i < w * h; i++) {
      px[i * 4] = 255; // blue
      px[i * 4 + 2] = 10; // red
    }
    // One green pixel in the square around (1, 1).
    px[(1 * w + 1) * 4 + 1] = 90;
    final rgb = sampleLeds(px, w, h, w * 4, [const math.Point(1, 1), null]);
    expect(rgb.sublist(0, 3), [10, 10, 255]);
    expect(rgb.sublist(3), [0, 0, 0]);
  });

  test('RGBA pictures keep red and blue in place', () {
    final px = Uint8List.fromList([200, 0, 30, 255]);
    expect(sampleLeds(px, 1, 1, 4, [const math.Point(0, 0)], bgra: false), [200, 0, 30]);
  });
}
