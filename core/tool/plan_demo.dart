import 'dart:io';

import 'package:pixelfox_core/pixelfox_core.dart';

/// Prints the hardware plan of a .pfplan file (or the Pixel Fox example):
/// `dart run tool/plan_demo.dart [plan.pfplan]`
void main(List<String> args) {
  final plan = args.isEmpty ? SignPlan.example() : SignPlan.fromJsonText(File(args.first).readAsStringSync());
  final r = planSign(plan, defaultLibrary());
  print('${plan.title}: ${r.pixels} px, ${r.maxWatts.round()} W, ${r.controllerCount} x ${r.controller?.name}');
  for (final b in r.psus) {
    print('  ${b.count} x ${b.psu.name}  (load ${(b.loadPct * 100).round()} %)');
  }
  for (final f in r.feeds) {
    print('  feed ${r.groups[f.groupIndex].group.name}: ${f.amps.toStringAsFixed(2)} A, ${f.cable?.name}, '
        'fuse ${f.fuseAmps} A, drop ${(f.dropPct * 100).toStringAsFixed(1)} %');
  }
  for (final l in r.lines) {
    print('  ${l.comp.name}: ${l.qty} -> ${l.packs} x  ${money(l.costClp(plan.settings.usdRate, true))}');
  }
  print('parts ${money(r.partsCost)}, labour ${r.labourHours.toStringAsFixed(1)} h, total ${money(r.total)}');
  for (final w in r.warnings) {
    print('! ${w.es}');
  }
}
