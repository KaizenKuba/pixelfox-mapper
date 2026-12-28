import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:pixelfox_mapper/screens/board_led_screen.dart';
import 'package:pixelfox_mapper/wled/sign_loader.dart';
import 'package:pixelfox_mapper/wled/wled_client.dart';

import 'board_led_readback_test.dart' show FakeBoard;

/// Mamfred's tree as 0.38 left it (it worked): one output on GPIO 2 with
/// 782 LEDs, a 23×34 matrix by columns in zig-zag from the top left,
/// saved by the old "Matriz LED" screen (/pfmatrix.json + ledmap.json).
FakeBoard treeFrom038() {
  final m = MatrixLayout(23, 34, vertical: true);
  final b = FakeBoard();
  b.led = {
    'total': 782,
    'maxpwr': 0,
    'ins': [
      {'start': 0, 'len': 782, 'pin': [2], 'order': 0, 'type': 22, 'maxpwr': 0, 'ledma': 55},
    ],
    'matrix': {
      'mpc': 1,
      'panels': [
        {'w': 23, 'h': 34},
      ],
    },
  };
  b.files['/pfmatrix.json'] = jsonEncode(m.toJson());
  b.files['/ledmap.json'] = m.toLedMap('Pixel Fox').toWledJson();
  return b;
}

void main() {
  testWidgets('a tree set up with 0.38 opens as its matrix, saves, and the board confirms', (tester) async {
    final b = treeFrom038();
    final before = b.files['/ledmap.json']!;
    tester.view.physicalSize = const Size(1400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: BoardLedScreen(wled: WledClient('127.0.0.1'))));
      await tester.pumpAndSettle();
      // The old matrix is there: by columns, 23 × 34, nothing to retype.
      expect(find.text('+ Matriz'), findsWidgets);
      expect(find.textContaining('LED 1–782'), findsOneWidget);
      await tester.tap(find.text('Guardar en la placa'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
    }, () => b.client);
    expect(find.textContaining('✓ La placa confirmó lo guardado: pin 2: 782 LED, matriz 23×34 por columnas'), findsOneWidget);
    // The same map 0.38 sent (it worked on the tree), cell for cell.
    expect((jsonDecode(b.files['/ledmap.json']!) as Map)['map'], (jsonDecode(before) as Map)['map']);
    final ins = (b.led['ins'] as List).single as Map;
    expect(ins['pin'], [2]);
    expect(ins['len'], 782);
  });

  test('the Studio reads that tree as columns of 34 in zig-zag', () async {
    final b = treeFrom038();
    final map = await http.runWithClient(() => signFromBoard(WledClient('127.0.0.1')), () => b.client);
    final leds = map!.leds;
    expect(leds.length, 782);
    expect(leds[0], const math.Point(0.0, 0.0));
    expect(leds[33], const math.Point(0.0, 33.0)); // down the first column
    expect(leds[34], const math.Point(1.0, 33.0)); // up the second
    expect(leds[67], const math.Point(1.0, 0.0));
    expect(leds[781], const math.Point(22.0, 33.0));
  });
}
