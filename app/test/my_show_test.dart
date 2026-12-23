import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/engine.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:pixelfox_mapper/gallery/my_show_screen.dart';
import 'package:pixelfox_mapper/wled/wled_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late String so;

  setUpAll(() async {
    so = '${Directory.systemTemp.path}/libpf_engine_myshow.so';
    final r = await Process.run('g++', [
      '-O2', '-shared', '-fPIC', '-std=c++17', '-I', '../firmware/usermod_pixelfox',
      '../firmware/preview/pf_engine.cpp', '-o', so
    ]);
    if (r.exitCode != 0) fail('g++ failed: ${r.stderr}');
  });

  final leds = [for (var i = 0; i < 60; i++) math.Point((i % 20).toDouble(), (i ~/ 20).toDouble())];

  testWidgets('tiles animate the real effects; + builds Mi show; send uploads it', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final paths = <String>[];
    final states = <Map<String, dynamic>>[];
    final client = MockClient((r) async {
      paths.add('${r.method} ${r.url.path}');
      if (r.url.path == '/json/cfg') return http.Response(jsonEncode({'um': {'PixelFox': {'studioFx': 230}}}), 200);
      if (r.url.path == '/json/effects') return http.Response(jsonEncode(['Solid', 'PF Auto show', 'PF Sweep']), 200);
      if (r.url.path == '/json/fxdata') return http.Response('[]', 404);
      if (r.method == 'POST' && r.url.path == '/json/state') states.add(jsonDecode(r.body) as Map<String, dynamic>);
      return http.Response('{"success":true}', 200);
    });
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
        home: MyShowScreen(wled: WledClient('127.0.0.1'), leds: leds, openEngine: () => PfEngine.open(so)),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 400));
    }, () => client);

    expect(find.text('Movimiento'), findsOneWidget);
    expect(find.text('Sweep'), findsOneWidget);
    expect(find.textContaining('letrero de ejemplo'), findsNothing);

    // Tapping a tile shows it on the sign with every PF option set, so a
    // palette or zone left from the effect before can't change it.
    await http.runWithClient(() async {
      await tester.tap(find.text('Sweep'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }, () => client);
    final seg = (states.last['seg'] as List).first as Map;
    expect([seg['fx'], seg['pal'], seg['c3'], seg['c1'], seg['o1']], [2, 0, 16, 128, false]);

    await tester.tap(find.widgetWithIcon(IconButton, Icons.playlist_add).first);
    await tester.pump();
    await tester.tap(find.text('Mi show (1)'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('1. Sweep'), findsOneWidget);
    expect(find.text('10 s'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.add_circle_outline));
    await tester.pump();
    expect(find.text('15 s'), findsOneWidget);
    expect(find.textContaining('0:15'), findsOneWidget);

    // Let the "added" message go away first: it covers the send button.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await http.runWithClient(() async {
      await tester.tap(find.text('Enviar al letrero'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }, () => client);
    expect(find.textContaining('Error'), findsNothing);
    expect(paths.where((p) => p.startsWith('POST /upload')), isNotEmpty, reason: '$paths');
    expect(paths.where((p) => p == 'POST /json/state'), isNotEmpty);

    final saved = (await SharedPreferences.getInstance()).getString('pfMyShow_v1');
    expect(saved, contains('PF Sweep'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a picture from the phone becomes a moving piece of Mi show', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A small red PNG.
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAYAAAACCAIAAAD0PzoJAAAAEUlEQVR4nGP4z8CAhtD5QAQA7zYL9bpHqfQAAAAASUVORK5CYII=');
    await tester.pumpWidget(MaterialApp(
      home: MyShowScreen(leds: leds, openEngine: () => null, pickPhoto: () async => png),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mi show (0)'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Agregar mi imagen'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Cómo se mueve'), findsOneWidget);
    // Effect-only knobs are not offered for a picture.
    expect(find.text('Tamaño'), findsNothing);
    await tester.ensureVisible(find.text('Girar'));
    await tester.pump();
    await tester.tap(find.text('Girar'), warnIfMissed: true);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 300));
    final saved = decodePieces((await SharedPreferences.getInstance()).getString('pfMyShow_v1'));
    expect(saved.single.isPhoto, isTrue);
    expect(saved.single.motion, PhotoMotion.spin);
    // Close the sheet: the row names the picture and its motion.
    Navigator.of(tester.element(find.text('Cómo se mueve'))).pop();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('1. Mi imagen · Girar'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a file that is not a picture is refused with a clear message', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MyShowScreen(leds: leds, openEngine: () => null, pickPhoto: () async => Uint8List.fromList([1, 2, 3])),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mi show (0)'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Agregar mi imagen'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Ese archivo no es una imagen.'), findsOneWidget);
    expect(find.text('Mi show (0)'), findsOneWidget);
  });

  testWidgets('without the engine the gallery still lists the effects', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: MyShowScreen(openEngine: () => null)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sin vista animada'), findsOneWidget);
    expect(find.textContaining('letrero de ejemplo'), findsOneWidget);
    expect(find.text('Sweep'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Fire'), 300,
        scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first);
    expect(find.text('Fire'), findsOneWidget);
  });
}
