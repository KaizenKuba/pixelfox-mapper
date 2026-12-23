import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_mapper/screens/led_setup_screen.dart';
import 'package:pixelfox_mapper/wled/wled_client.dart';

void main() {
  testWidgets('shows the strip on the output and saves a new type', (tester) async {
    Map<String, dynamic>? posted;
    final client = MockClient((r) async {
      if (r.method == 'POST' && r.url.path == '/json/cfg') {
        posted = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response('{"success":true}', 200);
      }
      return http.Response(
          jsonEncode({
            'hw': {
              'led': {
                'ins': [
                  {'start': 0, 'len': 190, 'pin': [2], 'order': 0, 'type': 22, 'rev': false}
                ]
              }
            }
          }),
          200);
    });
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: LedSetupScreen(wled: WledClient('127.0.0.1'))));
      await tester.pumpAndSettle();
    }, () => client);

    expect(find.text('WS2812B / WS2813 / SK6812 RGB'), findsOneWidget);
    expect(find.text('190'), findsOneWidget);

    await http.runWithClient(() async {
      await tester.tap(find.text('WS2812B / WS2813 / SK6812 RGB'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('WS2815 (12 V, línea de respaldo)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar en el letrero'));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    }, () => client);

    final ins = ((posted!['hw'] as Map)['led'] as Map)['ins'] as List;
    expect(ins.single, containsPair('type', 22));
    expect(ins.single, containsPair('len', 190));
    expect(ins.single, containsPair('rev', false));
    expect(find.text('WS2815 (12 V, línea de respaldo)'), findsOneWidget);
    expect(find.textContaining('Guardado'), findsOneWidget);
  });
}
