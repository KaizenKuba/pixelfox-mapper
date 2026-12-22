import 'package:flutter_test/flutter_test.dart';
import 'package:pixelfox_mapper/main.dart';
import 'package:pixelfox_mapper/strings.dart';

void main() {
  setUp(() => S.lang.value = 'es');

  testWidgets('starts in Spanish', (tester) async {
    await tester.pumpWidget(const PixelFoxApp());
    expect(find.text('Escaneo a color (funciona con luz)'), findsOneWidget);
  });

  testWidgets('EN button switches the screen to English and back', (tester) async {
    await tester.pumpWidget(const PixelFoxApp());
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    expect(find.text('Colour scan (works with the lights on)'), findsOneWidget);
    expect(find.text('Escaneo a color (funciona con luz)'), findsNothing);
    await tester.tap(find.text('ES'));
    await tester.pumpAndSettle();
    expect(find.text('Escaneo a color (funciona con luz)'), findsOneWidget);
  });
}
