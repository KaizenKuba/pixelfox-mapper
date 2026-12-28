import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import 'look.dart';
import 'planner/library_screen.dart';
import 'planner/planner_screen.dart';
import 'planner/strip_draw_dialog.dart';
import 'planner/svg_import.dart';
import 'screens/board_led_screen.dart';
import 'screens/board_setup_card.dart';
import 'strings.dart';
import 'wled/wled_client.dart';
import 'studio/studio_screen.dart';
import 'studio/video_record_dialog.dart';

/// Development entry: opens the planner screens directly (screenshots in
/// the cloud). PF_TAB = planner tab, PF_SCREEN = lib | svg | strip | studio, PF_SVG = file,
/// PF_COLOR / PF_WIDTH for strip; PF_SCREEN = video (PF_VIDEO file, PF_MAP
/// ledmap.json) | board (Wi-Fi and LED step after the USB install) |
/// boardled (Placa y LED, PF_WLED host:port).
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
      body: SvgImportDialog(
        design: d.withWidth(double.tryParse(env['PF_WIDTH'] ?? '') ?? 2000),
        library: defaultLibrary(),
        defaultLight: 'led-ws2811-12v-60',
      ),
    );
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
        group: PlanGroup(
          name: part.name,
          componentId: 'led-ws2812b-5v-30',
          mode: GroupMode.fill,
          spacingCm: 3,
          shape: part.simplified(0.3).lines,
        ),
        light: lib.byId('led-ws2812b-5v-30')!,
      ),
    );
  }
  if (env['PF_SCREEN'] == 'studio') {
    final host = env['PF_WLED'];
    home = StudioScreen(wled: host == null ? null : WledClient(host));
  }
  if (env['PF_SCREEN'] == 'boardled') home = BoardLedScreen(wled: WledClient(env['PF_WLED'] ?? '127.0.0.1:8099'));
  if (env['PF_SCREEN'] == 'board') {
    home = Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: BoardSetupCard(port: 'COM5', onConnect: (_) {}),
      ),
    );
  }
  if (env['PF_SCREEN'] == 'video') {
    final m = jsonDecode(File(env['PF_MAP']!).readAsStringSync()) as Map<String, dynamic>;
    final w = (m['width'] as num).toInt();
    final cells = [for (final v in m['map'] as List) (v as num).toInt()];
    final count = cells.fold(0, (a, b) => b > a ? b : a) + 1;
    final leds = List<math.Point<double>?>.filled(count, null);
    for (var i = 0; i < cells.length; i++) {
      if (cells[i] >= 0) leds[cells[i]] = math.Point((i % w).toDouble(), (i ~/ w).toDouble());
    }
    home = Builder(
      builder: (c) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () => showVideoRecordDialog(c, SignMap(leds), file: env['PF_VIDEO']),
            child: const Text('video'),
          ),
        ),
      ),
    );
  }
  runApp(MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(Brightness.light), home: home));
}
