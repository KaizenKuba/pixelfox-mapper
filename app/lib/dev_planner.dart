import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import 'look.dart';
import 'planner/library_screen.dart';
import 'planner/planner_screen.dart';
import 'planner/svg_import.dart';
import 'strings.dart';

/// Development entry: opens the planner screens directly (screenshots in
/// the cloud). PF_TAB = planner tab, PF_SCREEN = lib | svg, PF_SVG = file.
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
        body: SvgImportDialog(design: d.withWidth(2000), library: defaultLibrary(), defaultLight: 'led-ws2811-12v-60'));
  }
  runApp(MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(Brightness.light), home: home));
}
