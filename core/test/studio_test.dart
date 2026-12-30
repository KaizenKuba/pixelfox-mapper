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

    // Speed 192 = 2x: at 1.5 s of 4 s the picture is already in its second half.
    p.clips.single.speed = 192;
    e.loadShow(p.encode(zoneLeds: e.zoneCounts()));
    expect(on.every((i) => at(e.render(1500), i) == 0x0000FF), isTrue);
    // My colours: red becomes colour A... after the shift, never plain red.
    p.clips.single
      ..speed = 128
      ..tint = true
      ..colorA = 0xFF00FF00
      ..colorB = 0xFF00FF00;
    e.loadShow(p.encode(zoneLeds: e.zoneCounts()));
    expect(on.every((i) => at(e.render(500), i) == 0x00FF00), isTrue);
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

  test('direction and moving position (gradient and picture)', () {
    final p = StudioProject();
    final clip = StudioClip(
        id: 'g', track: 2, startMs: 0, durMs: 4000, kind: ClipKind.color,
        colorA: 0xFFFF0000, colorB: 0xFF0000FF, tint: true, direction: ClipDirection.y);
    p.clips.add(clip);
    final back = StudioProject.fromJsonText(p.toJsonText()).clips.single;
    expect(back.direction, ClipDirection.y);
    expect(e.loadShow(back.direction == ClipDirection.y ? p.encode(zoneLeds: e.zoneCounts()) : Uint8List(0)), 4000);
    final z = e.zones();
    final on = [for (var i = 0; i < leds.length; i++) if (z[i] != 255 && leds[i] != null) i];
    on.sort((a, b) => leds[a]!.y.compareTo(leds[b]!.y));
    final top = on.first, bottom = on.last;
    var rgb = e.render(1000);
    expect(rgb[top * 3], greaterThan(rgb[top * 3 + 2]), reason: 'top is red (A)');
    expect(rgb[bottom * 3 + 2], greaterThan(rgb[bottom * 3]), reason: 'bottom is blue (B)');

    // Circular: the LED nearest the centre is A, a corner LED is B.
    clip.direction = ClipDirection.circular;
    e.loadShow(p.encode(zoneLeds: e.zoneCounts()));
    rgb = e.render(1000);
    final xs = on.map((i) => leds[i]!.x), ys = on.map((i) => leds[i]!.y);
    final cx = (xs.reduce(math.min) + xs.reduce(math.max)) / 2, cy = (ys.reduce(math.min) + ys.reduce(math.max)) / 2;
    double d(int i) => math.pow(leds[i]!.x - cx, 2) + math.pow(leds[i]!.y - cy, 2).toDouble();
    on.sort((a, b) => d(a).compareTo(d(b)));
    expect(rgb[on.first * 3], greaterThan(rgb[on.first * 3 + 2]));
    expect(rgb[on.last * 3 + 2], greaterThan(rgb[on.last * 3]));

    // Moving position: the same LED changes colour over time.
    clip.direction = ClipDirection.x;
    clip.motion = ClipMotion.sawtooth;
    clip.rate = 5; // half a cycle per second
    e.loadShow(p.encode(zoneLeds: e.zoneCounts()));
    final a = e.render(0), b = e.render(1000);
    final changed = on.where((i) => (a[i * 3] - b[i * 3]).abs() > 60).length;
    expect(changed, greaterThan(on.length ~/ 3));
    clip.motion = ClipMotion.wiggle;
    e.loadShow(p.encode(zoneLeds: e.zoneCounts()));
    final w1 = e.render(300), w2 = e.render(1300);
    expect(on.where((i) => (w1[i * 3] - w2[i * 3]).abs() > 30).length, greaterThan(on.length ~/ 5));

    // Angle 90 degrees on X = top to bottom, like Y.
    clip
      ..motion = ClipMotion.none
      ..amount = 192;
    e.loadShow(p.encode(zoneLeds: e.zoneCounts()));
    final r90 = e.render(500);
    final byY = [...on]..sort((a, b) => leds[a]!.y.compareTo(leds[b]!.y));
    expect(r90[byY.first * 3], greaterThan(r90[byY.first * 3 + 2]));
    expect(r90[byY.last * 3 + 2], greaterThan(r90[byY.last * 3]));
    clip.amount = 128;

    // Picture rows along X: left LEDs get the top row, right LEDs the bottom row.
    final im = img.Image(width: 1, height: 2);
    im.setPixelRgb(0, 0, 255, 0, 0);
    im.setPixelRgb(0, 1, 0, 255, 0);
    final pic = StudioImage.decode('p', 'two rows', img.encodePng(im))!;
    final q = StudioProject(images: [pic]);
    q.clips.add(StudioClip(
        id: 'i', track: 2, startMs: 0, durMs: 2000, kind: ClipKind.image, imageId: 'p', direction: ClipDirection.x));
    e.loadShow(q.encode(zoneLeds: e.zoneCounts()));
    rgb = e.render(500);
    on.sort((a, b) => leds[a]!.x.compareTo(leds[b]!.x));
    expect(at(rgb, on.first), 0xFF0000);
    expect(at(rgb, on.last), 0x00FF00);
  });

  test('hand painting: painted LEDs over the track below, the rest see-through', () {
    final n = leds.length;
    final paint = List<int>.filled(n, 0);
    for (var i = 0; i < 100; i++) {
      paint[i] = 0xFFFF0000; // LEDs 0..99 painted red
    }
    paint[100] = 0x800000FF; // half-covering blue
    final p = StudioProject();
    p.clips.add(StudioClip(
        id: 'g', track: 2, startMs: 0, durMs: 4000, kind: ClipKind.color, colorA: 0xFF00FF00));
    p.clips.add(StudioClip(id: 'p', track: 0, startMs: 0, durMs: 4000, kind: ClipKind.paint, paint: paint));
    expect(e.loadShow(p.encode(zoneLeds: e.zoneCounts())), 4000);
    final rgb = e.render(1000);
    final z = e.zones();
    for (var i = 0; i < 100; i++) {
      // Painting on the text track: only the text LEDs among 0..99.
      if (z[i] == 1) expect(at(rgb, i), 0xFF0000, reason: 'painted LED $i');
    }
    // Text LEDs not painted show the green track below.
    final unpainted = [for (var i = 101; i < n; i++) if (z[i] == 1) i];
    expect(unpainted, isNotEmpty);
    expect(unpainted.every((i) => at(rgb, i) == 0x00FF00), isTrue);

    // Same on the whole-sign track: all painted LEDs, 100 half blue / half green.
    p.clips[1].track = 1; // painting on the middle track, made whole-sign
    p.tracks[1].zone = Zone.all;
    e.loadShow(p.encode(zoneLeds: e.zoneCounts()));
    final all = e.render(1000);
    for (var i = 0; i < 100; i++) {
      if (z[i] != 255) expect(at(all, i), 0xFF0000, reason: 'LED $i');
    }
    final mixed = at(all, 100);
    expect((mixed >> 8) & 255, inInclusiveRange(100, 155), reason: 'half green');
    expect(mixed & 255, inInclusiveRange(100, 155), reason: 'half blue');

    // Saved and opened again: the painting is the same.
    final again = StudioProject.fromJsonText(p.toJsonText());
    expect(again.clips.firstWhere((c) => c.kind == ClipKind.paint).paint, paint);
  });

  test('outputs (relays) are on only during their clips', () {
    final p = StudioProject();
    p.clips.add(StudioClip(id: 'f', track: 2, startMs: 0, durMs: 6000, fx: 2, name: 'PF Fire'));
    p.clips.add(StudioClip(id: 'o1', track: 0, startMs: 1000, durMs: 2000, kind: ClipKind.output, fx: 0));
    p.clips.add(StudioClip(id: 'o2', track: 1, startMs: 2000, durMs: 3000, kind: ClipKind.output, fx: 7));
    expect(e.loadShow(p.encode(zoneLeds: e.zoneCounts())), 6000);
    final fireOnly = StudioProject()..clips.add(p.clips.first.copy());
    e.render(500);
    expect(e.outputs, 0);
    e.render(1500);
    expect(e.outputs, 1);
    e.render(2500);
    expect(e.outputs, 1 | 128);
    final withRelay = e.render(4000);
    expect(e.outputs, 128);
    e.render(5500);
    expect(e.outputs, 0);
    // Output clips draw nothing.
    e.loadShow(fireOnly.encode(zoneLeds: e.zoneCounts()));
    expect(e.render(4000), withRelay);
  });

  test('LED groups: a track lights only its group, pictures use the group\'s LEDs', () {
    final z = e.zones();
    final on = [for (var i = 0; i < leds.length; i++) if (z[i] != 255) i];
    // Two groups: a few LEDs of the logo, and every 3rd LED of the text.
    final g1 = StudioGroup('ears', 'Orejas', on.take(40).toList());
    final g2 = StudioGroup('t3', 'Texto 1/3', [for (final i in on) if (z[i] == 1 && i % 3 == 0) i]);
    final p = StudioProject(groups: [g1, g2], map: SignMap(leds, textFrom: textFrom));
    p.tracks
      ..clear()
      ..addAll([
        StudioTrack('Orejas', Zone.all, group: 'ears'),
        StudioTrack('Texto', Zone.all, group: 't3'),
        StudioTrack('Todo', Zone.all),
      ]);
    p.clips.add(StudioClip(id: 'a', track: 0, startMs: 0, durMs: 4000, kind: ClipKind.color, colorA: 0xFFFF0000));
    p.clips.add(StudioClip(id: 'b', track: 1, startMs: 0, durMs: 4000, kind: ClipKind.color, colorA: 0xFF00FF00));
    expect(p.zoneCode(p.tracks[0]), 3);
    expect(p.zoneCode(p.tracks[1]), 4);
    expect(e.loadShow(p.encode(zoneLeds: e.zoneCounts())), 4000);
    final rgb = e.render(1000);
    for (final i in on) {
      final want = g1.leds.contains(i)
          ? 0xFF0000
          : g2.leds.contains(i)
              ? 0x00FF00
              : 0;
      expect(at(rgb, i), want, reason: 'LED $i');
    }
    // Sequential gradient over a group runs along that group only: its
    // first LED gets colour A, its last colour B.
    final grad = StudioProject(groups: [g1], map: SignMap(leds, textFrom: textFrom),
        tracks: [StudioTrack('g', Zone.all, group: 'ears')]);
    grad.clips.add(StudioClip(id: 'g', track: 0, startMs: 0, durMs: 4000, kind: ClipKind.color,
        tint: true, direction: ClipDirection.sequential, colorA: 0xFFFF0000, colorB: 0xFF0000FF));
    e.loadShow(grad.encode(zoneLeds: e.zoneCounts()));
    final g = e.render(1000);
    expect(g[g1.leds.first * 3], greaterThan(240));
    expect(g[g1.leds.last * 3 + 2], greaterThan(220));
    expect(at(g, on[60]), 0, reason: 'outside the group stays dark');
    // Project file keeps the groups and the track's group.
    final back = StudioProject.fromJsonText(p.toJsonText());
    expect(back.groups.map((g) => g.leds.length), [40, g2.leds.length]);
    expect(back.tracks[1].group, 't3');
  });

  test('LED numbers as text: ranges both ways', () {
    expect(StudioGroup.parseRanges('0-3, 7;9 12-10 x 5-'), [0, 1, 2, 3, 7, 9, 10, 11, 12]);
    expect(StudioGroup.rangesText([5, 1, 2, 3, 9]), '1-3, 5, 9');
    expect(StudioGroup.parseRanges('0-1000', max: 10).length, 10);
  });

  test('relays on their own track play over the light tracks', () {
    final p = StudioProject();
    final t = p.outputTrack();
    expect(p.tracks[t].outputs, isTrue);
    expect(p.outputTrack(), t, reason: 'made only once');
    p.clips.add(StudioClip(id: 'f', track: 2, startMs: 0, durMs: 8000, fx: 2, name: 'PF Fire'));
    p.clips.add(StudioClip(id: 'o', track: t, startMs: 3100, durMs: 400, kind: ClipKind.output, fx: 2));
    e.loadShow(p.encode(zoneLeds: e.zoneCounts()));
    e.render(3000);
    expect(e.outputs, 0);
    e.render(3200);
    expect(e.outputs, 4, reason: 'smoke pulse in the middle of the fire clip');
    e.render(3600);
    expect(e.outputs, 0);
  });

  test('new shows: outputs on top, all LEDs below, no logo or text', () {
    final p = StudioProject(tracks: StudioProject.startTracks());
    expect(p.tracks.first.outputs, isTrue);
    expect(p.tracks.any((t) => t.zone != Zone.all), isFalse);
    expect(p.outputTrack(), 0);
    expect(p.firstLightTrack, 1);
    // A project without an outputs lane gets it on top; clips keep their track.
    final q = StudioProject(tracks: [StudioTrack('a', Zone.all), StudioTrack('b', Zone.all)]);
    q.clips.add(StudioClip(id: 'x', track: 1, startMs: 0, durMs: 1000, kind: ClipKind.color));
    expect(q.outputTrack(), 0);
    expect(q.tracks[q.clips.first.track].name, 'b');
  });

  test('hidden tracks are not sent', () {
    final p = StudioProject();
    p.clips.add(StudioClip(id: 'a', track: 1, startMs: 0, durMs: 2000, kind: ClipKind.color));
    p.tracks[1].visible = false;
    final bin = p.encode();
    expect(ByteData.sublistView(bin).getUint16(6, Endian.little), 0);
  });

  test('designer: colours over the sign, waves, JSON round trip', () {
    final c = StudioClip(id: 'd', track: 2, startMs: 0, durMs: 4000, kind: ClipKind.design,
        direction: ClipDirection.x,
        design: DesignParams(colors: [0xFFFF0000, 0xFF0000FF], hard: true));
    final p = StudioProject(clips: [c]);
    expect(e.loadShow(p.encode(zoneLeds: e.zoneCounts())), 4000);
    final rgb = e.render(1000);
    final z = e.zones();
    var red = 0, blue = 0;
    for (var i = 0; i < leds.length; i++) {
      if (z[i] == 255) continue;
      final v = at(rgb, i);
      expect(v == 0xFF0000 || v == 0x0000FF, isTrue, reason: 'LED $i = ${v.toRadixString(16)}');
      // Left half red, right half blue (hard steps along X).
      if (v == 0xFF0000) {
        red++;
        expect(leds[i]!.x, lessThan(leds.map((q) => q!.x).reduce(math.max) * 0.55));
      } else {
        blue++;
      }
    }
    expect(red, greaterThan(50));
    expect(blue, greaterThan(50));

    // Pulse waves: some LEDs dark, some lit.
    c.design!
      ..wave = DesignWave.pulse
      ..repeat = 40
      ..width = 80;
    e.loadShow(p.encode(zoneLeds: e.zoneCounts()));
    final w = e.render(1000);
    final lit = [for (var i = 0; i < leds.length; i++) if (z[i] != 255 && at(w, i) != 0) i];
    expect(lit.length, inInclusiveRange(60, leds.length - 60));

    final back = StudioClip.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    expect(back.design!.toJson(), c.design!.toJson());
    expect(back.design!.bytes(), c.design!.bytes());
  });

  test('wipe transition lights the sign from left to right', () {
    final c = StudioClip(id: 'w', track: 2, startMs: 0, durMs: 6000, kind: ClipKind.design,
        direction: ClipDirection.x, fadeInMs: 2000, transIn: ClipTransition.wipe,
        design: DesignParams(colors: [0xFFFFFFFF]));
    final p = StudioProject(clips: [c]);
    e.loadShow(p.encode(zoneLeds: e.zoneCounts()));
    final mid = e.render(1000), done = e.render(3000);
    final z = e.zones();
    final maxX = leds.map((q) => q!.x).reduce(math.max);
    for (var i = 0; i < leds.length; i++) {
      if (z[i] == 255) continue;
      expect(at(done, i), 0xFFFFFF);
      if (leds[i]!.x < maxX * 0.2) expect(at(mid, i), 0xFFFFFF, reason: 'left LED $i on at 1 s');
      if (leds[i]!.x > maxX * 0.8) expect(at(mid, i), 0, reason: 'right LED $i still off at 1 s');
    }
  });

  test('black on an upper track turns off the LEDs of the track below (Mamfred 30.12)', () {
    final black = designPresets.firstWhere((d) => d.id == 'c-negro');
    final red = designPresets.firstWhere((d) => d.id == 'c-rojo');
    final top = StudioClip(id: 'b', track: 0, startMs: 0, durMs: 4000);
    final low = StudioClip(id: 'r', track: 1, startMs: 0, durMs: 4000);
    black.applyTo(top);
    red.applyTo(low);
    top
      ..fadeInMs = 0
      ..fadeOutMs = 0;
    low
      ..fadeInMs = 0
      ..fadeOutMs = 0;
    final p = StudioProject(tracks: [StudioTrack('a', Zone.all), StudioTrack('b', Zone.all)], clips: [top, low]);
    e.loadShow(p.encode(zoneLeds: e.zoneCounts()));
    expect(e.render(2000).fold<int>(0, (a, v) => a + v), 0);
  });

  test('100+ built-in designs, all different and all light up', () {
    expect(designPresets.length, greaterThanOrEqualTo(100));
    expect(designPresets.map((d) => d.id).toSet().length, designPresets.length);
    final seen = <String>{};
    for (final d in designPresets) {
      final c = StudioClip(id: 'x', track: 2, startMs: 0, durMs: 8000);
      d.applyTo(c);
      final p = StudioProject(clips: [c]);
      e.loadShow(p.encode(zoneLeds: e.zoneCounts()));
      var sum = 0;
      final frames = BytesBuilder();
      for (var t = 250; t < 8000; t += 237) {
        final f = e.render(t);
        frames.add(f);
        for (final v in f) {
          sum += v;
        }
      }
      if (d.id == 'c-negro') {
        expect(sum, 0, reason: 'black = LEDs off');
      } else {
        expect(sum, greaterThan(0), reason: '${d.id} is dark');
      }
      seen.add(base64Encode(frames.toBytes()));
      final j = DesignPreset.fromJson(jsonDecode(jsonEncode(d.toJson())) as Map<String, dynamic>);
      expect(j.params.bytes(), d.params.bytes());
    }
    expect(seen.length, designPresets.length, reason: 'two designs look the same');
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
