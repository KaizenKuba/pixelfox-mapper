import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_mapper/screens/board_led_screen.dart';
import 'package:pixelfox_mapper/wled/wled_client.dart';

void main() {
  testWidgets('a matrix added after the strip is saved with no brightness limit', (tester) async {
    final posted = <Map<String, dynamic>>[];
    final uploads = <String>[];
    final client = MockClient((r) async {
      if (r.method == 'POST' && r.url.path == '/json/cfg') {
        posted.add(jsonDecode(r.body) as Map<String, dynamic>);
        return http.Response('{"success":true}', 200);
      }
      if (r.method == 'POST' && r.url.path == '/upload') {
        uploads.add(r.url.path);
        return http.Response('ok', 200);
      }
      if (r.method == 'POST') return http.Response('{"success":true}', 200);
      if (r.url.path == '/json/cfg') {
        return http.Response(
          jsonEncode({
            'hw': {
              'led': {
                'maxpwr': 850,
                'ins': [
                  {
                    'start': 0,
                    'len': 90,
                    'pin': [2],
                    'order': 0,
                    'type': 22,
                    'maxpwr': 850,
                  },
                ],
              },
            },
          }),
          200,
        );
      }
      if (r.url.path == '/json/info') {
        return http.Response(
          jsonEncode({
            'leds': {'count': 90},
            'u': {
              'Pixel Fox mic': ['level ', 0, '% - live graph: open /pfmic'],
            },
          }),
          200,
        );
      }
      return http.Response('not found', 404);
    });
    tester.view.physicalSize = const Size(1400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: BoardLedScreen(wled: WledClient('127.0.0.1'))));
      await tester.pumpAndSettle();
    }, () => client);

    expect(find.text('Salida 1 · 90 LED'), findsOneWidget);
    expect(find.text('LED 1–90'), findsOneWidget);
    // WLED's 850 mA limiter shows as on.
    expect(find.textContaining('no pasar de 0,85 A'), findsOneWidget);

    await http.runWithClient(() async {
      await tester.tap(find.text('+ Matriz'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Limitador de brillo'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
    }, () => client);
    expect(find.text('Salida 1 · 346 LED'), findsOneWidget);
    expect(find.text('LED 91–346'), findsOneWidget);
    expect(find.textContaining('(no oye nada)'), findsOneWidget);

    await http.runWithClient(() async {
      await tester.tap(find.text('Guardar en la placa'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
    }, () => client);

    final led = ((posted.first['hw'] as Map)['led'] as Map);
    expect(led['maxpwr'], 0);
    final ins = led['ins'] as List;
    expect(ins.single, containsPair('len', 346));
    expect(ins.single, containsPair('maxpwr', 0));
    expect(posted.first.containsKey('um'), isFalse);
    // This mock board keeps its old 90 LEDs: the read-back says so.
    expect(find.textContaining('la placa tiene 90 LED, no 346'), findsOneWidget);
  });

  test('micText says when the board hears nothing or has no mic', () {
    expect(micText(['level ', 0, '%'], [0, '% light']), contains('no oye nada'));
    expect(micText(['level ', 23, '%'], [40, '% light']), 'Micrófono: 23 % · luz de los efectos 40 %');
    expect(micText(['OFF - turn on AudioReactive'], null), contains('apagado'));
    expect(micText(null, null), contains('no informa'));
  });
}
