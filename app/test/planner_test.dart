import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_mapper/planner/planner_screen.dart';
import 'package:pixelfox_mapper/strings.dart';

void main() {
  testWidgets('planner shows the example sign and every tab', (tester) async {
    S.lang.value = 'es';
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: PlannerScreen()));
    await tester.pumpAndSettle();
    expect(find.text('190'), findsWidgets); // pixels of the Pixel Fox sign
    expect(find.text('Logo zorro'), findsOneWidget);
    for (final tab in ['2 · Resultado', '3 · Compras', '4 · Cotización', '5 · Guía de armado']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Antes de empezar'), findsOneWidget);
  });

  testWidgets('Nuevo offers templates and starts the picked one', (tester) async {
    S.lang.value = 'es';
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: PlannerScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nuevo'));
    await tester.pumpAndSettle();
    if (find.text('Descartar').evaluate().isNotEmpty) {
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Vacío'), findsOneWidget);
    await tester.tap(find.text('Logo de neón'));
    await tester.pumpAndSettle();
    expect(find.text('Estrella'), findsOneWidget);
    expect(find.text('Logo zorro'), findsNothing);
  });
}
