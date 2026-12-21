import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import 'look.dart';
import 'planner/library_screen.dart';
import 'planner/planner_screen.dart';
import 'planner/strip_draw_dialog.dart';
import 'planner/svg_import.dart';
import 'strings.dart';

/// Development entry: opens the planner screens directly (screenshots in
/// the cloud). PF_TAB = planner tab, PF_SCREEN = lib | svg | strip, PF_SVG = file,
/// PF_COLOR / PF_WIDTH for strip.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  S.lang.value = env['PF_LANG'] ?? 'es';
  final tab = int.tryParse(env['PF_TAB'] ?? '') ?? 0;
  Widget home = PlannerScreen(initialTab: tab);
  if (env['PF_SCREEN'] == 'lib') home = LibraryScreen(library: defaultLibrary());
  if (env['PF_SCREEN'] == 'svg') {
    final path = env['PF_SVG']!;
    final text = File(path).readAsStringSync();
    final d = path.toLowerCase().endsWith('.dxf') ? readDxf(text) : readSvg(text);
    home = Scaffold(
        body: SvgImportDialog(design: d.withWidth(double.tryParse(env['PF_WIDTH'] ?? '') ?? 2000), library: defaultLibrary(), defaultLight: 'led-ws2811-12v-60'));
  }
  if (env['PF_SCREEN'] == 'strip') {
    // The biggest part of the drawing, on 30 LED/m strip. PF_COLOR keeps
    // one line colour (e.g. #409a47) and PF_WIDTH sets the width in mm.
    var d = readSvg(File(env['PF_SVG']!).readAsStringSync());
    if (env['PF_COLOR'] case final c?) d = d.onlyColors({c});
    final width = double.tryParse(env['PF_WIDTH'] ?? '') ?? 2500;
    d = d.withWidth(width);
    d = env['PF_COLOR'] == null ? d.mergeTouching() : d.groupNear(20);
    final part = d.parts.reduce((a, b) => a.areaMm2 >= b.areaMm2 ? a : b);
    final lib = defaultLibrary();
    home = Scaffold(
        body: StripDrawDialog(
      group: PlanGroup(name: part.name, componentId: 'led-ws2812b-5v-30', mode: GroupMode.fill, spacingCm: 3, shape: part.simplified(0.3).lines),
      light: lib.byId('led-ws2812b-5v-30')!,
    ));
  }
  runApp(MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(Brightness.light), home: home));
}
