import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:pixelfox_mapper/planner/map_tab.dart';
import 'package:pixelfox_mapper/strings.dart';

List<math.Point<double>> _rect(double x, double y, double w, double h) =>
    [math.Point(x, y), math.Point(x + w, y), math.Point(x + w, y + h), math.Point(x, y + h), math.Point(x, y)];

Future<void> _pump(WidgetTester tester, SignPlan plan, {void Function(FacadeView)? onFacade}) async {
  S.lang.value = 'es';
  tester.view.physicalSize = const Size(1440, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: MapTab(result: planSign(plan, defaultLibrary()), onFacade: onFacade ?? (_) {})),
  ));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('without a drawing it explains how to get one', (tester) async {
    await _pump(tester, SignPlan.example());
    expect(find.text('Todavía no hay dibujo del letrero.'), findsOneWidget);
  });

  testWidgets('with a drawing it places the LEDs and offers the files', (tester) async {
    FacadeView? got;
    await _pump(
        tester,
        SignPlan(groups: [
          PlanGroup(name: 'A', componentId: 'led-ws2812b-5v-30', lengthM: 0.4, shape: [_rect(0, 0, 100, 100)]),
          const PlanGroup(name: 'B', componentId: 'led-ws2812b-5v-30', lengthM: 0.2),
        ]),
        onFacade: (f) => got = f);
    expect(find.text('12 de 18 píxeles ubicados según el dibujo.'), findsOneWidget);
    expect(find.textContaining('Sin dibujo'), findsOneWidget);
    expect(find.text('SVG'), findsOneWidget);
    expect(find.text('DXF'), findsOneWidget);
    // Night slider changes the facade view.
    await tester.drag(find.byType(Slider).first, const Offset(-100, 0));
    await tester.pump(const Duration(milliseconds: 50));
    expect(got, isNotNull);
    expect(got!.night, lessThan(0.75));
  });
}
