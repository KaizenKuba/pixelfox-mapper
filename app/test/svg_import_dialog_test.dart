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
    SvgImportResult? out;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () async => out = await showDialog<SvgImportResult>(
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
    // Sandwich sign: the red cut line is the 400 x 100 mm board.
    await tester.ensureVisible(find.byKey(const ValueKey('cut-color')));
    await tester.tap(find.byKey(const ValueKey('cut-color')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 líneas').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sandwich-total')), findsOneWidget);
    await tester.tap(find.text('Agregar 2 grupos'));
    await tester.pumpAndSettle();
    expect(out!.groups, hasLength(2));
    expect(out!.groups.first.shape, hasLength(2));
    final e = {for (final x in out!.extras) x.componentId: x.qty};
    expect(e[sandwichBoardId], closeTo(0.08, 1e-9), reason: 'base + front');
    expect(e[sandwichFilmId], closeTo(0.04, 1e-9));
    expect(e.containsKey(sandwichSpacerId), isFalse, reason: 'no guide colour picked');
  });
}
