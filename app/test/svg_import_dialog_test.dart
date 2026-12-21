import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:pixelfox_mapper/planner/svg_import.dart';
import 'package:pixelfox_mapper/strings.dart';

String _rect(double x, String colour) => '<rect x="$x" y="0" width="40" height="40" stroke="$colour" fill="none"/>';

void main() {
  testWidgets('colour chips keep only the LED shapes; nearby shapes join into one group', (tester) async {
    S.lang.value = 'es';
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final design = readSvg('<svg xmlns="http://www.w3.org/2000/svg" width="400mm" height="100mm" viewBox="0 0 400 100">'
        '${_rect(0, '#409a47')}${_rect(45, '#409a47')}${_rect(300, '#409a47')}'
        '<rect x="0" y="0" width="400" height="100" stroke="#c94231" fill="none"/></svg>');
    List<PlanGroup>? out;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () async => out = await showDialog<List<PlanGroup>>(
                  context: context,
                  builder: (_) => SvgImportDialog(design: design, library: defaultLibrary(), defaultLight: 'led-ws2812b-5v-30')),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // First tap on green keeps only green: the red cut line goes.
    await tester.tap(find.byKey(const ValueKey('color-#409a47')));
    await tester.pumpAndSettle();
    expect(find.text('Agregar 3 grupos'), findsOneWidget);
    // The two shapes 5 mm apart become one group, the far one stays apart.
    await tester.tap(find.byKey(const ValueKey('join-near')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar 2 grupos'));
    await tester.pumpAndSettle();
    expect(out, hasLength(2));
    expect(out!.first.shape, hasLength(2));
  });
}
