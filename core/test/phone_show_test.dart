import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:pixelfox_core/engine.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  group('gallery and Mi show', () {
    late PfEngine e;
    late List<math.Point<double>?> leds;

    setUpAll(() async {
      final so = '${Directory.systemTemp.path}/libpf_engine_phone.so';
      final r = await Process.run('g++', [
        '-O2',
        '-shared',
        '-fPIC',
        '-std=c++17',
        '-I',
        '../firmware/usermod_pixelfox',
        '../firmware/preview/pf_engine.cpp',
        '-o',
        so,
      ]);
      if (r.exitCode != 0) fail('g++ failed: ${r.stderr}');
      e = PfEngine.open(so);
      final j = jsonDecode(File('test/data/fox_map.json').readAsStringSync()) as Map<String, dynamic>;
      leds = [for (final p in j['leds'] as List) math.Point((p[0] as num).toDouble(), (p[1] as num).toDouble())];
      e.layout(leds);
    });

    test('every gallery effect exists in the firmware, and no logo/text effect is shown', () {
      final names = e.effectNames;
      final all = effectCategories.values.expand((l) => l).toList();
      expect(all.toSet().length, all.length);
      for (final n in all) {
        expect(names, contains(n));
      }
      expect(all, isNot(contains('PF Logo & text')));
      expect(all, isNot(contains('PF Logo wink')));
    });

    test('a tile preview lights the sign and moves', () {
      final fx = e.effectNames.indexOf('PF Sweep');
      final counts = e.zoneCounts();
      expect(e.loadShow(effectPreview(fx, 'PF Sweep').encode(zoneLeds: counts)), greaterThan(0));
      final a = e.render(500), b = e.render(1500);
      expect(a.any((v) => v > 0), isTrue);
      expect(a, isNot(equals(b)));
    });

    test('a photo piece plays on the board engine like the app shows it', () {
      // A photo red on the left, blue on the right, standing still.
      final im = img.Image(width: 40, height: 20, numChannels: 3);
      for (var y = 0; y < 20; y++) {
        for (var x = 0; x < 40; x++) {
          x < 20 ? im.setPixelRgb(x, y, 255, 0, 0) : im.setPixelRgb(x, y, 0, 0, 255);
        }
      }
      final png = shrinkPhoto(Uint8List.fromList(img.encodePng(im)));
      final show = phoneShow([ShowPiece.photo(png, motion: PhotoMotion.still, seconds: 4)], leds: leds);
      expect(e.loadShow(show.encode(zoneLeds: e.zoneCounts())), 4000);
      final board = e.render(2000);
      final app = photoFrames(img.decodePng(png)!, leds, PhotoMotion.still, frames: 1).single;
      // Leftmost and rightmost LED: the board shows what the app showed.
      var l = 0, r = 0;
      for (var i = 0; i < leds.length; i++) {
        if (leds[i]!.x < leds[l]!.x) l = i;
        if (leds[i]!.x > leds[r]!.x) r = i;
      }
      for (final i in [l, r]) {
        for (var c = 0; c < 3; c++) {
          expect(board[i * 3 + c], closeTo(app[i * 3 + c], 40), reason: 'LED $i channel $c');
        }
      }
      // Still = the whole photo: every LED as the app shows it, both halves on.
      for (var i = 0; i < leds.length; i++) {
        expect(board[i * 3], closeTo(app[i * 3], 40), reason: 'LED $i');
        expect(board[i * 3 + 2], closeTo(app[i * 3 + 2], 40), reason: 'LED $i');
      }
      expect(Iterable.generate(leds.length).any((i) => board[i * 3] > 150), isTrue);
      expect(Iterable.generate(leds.length).any((i) => board[i * 3 + 2] > 150), isTrue);
    });

    test('Mi show plays the pieces one after the other', () {
      final names = e.effectNames;
      final steps = [
        ShowPiece(names.indexOf('PF Fire'), 'PF Fire', seconds: 5),
        ShowPiece(names.indexOf('PF Snow'), 'PF Snow', seconds: 3),
      ];
      final p = phoneShow(steps);
      expect(p.clips[1].startMs, 5000);
      expect(p.lengthMs, 8000);
      expect(e.loadShow(p.encode(zoneLeds: e.zoneCounts())), 8000);
      // Mid fire and mid snow give different pictures.
      expect(e.render(2500), isNot(equals(e.render(6500))));
    });

    test('music effects keep the clip sound switch off (they follow the mic themselves)', () {
      final p = phoneShow([const ShowPiece(15, 'PF Sound shapes'), const ShowPiece(2, 'PF Fire')]);
      expect(p.clips.map((c) => c.sound), everyElement(isFalse));
      expect(isSoundEffect('PF Sound shapes'), isTrue);
    });

    test('steps survive saving, bad text gives an empty show', () {
      final steps = [const ShowPiece(2, 'PF Fire', seconds: 12, speed: 200)];
      final back = decodePieces(encodePieces(steps));
      expect(back.single.seconds, 12);
      expect(back.single.speed, 200);
      expect(decodePieces('nope'), isEmpty);
      expect(decodePieces('[{"fx":1,"s":99999}]').single.seconds, maxPieceSeconds);
      expect(showLength([const ShowPiece(1, 'a', seconds: 65)]), '1:05');
      expect(tileName('PF Neon classic'), 'Neon classic');
    });
  });

  group('piece settings (speed, brightness, like the PF effects)', () {
    test('travel into the show clip and survive saving', () {
      const p = ShowPiece(2, 'PF Fire', speed: 200, amount: 40, hue: 64, size: 90, bright: 120, mirror: true);
      final c = phoneShow([p]).clips.single;
      expect([c.speed, c.amount, c.hue, c.size, c.bright, c.mirror, c.reverse], [200, 40, 64, 90, 120, true, false]);
      final back = decodePieces(encodePieces([p])).single;
      expect(back.toJson(), p.toJson());
    });

    test('old saved pieces get neutral settings', () {
      final p = decodePieces('[{"fx":2,"name":"PF Fire","s":12,"sx":90}]').single;
      expect([p.seconds, p.speed, p.amount, p.hue, p.size, p.bright], [12, 90, 128, 0, 128, 255]);
    });

    test('live preview on the sign sets every PF option, not only the effect', () {
      final seg = const ShowPiece(2, 'PF Fire').liveSegment(171);
      expect(seg['fx'], 171);
      expect(seg['pal'], 0, reason: 'a palette left from the effect before recolours PF effects');
      expect(seg['c3'], pfZoneAll, reason: 'zone left on "logo only" darkens the text');
      expect(seg['c1'], 128, reason: 'no colour shift');
      expect(seg['o1'], isFalse);
      expect(const ShowPiece(2, 'x', hue: 200).liveSegment(1)['c1'], (200 + 128) & 0xFF);
      expect(const ShowPiece(2, 'x', bright: 40).liveSegment(1)['bri'], 40, reason: 'segment opacity, not master');
    });
  });
}
