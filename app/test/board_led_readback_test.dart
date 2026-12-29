import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_mapper/screens/board_led_screen.dart';
import 'package:pixelfox_mapper/wled/wled_client.dart';

/// A small WLED board: keeps what /json/cfg and /upload get, like WLED 16
/// (hw.led.ins replaces the outputs, hw.led.matrix the grid).
class FakeBoard {
  /// A board that forgets every LED change (what an erased and reinstalled
  /// board looks like).
  final bool forget;

  /// A board that keeps the LEDs but not the microphone.
  final bool forgetMic;

  /// What /json/info reports as the chip ("esp32" = classic).
  final String arch;
  FakeBoard({this.forget = false, this.forgetMic = false, this.arch = 'esp32'});

  Map<String, dynamic> led = {
    'total': 782,
    'maxpwr': 0,
    'ins': [
      {'start': 0, 'len': 782, 'pin': [16], 'order': 0, 'type': 22, 'maxpwr': 0, 'ledma': 55},
    ],
  };
  Map<String, dynamic> um = {};
  final files = <String, String>{};
  final posts = <String>[];

  late final client = MockClient((r) async {
    if (r.method == 'POST' && r.url.path == '/upload') {
      final body = r.body;
      final name = RegExp(r'filename="([^"]+)"').firstMatch(body)?.group(1) ?? '?';
      final start = body.indexOf('\r\n\r\n') + 4;
      final end = body.lastIndexOf('\r\n--');
      if (!forget) files[name.startsWith('/') ? name : '/$name'] = body.substring(start, end);
      return http.Response('ok', 200);
    }
    if (r.method == 'POST' && r.url.path == '/json/cfg') {
      posts.add(r.body);
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final hw = (j['hw'] as Map?)?['led'] as Map?;
      if (!forget && hw != null) {
        for (final k in hw.keys) {
          led[k as String] = hw[k];
        }
      }
      if (!forget && !forgetMic && j['um'] is Map) um = {...um, ...(j['um'] as Map).cast<String, dynamic>()};
      return http.Response('{"success":true}', 200);
    }
    if (r.method == 'POST') return http.Response('{"success":true}', 200);
    if (r.url.path == '/json/cfg') return http.Response(jsonEncode({'hw': {'led': led}, 'um': um}), 200);
    if (r.url.path == '/json/info') {
      return http.Response(jsonEncode({'leds': {'count': 782}, 'brand': 'WLED', 'arch': arch}), 200);
    }
    final f = files[r.url.path];
    if (f != null) return http.Response(f, 200);
    return http.Response('not found', 404);
  });
}

Future<void> _openAndSaveTree(WidgetTester tester, FakeBoard b) async {
  tester.view.physicalSize = const Size(1400, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  Future<void> run(Future<void> Function() f) => http.runWithClient(f, () => b.client);
  await run(() async {
    await tester.pumpWidget(MaterialApp(home: BoardLedScreen(wled: WledClient('127.0.0.1'))));
    await tester.pumpAndSettle();
    // Mamfred's steps (28.12): remove the strip, add a 23×34 matrix by
    // columns on GPIO 2, save.
    await tester.tap(find.byTooltip('Quitar').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ Matriz'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Ancho'), '23');
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Alto'), '34');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Por columnas'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Pin'), '2');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar en la placa'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
  });
}

void main() {
  testWidgets('the board is read back after saving and confirms the tree matrix', (tester) async {
    final b = FakeBoard();
    await _openAndSaveTree(tester, b);
    expect(find.textContaining('✓ La placa confirmó lo guardado: pin 2: 782 LED, matriz 23×34 por columnas'), findsOneWidget);
    expect(b.files['/ledmap.json'], contains('"width":23,"height":34'));
  });

  testWidgets('a board that did not keep the settings is shown in red with what it has', (tester) async {
    final b = FakeBoard(forget: true);
    await _openAndSaveTree(tester, b);
    expect(find.textContaining('La placa NO quedó como lo guardaste'), findsOneWidget);
    expect(find.textContaining('pin 16, no el 2'), findsOneWidget);
    expect(find.textContaining('no tiene matriz'), findsOneWidget);
    expect(find.textContaining('✓'), findsNothing);
  });

  testWidgets('an analog MAX4466 on pin 34 is saved as AudioReactive type 0', (tester) async {
    final b = FakeBoard();
    tester.view.physicalSize = const Size(1400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: BoardLedScreen(wled: WledClient('127.0.0.1'))));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Analógico MAX4466 (1 cable)'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Pin (OUT)'), '34');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar en la placa'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
    }, () => b.client);
    final ar = (b.um['AudioReactive'] as Map).cast<String, dynamic>();
    expect((ar['digitalmic'] as Map)['type'], 0);
    expect((ar['analogmic'] as Map)['pin'], 34);
    expect(find.textContaining('✓ La placa confirmó'), findsOneWidget);
  });

  Future<void> saveAnalogMic(WidgetTester tester, FakeBoard b) async {
    tester.view.physicalSize = const Size(1400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: BoardLedScreen(wled: WledClient('127.0.0.1'))));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Analógico MAX4466 (1 cable)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar en la placa'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
    }, () => b.client);
  }

  testWidgets('a board that drops the microphone setting is reported in red', (tester) async {
    await saveAnalogMic(tester, FakeBoard(forgetMic: true));
    expect(find.textContaining('✓ La placa confirmó'), findsNothing);
    expect(find.textContaining('El micrófono no quedó'), findsOneWidget);
  });

  testWidgets('an ESP32-S3 does not offer the analog microphone', (tester) async {
    final b = FakeBoard(arch: 'ESP32-S3');
    tester.view.physicalSize = const Size(1400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: BoardLedScreen(wled: WledClient('127.0.0.1'))));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    }, () => b.client);
    expect(find.textContaining('no es una ESP32 clásica'), findsOneWidget);
    final seg = tester.widget<SegmentedButton<Object?>>(find.byWidgetPredicate((w) => w is SegmentedButton)).segments;
    expect(seg.last.enabled, isFalse);
  });

  testWidgets('the tree save also sets WLED 2D page: vertical, zig-zag, 23 x 34 (Mamfred 29.12)', (tester) async {
    final b = FakeBoard();
    await _openAndSaveTree(tester, b);
    final panel = ((b.led['matrix'] as Map)['panels'] as List).first as Map;
    expect(panel['w'], 23);
    expect(panel['h'], 34);
    expect(panel['v'], isTrue);
    expect(find.textContaining('✓ La placa confirmó'), findsOneWidget);
  });

  testWidgets('relay pins are saved, keep the other Pixel Fox settings and are read back', (tester) async {
    final b = FakeBoard();
    b.um = {
      'PixelFox': {'autoShowFx': 7, 'relayPins': [-1, -1, -1, -1, -1, -1, -1, -1], 'relayActiveLow': false, 'other': 3},
    };
    tester.view.physicalSize = const Size(1400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: BoardLedScreen(wled: WledClient('127.0.0.1'))));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Pines GPIO del relé 1, 2, 3…'), '25, 26');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar en la placa'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
    }, () => b.client);
    final pf = (b.um['PixelFox'] as Map).cast<String, dynamic>();
    expect(pf['relayPins'], [25, 26, -1, -1, -1, -1, -1, -1]);
    expect(pf['other'], 3);
    expect(find.textContaining('✓ La placa confirmó'), findsOneWidget);
  });
}
