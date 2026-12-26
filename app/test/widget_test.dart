import 'package:flutter_test/flutter_test.dart';
import 'package:pixelfox_mapper/main.dart';
import 'package:pixelfox_mapper/strings.dart';

void main() {
  setUp(() => S.lang.value = 'es');

  testWidgets('starts in Spanish', (tester) async {
    await tester.pumpWidget(const PixelFoxApp());
    expect(find.text('Antes de fabricar: planificar y cotizar'), findsOneWidget);
  });

  testWidgets('EN button switches the screen to English and back', (tester) async {
    await tester.pumpWidget(const PixelFoxApp());
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    expect(find.text('Before building: plan and quote'), findsOneWidget);
    expect(find.text('Antes de fabricar: planificar y cotizar'), findsNothing);
    await tester.tap(find.text('ES'));
    await tester.pumpAndSettle();
    expect(find.text('Antes de fabricar: planificar y cotizar'), findsOneWidget);
  });
}
