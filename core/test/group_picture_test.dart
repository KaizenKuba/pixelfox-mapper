import 'dart:math' as math;

import 'package:image/image.dart' as img;
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

/// True when [seq] appears in [bytes] in this order, next to each other.
bool hasRun(List<int> bytes, List<int> seq) {
  for (var i = 0; i + seq.length <= bytes.length; i++) {
    var ok = true;
    for (var k = 0; k < seq.length && ok; k++) {
      ok = bytes[i + k] == seq[k];
    }
    if (ok) return true;
  }
  return false;
}

void main() {
  test('a whole-sign picture on a group track plays the group\'s own rows (Mamfred 30.12)', () {
    // Arrange: 6 LEDs, a "matrix" 0-3 and a "strip" 4-5; the picture has
    // one row per LED (made over the whole sign), each row its own red.
    final leds = [for (var i = 0; i < 6; i++) math.Point<double>(i.toDouble(), 0)];
    final pixels = img.Image(width: 1, height: 6);
    for (var y = 0; y < 6; y++) {
      pixels.setPixelRgb(0, y, 40 * (y + 1), 7, 9);
    }
    final p = StudioProject(
      map: SignMap(leds),
      images: [StudioImage('pic', 'flag', pixels)],
      groups: [StudioGroup('scan0', 'Matriz', [0, 1, 2, 3]), StudioGroup('scan1', 'Cinta', [4, 5])],
      tracks: [StudioTrack('Matriz', Zone.all, group: 'scan0')],
      clips: [StudioClip(id: 'c', track: 0, startMs: 0, durMs: 1000, kind: ClipKind.image, imageId: 'pic')],
    );

    // Act
    final bytes = p.encode(zoneLeds: const [6, 6, 0]);

    // Assert: rows 0..3 untouched, not 6 rows squeezed onto 4 LEDs.
    expect(hasRun(bytes, [40, 7, 9, 80, 7, 9, 120, 7, 9, 160, 7, 9]), isTrue);
  });
}
