import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:pixelfox_mapper/scan/rig.dart';
import 'package:pixelfox_mapper/screens/result_screen.dart';
import 'package:pixelfox_mapper/screens/rgb_scan_screen.dart';
import 'package:pixelfox_mapper/strings.dart';

/// A small simulated sign with two "dead" LEDs (never seen by the camera
/// in the first scan) to exercise "scan only the missing ones".
class _FakeRig implements ScanRig {
  final List<math.Point<double>> leds = [
    for (var i = 0; i < 30; i++) math.Point(40.0 + i * 8, 60),
    for (var i = 0; i < 30; i++) math.Point(40.0 + i * 8, 120),
  ];
  double ev = 0;
  final shotsByPlan = <int>[];
  Uint8List _shown = Uint8List(0);
  bool hideTwo = true;

  SimulatedColorSign get _sim => SimulatedColorSign(leds,
      width: 320, height: 200, ambient: 140, ledPeak: 2000, exposure: 0.5 * math.pow(2, ev).toDouble());

  Uint8List _mask(Uint8List rgb) {
    if (!hideTwo) return rgb;
    final o = Uint8List.fromList(rgb);
    for (final i in [10, 11]) {
      if (i * 3 + 2 < o.length) o.fillRange(i * 3, i * 3 + 3, 0);
    }
    return o;
  }

  @override
  Future<void> startPreview(Uint8List rgb) async => _shown = rgb;
  @override
  ColorImage? previewFrame() => _shown.isEmpty ? null : _sim.photo(_shown);
  @override
  Future<(double, double)> exposureRange() async => (-4.0, 2.0);
  @override
  Future<void> setExposure(double v) async => ev = v;

  @override
  Future<String> deviceName() async => 'Test phone';
  @override
  Future<void> lockForScan() async {}
  @override
  Future<ColorImage> shootColor(Uint8List rgb, int shot) async {
    shotsByPlan.add(shot);
    return _sim.photo(_mask(rgb), shot: shot);
  }

  @override
  GrayImage? backgroundFor(int shot) => null;
  @override
  Future<void> finish() async {}
  @override
  Future<void> prepare() async {}
  @override
  Future<GrayImage> shoot(ScanPlan plan, ScanFrame frame, int shot) => throw UnimplementedError();
  @override
  Future<GrayImage> shootPattern(Uint8List rgb, List<bool> on, int shot) => throw UnimplementedError();
}

void main() {
  testWidgets('colour scan: preview, scan, then scan only the missing ones', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    S.lang.value = 'es';
    final rig = _FakeRig();
    await tester.pumpWidget(MaterialApp(home: RgbScanScreen(ledCount: 60, rig: rig)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    // The live counter looks every 0.7 s.
    await tester.pump(const Duration(milliseconds: 800));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pump();
    // Starts well below auto exposure: -4 * 0.6.
    expect(rig.ev, closeTo(-2.4, 1e-9));
    expect(find.textContaining('Veo'), findsOneWidget);

    await tester.tap(find.text('Escanear'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 4)));
    await tester.pumpAndSettle();
    expect(find.byType(ResultScreen), findsOneWidget);
    expect(find.text('58 / 60 encontrados'), findsOneWidget);
    expect(find.text('Escanear sólo los que faltan (2)'), findsOneWidget);
    expect(find.textContaining('Completar huecos (+2'), findsOneWidget);
    expect(find.text('Enviar informe del escaneo'), findsOneWidget);

    rig.hideTwo = false;
    await tester.scrollUntilVisible(find.text('Escanear sólo los que faltan (2)'), 200);
    await tester.tap(find.text('Escanear sólo los que faltan (2)'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 4)));
    await tester.pumpAndSettle();
    expect(find.text('60 / 60 encontrados'), findsOneWidget);
    // 2 missing + 8 found LEDs to line the scans up: 10 codes, 3 colour
    // digits: dark + green + 3 + check = 6 photos.
    expect(rig.shotsByPlan.length, RgbScanPlan(60).photoCount + RgbScanPlan(10).photoCount);
  });

  testWidgets('leaving during a scan stops it without errors', (tester) async {
    S.lang.value = 'es';
    final rig = _FakeRig();
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const Scaffold()));
    unawaited(nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => RgbScanScreen(ledCount: 60, rig: rig))));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    await tester.tap(find.text('Escanear'));
    await tester.pump();
    nav.currentState!.pop();
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pumpAndSettle();
    expect(find.byType(RgbScanScreen), findsNothing);
    expect(find.byType(ResultScreen), findsNothing);
  });
}
