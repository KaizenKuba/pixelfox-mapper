import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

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
        '-O2', '-shared', '-fPIC', '-std=c++17', '-I', '../firmware/usermod_pixelfox',
        '../firmware/preview/pf_engine.cpp', '-o', so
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
}
