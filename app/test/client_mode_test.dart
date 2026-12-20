import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:pixelfox_mapper/screens/client_remote_screen.dart';
import 'package:pixelfox_mapper/strings.dart';

void main() {
  final setup = ClientSetup.create(name: 'Bar Luna', pin: '2580', salt: 'test');

  Future<List<bool>> openPin(WidgetTester tester) async {
    final results = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => results.add(await askInstallerPin(context, setup)),
          child: const Text('lock'),
        ),
      ),
    ));
    await tester.tap(find.text('lock'));
    await tester.pumpAndSettle();
    return results;
  }

  testWidgets('wrong PIN keeps the dialog open and says so', (tester) async {
    S.lang.value = 'es';
    final results = await openPin(tester);
    await tester.enterText(find.byType(TextField), '1111');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    expect(find.text('PIN incorrecto'), findsOneWidget);
    expect(results, isEmpty);
  });

  testWidgets('right PIN unlocks', (tester) async {
    S.lang.value = 'es';
    final results = await openPin(tester);
    await tester.enterText(find.byType(TextField), '2580');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testWidgets('cancel does not unlock', (tester) async {
    S.lang.value = 'es';
    final results = await openPin(tester);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(results, [false]);
  });
}
