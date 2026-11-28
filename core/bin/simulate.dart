// Runs a full fake scan on a sign map and writes what the phone would make.
//
//   dart run bin/simulate.dart [map.json] [out-folder] [--ws2811] [--noisy]
//
// Output: ledmap.json (upload to WLED), scan-full.png (the "all on" photo
// with found LEDs marked), bit-photos/*.png, report.txt.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';

void main(List<String> args) {
  final flags = args.where((a) => a.startsWith('--')).toSet();
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final mapPath = pos.isNotEmpty ? pos[0] : 'test/data/fox_map.json';
  final outDir = Directory(pos.length > 1 ? pos[1] : 'sim-out')
    ..createSync(recursive: true);

  final j = jsonDecode(File(mapPath).readAsStringSync());
  final leds = [
    for (final p in j['leds'] as List)
      math.Point((p[0] as num).toDouble(), (p[1] as num).toDouble())
  ];
  final noisy = flags.contains('--noisy');
  final ws2811 = flags.contains('--ws2811');
  final sign = SimulatedSign(
    leds,
    imageWidth: ws2811 ? 2400 : 1200,
    imageHeight: ws2811 ? 1600 : 800,
    ledsPerPixel: ws2811 ? 3 : 1,
    subSpacing: 7,
    ambient: noisy ? 90 : 30,
    noise: noisy ? 9 : 4,
    peak: noisy ? 120 : 190,
    rotationDeg: noisy ? 4 : 0,
    reflection: noisy,
    dead: {for (final d in (j['dead'] as List? ?? const [])) d as int},
  );

  final plan = ScanPlan(leds.length);
  final sw = Stopwatch()..start();
  final photos = <GrayImage>[];
  for (var i = 0; i < plan.frames.length; i++) {
    photos.add(sign.photo(plan.mask(plan.frames[i]), shot: i));
  }
  final tPhotos = sw.elapsedMilliseconds;
  final result = ScanDecoder(plan).decode(photos);
  final tDecode = sw.elapsedMilliseconds - tPhotos;
  final map = const LedMapBuilder().build(j['name'] as String? ?? 'Sign', result.found);

  File('${outDir.path}/ledmap.json').writeAsStringSync(map.toWledJson());
  final bitDir = Directory('${outDir.path}/bit-photos')..createSync();
  for (var i = 0; i < photos.length; i++) {
    final name = '${(i + 1).toString().padLeft(2, '0')}-${plan.frames[i]}'
        .replaceAll("'", '-inv');
    File('${bitDir.path}/$name.png').writeAsBytesSync(_png(photos[i]));
  }
  File('${outDir.path}/scan-full.png')
      .writeAsBytesSync(_pngMarked(photos[1], result.found.values));

  final exp = sign.expected;
  var worst = 0.0, sum = 0.0;
  result.found.forEach((i, p) {
    final e = exp[i].distanceTo(math.Point(p.x, p.y));
    worst = math.max(worst, e);
    sum += e;
  });
  final report = StringBuffer()
    ..writeln('Pixel Fox Mapper - simulated scan')
    ..writeln('map: $mapPath  (${leds.length} LEDs)')
    ..writeln('mode: ${ws2811 ? "WS2811 (3 LEDs per pixel)" : "WS2812B"}'
        '${noisy ? ", bright room + noise + 4 deg tilt + window reflection" : ""}')
    ..writeln('photos: ${plan.photoCount} (${plan.bits} bits x 2 + dark + full)')
    ..writeln('found: ${result.found.length} / ${leds.length}'
        '  missing: ${result.missing.isEmpty ? "none" : result.missing.join(",")}')
    ..writeln('position error: mean ${(sum / math.max(1, result.found.length)).toStringAsFixed(2)} px,'
        ' worst ${worst.toStringAsFixed(2)} px')
    ..writeln('ledmap: ${map.width} x ${map.height} grid, '
        '${map.moved} LEDs nudged, ${map.dropped.length} dropped')
    ..writeln('time: render $tPhotos ms, decode $tDecode ms');
  File('${outDir.path}/report.txt').writeAsStringSync(report.toString());
  stdout.write(report);
}

Uint8List _png(GrayImage img) => _encode(img.width, img.height, 0, 1, (y, row) {
      row.setRange(0, img.width, img.data, y * img.width);
    });

Uint8List _pngMarked(GrayImage img, Iterable<LedPoint> pts) {
  final w = img.width, h = img.height;
  final rgb = Uint8List(w * h * 3);
  for (var i = 0; i < w * h; i++) {
    rgb[i * 3] = rgb[i * 3 + 1] = rgb[i * 3 + 2] = img.data[i];
  }
  for (final p in pts) {
    final cx = p.x.round(), cy = p.y.round();
    for (var d = -4; d <= 4; d++) {
      for (final (x, y) in [(cx + d, cy), (cx, cy + d)]) {
        if (x < 0 || y < 0 || x >= w || y >= h || d.abs() < 2) continue;
        final k = (y * w + x) * 3;
        rgb[k] = 0xC9;
        rgb[k + 1] = 0x5A;
        rgb[k + 2] = 0x1E;
      }
    }
  }
  return _encode(w, h, 2, 3, (y, row) {
    row.setRange(0, w * 3, rgb, y * w * 3);
  });
}

Uint8List _encode(int w, int h, int colorType, int channels,
    void Function(int y, Uint8List row) fill) {
  final raw = BytesBuilder();
  final row = Uint8List(w * channels);
  for (var y = 0; y < h; y++) {
    fill(y, row);
    raw.addByte(0);
    raw.add(row);
  }
  final out = BytesBuilder()
    ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void chunk(String type, List<int> data) {
    final t = ascii.encode(type);
    out.add(_u32(data.length));
    out.add(t);
    out.add(data);
    out.add(_u32(_crc([...t, ...data])));
  }

  chunk('IHDR', [..._u32(w), ..._u32(h), 8, colorType, 0, 0, 0]);
  chunk('IDAT', ZLibCodec(level: 6).encode(raw.takeBytes()));
  chunk('IEND', []);
  return out.takeBytes();
}

List<int> _u32(int v) => [(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255];

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}
