import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pixelfox_core/engine.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

/// Builds the C++ engine (the ESP32 code) for this PC and plays shows
/// with it, so the studio file format is checked against the real player.
void main() {
  late PfEngine e;
  late List<math.Point<double>?> leds;
  const textFrom = 346;

  setUpAll(() async {
    final so = '${Directory.systemTemp.path}/libpf_engine_test.so';
    final r = await Process.run('g++', [
      '-O2', '-shared', '-fPIC', '-std=c++17', '-I', '../firmware/usermod_pixelfox',
      '../firmware/preview/pf_engine.cpp', '-o', so
    ]);
    if (r.exitCode != 0) fail('g++ failed: ${r.stderr}');
    e = PfEngine.open(so);
    final j = jsonDecode(File('test/data/fox_map.json').readAsStringSync()) as Map<String, dynamic>;
    leds = [
      for (final p in j['leds'] as List) math.Point((p[0] as num).toDouble(), (p[1] as num).toDouble())
    ];
    expect(e.layout(leds, textFrom: textFrom), greaterThan(5));
  });

  int at(Uint8List rgb, int i) => (rgb[i * 3] << 16) | (rgb[i * 3 + 1] << 8) | rgb[i * 3 + 2];

  test('effect names come from the engine', () {
    expect(e.effectCount, greaterThanOrEqualTo(27));
    expect(e.effectNames, contains('PF Fire'));
  });

  test('layers: text track over the whole sign, fades, show length', () {
    final p = StudioProject();
    p.clips.add(StudioClip(id: 'a', track: 2, startMs: 0, durMs: 6000, fx: 2, name: 'PF Fire'));
    p.clips.add(StudioClip(
        id: 'b', track: 0, startMs: 2000, durMs: 2000, kind: ClipKind.color, colorA: 0xFF00FF00));
    expect(e.loadShow(p.encode(zoneLeds: e.zoneCounts())), 6000);
    final rgb = e.render(3000);
    final z = e.zones();
    var text = 0, logoLit = 0;
    for (var i = 0; i < leds.length; i++) {
      if (z[i] == 1) {
        expect(at(rgb, i), 0x00FF00, reason: 'text LED $i');
        text++;
      } else if (z[i] == 0 && at(rgb, i) != 0) {
        logoLit++;
      }
    }
    expect(text, greaterThan(100));
    expect(logoLit, greaterThan(50), reason: 'fire still burns on the logo');
    // Outside the colour clip the text shows the fire again.
    final later = e.render(5000);
    expect(List.generate(leds.length, (i) => i).where((i) => z[i] == 1 && at(later, i) == 0x00FF00),
        isEmpty);
  });

  test('picture: rows are LEDs, columns are time', () {
    // 2 columns: left half red, right half blue; top rows white.
    final im = img.Image(width: 2, height: 4);
    for (var y = 0; y < 4; y++) {
      im.setPixelRgb(0, y, 255, 0, 0);
      im.setPixelRgb(1, y, 0, 0, 255);
    }
    final pic = StudioImage.decode('p', 'test', img.encodePng(im))!;
    final p = StudioProject(images: [pic]);
    p.clips.add(StudioClip(id: 'c', track: 2, startMs: 0, durMs: 4000, kind: ClipKind.image, imageId: 'p'));
    final bin = p.encode(zoneLeds: e.zoneCounts());
    expect(e.loadShow(bin), 4000);
    final first = e.render(500), second = e.render(3500);
    final z = e.zones();
    final on = [for (var i = 0; i < leds.length; i++) if (z[i] != 255) i];
    expect(on.every((i) => at(first, i) == 0xFF0000), isTrue);
    expect(on.every((i) => at(second, i) == 0x0000FF), isTrue);
  });

  test('picture over the sign and project file round trip', () {
    final im = img.Image(width: 64, height: 16);
    img.fill(im, color: img.ColorRgb8(255, 200, 0));
    final pic = StudioImage.decode('p', 'banner', img.encodePng(im))!;
    final p = StudioProject(images: [pic], map: SignMap(leds, textFrom: textFrom));
    p.clips.add(StudioClip(
        id: 'c', track: 1, startMs: 0, durMs: 3000, kind: ClipKind.image, imageId: 'p', overSign: true));
    final back = StudioProject.fromJsonText(p.toJsonText());
    expect(back.clips.single.overSign, isTrue);
    expect(back.images.single.width, 64);
    expect(back.map!.textFrom, textFrom);
    expect(e.loadShow(back.encode(zoneLeds: e.zoneCounts())), 3000);
    final rgb = e.render(1000);
    final z = e.zones();
    for (var i = 0; i < leds.length; i++) {
      if (z[i] == 0) expect(at(rgb, i), 0xFFC800);
      if (z[i] == 1) expect(at(rgb, i), 0);
    }
  });

  test('hidden tracks are not sent', () {
    final p = StudioProject();
    p.clips.add(StudioClip(id: 'a', track: 1, startMs: 0, durMs: 2000, kind: ClipKind.color));
    p.tracks[1].visible = false;
    final bin = p.encode();
    expect(ByteData.sublistView(bin).getUint16(6, Endian.little), 0);
  });

  test('sign photo turns like the map', () {
    // 4 x 2 photo, LED 0 at the top-left bright pixel.
    final gray = Uint8List.fromList([255, 0, 0, 0, 0, 0, 0, 0]);
    final (jpg, json) = signPhoto(4, 2, gray, {0: const math.Point(0, 0)}, 2, quarterTurns: 1);
    final back = img.decodeJpg(jpg)!;
    expect([back.width, back.height], [2, 4]);
    final leds = signPhotoLeds(json);
    expect(leds[0], const math.Point(1.0, 0.0)); // clockwise: top-left -> top-right
    expect(leds[1], isNull);
    expect(back.getPixel(1, 0).r, greaterThan(150));
  });
}
