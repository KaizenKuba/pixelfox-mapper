import 'dart:io';

import 'package:pixelfox_core/pixelfox_core.dart';

/// Builds a plan from an SVG (each part = a group on WS2812B 30/m, real
/// width in mm) and writes the plan, cut files and ledmap next to [out].
/// dart run tool/svg_plan_demo.dart logo.svg 1200 out_dir
void main(List<String> args) {
  final d = readSvg(File(args[0]).readAsStringSync()).withWidth(double.parse(args[1])).mergeTouching();
  final plan = SignPlan(title: 'Demo SVG', groups: [
    for (final p in d.parts)
      PlanGroup(name: p.name, componentId: 'led-ws2812b-5v-30', lengthM: p.lengthMm / 1000, shape: p.simplified(0.3).lines),
  ]);
  final r = planSign(plan, defaultLibrary());
  final l = SignLayout.fromResult(r);
  final out = args[2];
  File('$out/plan.pfplan').writeAsStringSync(plan.toJsonText());
  File('$out/corte.svg').writeAsStringSync(cutSvg(l, title: plan.title));
  File('$out/corte.dxf').writeAsStringSync(cutDxf(l));
  final m = l.ledMap('demo');
  File('$out/ledmap.json').writeAsStringSync(m.toWledJson());
  print('${d.parts.length} parts, ${l.pixelCount} px, placed ${l.placed}, map ${m.width}x${m.height}, '
      'moved ${m.moved}, dropped ${m.dropped.length}');
}
