import 'package:flutter_test/flutter_test.dart';
import 'package:pixelfox_mapper/main.dart';

void main() {
  testWidgets('home screen shows demo button', (tester) async {
    await tester.pumpWidget(const PixelFoxApp());
    expect(find.text('Pixel Fox Mapper'), findsWidgets);
    expect(find.text('Probar con el zorro demo'), findsOneWidget);
  });
}
