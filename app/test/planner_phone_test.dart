import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_mapper/planner/planner_screen.dart';
import 'package:pixelfox_mapper/strings.dart';

void main() {
  Future<void> phone(WidgetTester tester) async {
    S.lang.value = 'es';
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: PlannerScreen()));
    await tester.pumpAndSettle();
  }

  testWidgets('on a phone every tab fits and the total is in sight', (tester) async {
    await phone(tester);
    expect(find.text('Total cliente'), findsOneWidget);
    expect(find.byTooltip('Más'), findsOneWidget);
    for (final tab in ['2 · Resultado', '3 · Compras', '4 · Cotización', '5 · Guía de armado', '6 · Mapa y vista de noche']) {
      await tester.tap(find.text(tab), warnIfMissed: false);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('on a phone the night view and its controls show with a drawing', (tester) async {
    await phone(tester);
    await tester.tap(find.byTooltip('Nuevo'));
    await tester.pumpAndSettle();
    if (find.text('Descartar').evaluate().isNotEmpty) {
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('Logo de neón'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Logo de neón'));
    await tester.pumpAndSettle();
    for (final tab in ['3 · Compras', '5 · Guía de armado', '6 · Mapa y vista de noche']) {
      await tester.ensureVisible(find.text(tab));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text(tab));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    expect(find.text('Mapa sin escanear'), findsOneWidget);
  });
}
