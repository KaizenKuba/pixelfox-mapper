// Renders every built-in design as a strip (rows = LEDs, columns = time)
// into one PNG, to check the library by eye.
//   dart run tool/preset_sheet.dart <libpf_engine.so> <map.json> <out.png>
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as img;
import 'package:pixelfox_core/engine.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

void main(List<String> a) {
  final e = PfEngine.open(a[0]);
  final j = jsonDecode(File(a[1]).readAsStringSync()) as Map<String, dynamic>;
  final leds = [
    for (final p in j['leds'] as List) p == null ? null : math.Point((p[0] as num).toDouble(), (p[1] as num).toDouble())
  ];
  e.layout(leds, textFrom: a.length > 4 ? int.parse(a[4]) : 0);
  final zones = e.zoneCounts();
  const rows = 48, cols = 160, cw = 170, ch = 66;
  final list = designPresets;
  final per = 4;
  final sheet = img.Image(width: per * cw + 10, height: ((list.length + per - 1) ~/ per) * ch + 10);
  img.fill(sheet, color: img.ColorRgb8(255, 255, 255));
  final n = e.ledCount;
  for (var k = 0; k < list.length; k++) {
    final c = StudioClip(id: 'x', track: 0, startMs: 0, durMs: 8000);
    list[k].applyTo(c);
    final p = StudioProject(tracks: [StudioTrack('t', Zone.all)], clips: [c]);
    e.loadShow(p.encode(zoneLeds: zones));
    final x0 = 5 + (k % per) * cw, y0 = 5 + (k ~/ per) * ch;
    for (var col = 0; col < cols; col++) {
      final rgb = e.render(col * 8000 ~/ cols);
      for (var r = 0; r < rows; r++) {
        final i = (r * n) ~/ rows;
        sheet.setPixelRgb(x0 + col, y0 + r, rgb[i * 3], rgb[i * 3 + 1], rgb[i * 3 + 2]);
      }
    }
    img.drawString(sheet, '${k + 1} ${list[k].es}', font: img.arial14, x: x0, y: y0 + rows + 1, color: img.ColorRgb8(0, 0, 0));
  }
  File(a[2]).writeAsBytesSync(img.encodePng(sheet));
  print('${list.length} presets');
}
