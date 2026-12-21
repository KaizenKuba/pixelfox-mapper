import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:pixelfox_mapper/planner/strip_draw_dialog.dart';
import 'package:pixelfox_mapper/strings.dart';

List<math.Point<double>> _rect(double x, double y, double w, double h) =>
    [math.Point(x, y), math.Point(x + w, y), math.Point(x + w, y + h), math.Point(x, y + h), math.Point(x, y)];

void main() {
  testWidgets('Proponer lays strips in the shape and Guardar returns them', (tester) async {
    S.lang.value = 'es';
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lib = defaultLibrary();
    final group = PlanGroup(
        name: 'Zorro', componentId: 'led-ws2812b-5v-30', mode: GroupMode.fill, spacingCm: 3, shape: [_rect(0, 0, 90, 500)]);
    PlanGroup? saved;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () async => saved = await showDialog<PlanGroup>(
                  context: context, builder: (_) => StripDrawDialog(group: group, light: lib.byId('led-ws2812b-5v-30')!)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Proponer cintas'));
    await tester.tap(find.text('Proponer cintas'));
    await tester.pump();
    // 3 strips of 490 mm (500 - 2 x 5 edge) at 33.3 mm: 14 LEDs each.
    expect(find.text('42'), findsOneWidget);
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(saved?.strip, hasLength(3));
    expect(measureGroup(saved!, lib).pixels, 42);
  });
}
