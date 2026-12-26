import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

/// Left half red, right half blue.
img.Image _halves({int w = 20, int h = 10}) {
  final im = img.Image(width: w, height: h, numChannels: 3);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      x < w ~/ 2 ? im.setPixelRgb(x, y, 255, 0, 0) : im.setPixelRgb(x, y, 0, 0, 255);
    }
  }
  return im;
}

/// Two LEDs on a wide sign: one at the left edge, one at the right.
final _leds = <math.Point<double>?>[const math.Point(0, 0), const math.Point(10, 0), null];

(int, int, int) _rgb(Uint8List f, int led) => (f[led * 3], f[led * 3 + 1], f[led * 3 + 2]);

void main() {
  group('photo on the sign', () {
    test('a still photo lies over the sign the same in every frame', () {
      final frames = photoFrames(_halves(), _leds, PhotoMotion.still, frames: 8);
      expect(frames.length, 8);
      for (final f in frames) {
        expect(_rgb(f, 0), (255, 0, 0));
        expect(_rgb(f, 1), (0, 0, 255));
      }
    });

    test('a still wide photo on a tall sign is shown whole, not cut', () {
      // Tall sign 10 wide x 30 high: LEDs at the left and right edge in the
      // middle row, and one at the top (above the photo: dark).
      final tall = <math.Point<double>?>[
        const math.Point(0, 15),
        const math.Point(10, 15),
        const math.Point(5, 0),
        const math.Point(5, 30),
      ];
      final f = photoFrames(_halves(), tall, PhotoMotion.still, frames: 1).first;
      expect(_rgb(f, 0), (255, 0, 0));
      expect(_rgb(f, 1), (0, 0, 255));
      expect(_rgb(f, 2), (0, 0, 0));
    });

    test('a moving photo still covers the whole sign', () {
      final tall = <math.Point<double>?>[const math.Point(0, 0), const math.Point(10, 30)];
      final f = photoFrames(_halves(), tall, PhotoMotion.left, frames: 1).first;
      expect(_rgb(f, 0), isNot((0, 0, 0)));
    });

    test('turning a photo makes a wide one tall', () {
      final t = img.decodePng(turnPhoto(Uint8List.fromList(img.encodePng(_halves()))))!;
      expect((t.width, t.height), (10, 20));
      // Clockwise: the left (red) half ends on top.
      expect(t.getPixel(5, 2).r, 255);
    });

    test('a picture over the sign has one row per found LED', () {
      final png = Uint8List.fromList(img.encodePng(_halves()));
      final still = pictureOverSign('a', 'flag', png, _leds, PhotoMotion.still)!;
      final moving = pictureOverSign('b', 'flag', png, _leds, PhotoMotion.left)!;
      expect((still.width, still.height), (1, 2));
      expect((moving.width, moving.height), (photoFrameCount, 2));
      expect(pictureOverSign('c', 'x', Uint8List(4), _leds, PhotoMotion.still), isNull);
    });

    test('LEDs that were not found stay dark', () {
      final f = photoFrames(_halves(), _leds, PhotoMotion.still, frames: 2).first;
      expect(_rgb(f, 2), (0, 0, 0));
    });

    test('moving left goes round: half way the halves have changed places', () {
      final frames = photoFrames(_halves(), _leds, PhotoMotion.left, frames: 8);
      expect(_rgb(frames[0], 0), (255, 0, 0));
      expect(_rgb(frames[4], 0), (0, 0, 255));
    });

    test('moving right and left go opposite ways', () {
      final l = photoFrames(_halves(w: 40), _leds, PhotoMotion.left, frames: 8);
      final r = photoFrames(_halves(w: 40), _leds, PhotoMotion.right, frames: 8);
      // A quarter of the way the left LED sees blue one way, red the other.
      expect(_rgb(l[2], 0), isNot(_rgb(r[2], 0)));
    });

    test('a photo is made small before it is kept', () {
      final big = _halves(w: 800, h: 400);
      final png = shrinkPhoto(Uint8List.fromList(img.encodePng(big)));
      final back = img.decodePng(png)!;
      expect(math.max(back.width, back.height), lessThanOrEqualTo(maxPhotoSide));
      expect(back.width / back.height, closeTo(2, 0.05));
    });

    test('a file that is not a picture is refused', () {
      expect(() => shrinkPhoto(Uint8List.fromList([1, 2, 3])), throwsFormatException);
    });
  });

  group('photo pieces in Mi show', () {
    final photo = shrinkPhoto(Uint8List.fromList(img.encodePng(_halves())));

    test('a photo piece survives saving', () {
      final p = ShowPiece.photo(photo, motion: PhotoMotion.up, seconds: 12);
      final back = decodePieces(encodePieces([p])).single;
      expect(back.isPhoto, isTrue);
      expect(back.motion, PhotoMotion.up);
      expect(back.seconds, 12);
      expect(back.photo, photo);
    });

    test('becomes a picture clip with one row per LED and one column per frame', () {
      final show = phoneShow([ShowPiece.photo(photo, seconds: 8)], leds: _leds);
      final c = show.clips.single;
      expect(c.kind, ClipKind.image);
      final im = show.image(c.imageId)!;
      expect(im.height, _leds.whereType<math.Point<double>>().length);
      expect(im.width, photoFrameCount);
      // Middle speed: one round every 4 s, so 2 rounds in 8 s.
      expect(c.repeat, 2);
      expect(show.encode(zoneLeds: const [3, 3, 3]).length, greaterThan(0));
    });

    test('faster speed means more rounds, also in a short piece', () {
      double rounds(StudioClip c) => c.repeat * math.pow(2, (c.speed - 128) / 64).toDouble();
      for (final secs in [4, 10]) {
        final slow = phoneShow([ShowPiece.photo(photo, seconds: secs).copyWith(speed: 30)], leds: _leds);
        final mid = phoneShow([ShowPiece.photo(photo, seconds: secs).copyWith(speed: 90)], leds: _leds);
        final fast = phoneShow([ShowPiece.photo(photo, seconds: secs).copyWith(speed: 255)], leds: _leds);
        expect(rounds(mid.clips.single), greaterThan(rounds(slow.clips.single)));
        expect(rounds(fast.clips.single), greaterThan(rounds(mid.clips.single)));
        // The board's rounds match the app's preview.
        expect(rounds(mid.clips.single), closeTo(secs * 1000 / photoRoundAt(90), 0.05));
      }
    });

    test('LEDs the scan did not find get no row (the board skips them)', () {
      final gap = <math.Point<double>?>[const math.Point(0, 0), null, const math.Point(10, 0)];
      final show = phoneShow([ShowPiece.photo(photo, motion: PhotoMotion.still)], leds: gap);
      final im = show.image(show.clips.single.imageId)!;
      expect(im.height, 2);
      // Row 1 = the right LED (blue), not the missing one.
      final px = im.pixels.getPixel(0, 1);
      expect([px.r, px.g, px.b], [0, 0, 255]);
    });

    test('transparent parts of a drawing stay dark', () {
      final im = img.Image(width: 4, height: 4, numChannels: 4);
      img.fill(im, color: img.ColorRgba8(255, 255, 255, 0));
      final back = img.decodePng(shrinkPhoto(Uint8List.fromList(img.encodePng(im))))!;
      final px = back.getPixel(1, 1);
      expect([px.r, px.g, px.b], [0, 0, 0]);
    });

    test('without the sign map a photo piece is left out, effects stay', () {
      final show = phoneShow([ShowPiece.photo(photo), const ShowPiece(3, 'PF Fire')]);
      expect(show.clips.length, 1);
      expect(show.clips.single.fx, 3);
    });
  });
}
