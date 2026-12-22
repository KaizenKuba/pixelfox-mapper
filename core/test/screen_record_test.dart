import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

/// v0.33 "Grabar pantalla": recorded LED colours become a studio picture
/// (rows = LEDs in strip order, columns = frames) the board plays alone.
void main() {
  Uint8List frame(int leds, int r, int g, int b) {
    final f = Uint8List(leds * 3);
    for (var i = 0; i < leds; i++) {
      f[i * 3] = r;
      f[i * 3 + 1] = g;
      f[i * 3 + 2] = b;
    }
    return f;
  }

  test('one column per frame, one row per LED', () {
    final frames = [frame(5, 255, 0, 0), frame(5, 0, 0, 255), frame(5, 0, 255, 0)];
    frames[1][3 * 4 + 2] = 7; // LED 4 of frame 1
    final im = recordingImage('r1', 'Grabación', frames, 5);
    expect(im.width, 3);
    expect(im.height, 5);
    expect(im.pixels.getPixel(0, 2).r, 255);
    expect(im.pixels.getPixel(1, 0).b, 255);
    expect(im.pixels.getPixel(1, 4).b, 7);
    expect(im.pixels.getPixel(2, 3).g, 255);
  });

  test('short frames are filled with black, too many frames are refused', () {
    final im = recordingImage('r2', 'x', [Uint8List(3)], 4);
    expect(im.height, 4);
    expect(im.pixels.getPixel(0, 3).r, 0);
    expect(() => recordingImage('r3', 'x', [], 4), throwsArgumentError);
    expect(() => recordingImage('r4', 'x', List.filled(recordMaxFrames + 1, Uint8List(12)), 4),
        throwsArgumentError);
  });

  test('frame rate fits the recording into the frames the board keeps', () {
    expect(recordFps(10), 20);
    expect(recordFps(40), 15);
    expect(recordFps(40) * 40, lessThanOrEqualTo(recordMaxFrames));
    expect(recordFps(120) * 120, lessThanOrEqualTo(recordMaxFrames));
  });

  test('a recording survives the project file and goes to the board as rows = LEDs', () {
    final im = recordingImage('r5', 'Video', [frame(3, 10, 20, 30), frame(3, 40, 50, 60)], 3);
    final p = StudioProject(images: [im]);
    p.clips.add(StudioClip(id: 'c', track: 0, startMs: 0, durMs: 2000, kind: ClipKind.image, imageId: 'r5'));
    final back = StudioProject.fromJsonText(p.toJsonText());
    expect(back.image('r5')!.width, 2);
    final bin = back.encode(zoneLeds: const [3, 3, 3]);
    expect(bin.length, greaterThan(16 + 32 + 12 + 2 * 3 * 3 - 1));
  });
}
