import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_mapper/screens/show_screen.dart';
import 'package:pixelfox_mapper/strings.dart';

void main() {
  testWidgets('Pixel Fox effects screen animates and switches effects', (t) async {
    S.lang.value = 'en';
    final pts = {for (var i = 0; i < 60; i++) i: math.Point<double>((i % 20) * 10.0 + (i ~/ 20) * 300, (i % 7) * 8.0)};
    await t.pumpWidget(MaterialApp(home: ShowScreen(ledCount: 60, points: pts)));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Auto show'), findsOneWidget);
    expect(find.text('Preview only (no sign connected).'), findsOneWidget);
    await t.tap(find.text('Fire'));
    await t.pump(const Duration(milliseconds: 100));
    S.lang.value = 'es';
    await t.pump();
    expect(find.text('Fuego'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
