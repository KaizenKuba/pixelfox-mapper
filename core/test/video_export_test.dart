import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

SignMap _ring(int n) => SignMap([
      for (var i = 0; i < n; i++)
        math.Point(100 + 80 * math.cos(2 * math.pi * i / n), 100 + 80 * math.sin(2 * math.pi * i / n)),
    ]);

Uint8List _all(int n, int r, int g, int b) =>
    Uint8List.fromList([for (var i = 0; i < n; i++) ...[r, g, b]]);

void main() {
  test('frame size keeps the sign proportions and the width limit', () {
    final v = ShowVideo.of(_ring(40), maxWidth: 320);
    expect(v.width, lessThanOrEqualTo(320));
    expect(v.width.isEven && v.height.isEven, isTrue, reason: 'video encoders need even sizes');
    expect((v.width / v.height - 1).abs(), lessThan(0.1));
  });

  test('lit LEDs show their colour, dark LEDs stay dark', () {
    final v = ShowVideo.of(_ring(40), maxWidth: 320);
    final red = v.frame(_all(40, 255, 0, 0));
    final off = v.frame(_all(40, 0, 0, 0));
    final p = v.ledAt(0);
    expect(red.getPixel(p.x, p.y).r, greaterThan(200));
    expect(off.getPixel(p.x, p.y).r, lessThan(60));
  });

  test('a short show becomes an animated GIF with every frame', () {
    final v = ShowVideo.of(_ring(30), maxWidth: 200);
    final frames = [for (var i = 0; i < 6; i++) _all(30, i * 40, 255 - i * 40, 80)];
    final gif = v.gif(frames, fps: 12);
    final anim = img.decodeGif(gif)!;
    expect(anim.numFrames, 6);
    expect(anim.width, v.width);
  });

  test('photo background uses the photo LED positions', () {
    final photo = img.Image(width: 400, height: 200)..clear(img.ColorRgb8(200, 200, 200));
    final map = SignMap(
      [const math.Point(0, 0), const math.Point(1, 0)],
      photo: img.encodeJpg(photo),
      photoLeds: [const math.Point(100, 100), const math.Point(300, 100)],
    );
    final v = ShowVideo.of(map, maxWidth: 200);
    expect(v.width, 200);
    expect(v.height, 100);
    expect(v.ledAt(1).x, 150);
  });

  test('no LED positions gives a clear error', () {
    expect(() => ShowVideo.of(SignMap(const [null, null])), throwsStateError);
  });
}
