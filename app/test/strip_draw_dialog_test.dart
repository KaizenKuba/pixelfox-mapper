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
    await tester.ensureVisible(find.text('Sugerir cintas (opcional)'));
    await tester.tap(find.text('Sugerir cintas (opcional)'));
    await tester.pump();
    // 3 columns of 500 mm (no margin by default) at 33.3 mm: 15 LEDs each.
    expect(find.text('45'), findsOneWidget);
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(saved?.strip, hasLength(3));
    expect(measureGroup(saved!, lib).pixels, 45);
  });
}
