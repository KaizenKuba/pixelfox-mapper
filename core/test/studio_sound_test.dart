import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pixelfox_core/engine.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

/// v0.33: any studio clip can react to sound ("Reacciona al sonido"),
/// checked with the real player (the ESP32 code built for this PC).
void main() {
  late PfEngine e;

  setUpAll(() async {
    final so = '${Directory.systemTemp.path}/libpf_engine_sound_test.so';
    final r = await Process.run('g++', [
      '-O2', '-shared', '-fPIC', '-std=c++17', '-I', '../firmware/usermod_pixelfox',
      '../firmware/preview/pf_engine.cpp', '-o', so
    ]);
    if (r.exitCode != 0) fail('g++ failed: ${r.stderr}');
    e = PfEngine.open(so);
    final j = jsonDecode(File('test/data/fox_map.json').readAsStringSync()) as Map<String, dynamic>;
    final leds = [
      for (final p in j['leds'] as List) math.Point((p[0] as num).toDouble(), (p[1] as num).toDouble())
    ];
    e.layout(leds, textFrom: 346);
  });

  int brightest(Uint8List rgb) => rgb.fold(0, math.max);

  Uint8List showWith({required bool sound}) {
    final p = StudioProject();
    p.clips.add(StudioClip(
        id: 'w', track: 1, startMs: 0, durMs: 10000, kind: ClipKind.color, colorA: 0xFFFFFFFF, sound: sound));
    return p.encode(zoneLeds: e.zoneCounts());
  }

  test('the sound flag is kept in the project file and in bit 7 of byte 29', () {
    final c = StudioClip(id: 'a', track: 0, startMs: 0, durMs: 1000, sound: true, motion: ClipMotion.wiggle);
    expect(StudioClip.fromJson(c.toJson()).sound, isTrue);
    expect(StudioClip.fromJson(StudioClip(id: 'b', track: 0, startMs: 0, durMs: 1).toJson()).sound, isFalse);
    final p = StudioProject()..clips.add(c);
    final bin = p.encode();
    expect(bin[16 + 29], 0x80 | (ClipMotion.wiggle.index << 4));
  });

  test('a sound clip is dark in silence and lights up with loud music', () {
    e.loadShow(showWith(sound: true));
    e.audio(on: true, volume: 0, bands: List.filled(16, 0));
    for (var t = 0; t < 1000; t += 30) {
      e.render(t);
    }
    expect(brightest(e.render(1000)), lessThan(10));
    e.audio(on: true, volume: 0.9, bands: List.filled(16, 200));
    expect(brightest(e.render(1030)), greaterThan(200));
    // Music stops: it fades out within about half a second.
    e.audio(on: true, volume: 0, bands: List.filled(16, 0));
    for (var t = 1060; t <= 1700; t += 30) {
      e.render(t);
    }
    expect(brightest(e.render(1730)), lessThan(10));
  });

  test('without a microphone a sound clip plays at full light', () {
    e.loadShow(showWith(sound: true));
    e.audio(on: false);
    expect(brightest(e.render(500)), 255);
  });

  test('clips without the flag ignore the sound', () {
    e.loadShow(showWith(sound: false));
    e.audio(on: true, volume: 0, bands: List.filled(16, 0));
    expect(brightest(e.render(500)), 255);
  });
}
