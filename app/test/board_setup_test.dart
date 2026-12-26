import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_mapper/screens/board_setup_card.dart';
import 'package:pixelfox_mapper/usb/serial_port.dart';
import 'package:pixelfox_mapper/wled/wled_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _packet(int type, List<int> data) {
  final b = [...ascii.encode('IMPROV'), 1, type, data.length, ...data];
  return Uint8List.fromList([...b, b.fold<int>(0, (s, v) => s + v) & 0xFF, 10]);
}

class _Board implements SerialLink {
  final written = <Uint8List>[];
  var reads = 0;
  @override
  void write(Uint8List bytes) => written.add(bytes);
  @override
  Uint8List read() {
    reads++;
    if (reads < 3) return Uint8List(0);
    final url = ascii.encode('http://10.0.0.7');
    return _packet(0x04, [0x01, url.length + 1, url.length, ...url]);
  }

  @override
  void close() {}
}

class _Wled extends WledClient {
  final sent = <Map<String, dynamic>>[];
  var rebooted = false;
  _Wled(super.host);
  @override
  Future<WledInfo> info() async => WledInfo.fromJson({
    'name': 'x',
    'leds': {'count': 30},
  });
  @override
  Future<void> setConfig(Map<String, dynamic> part) async => sent.add(part);
  @override
  Future<void> reboot() async => rebooted = true;
}

void main() {
  testWidgets('Wi-Fi over USB, then the LEDs over the new address', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final board = _Board();
    _Wled? wled;
    String? connected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BoardSetupCard(
              port: 'COM5',
              serial: (_) => board,
              wledFor: (h) => wled = _Wled(h),
              settle: Duration.zero,
              onConnect: (h) => connected = h,
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, 'Nombre de la Wi‑Fi del local'), 'Taller DTM');
    await tester.enterText(find.widgetWithText(TextField, 'Clave de la Wi‑Fi'), 'clave123');
    await tester.enterText(find.widgetWithText(TextField, 'Cantidad de LED (píxeles)'), '190');
    await tester.enterText(find.widgetWithText(TextField, 'Pin de datos (GPIO)'), '2');
    await tester.tap(find.text('Guardar en la placa'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pumpAndSettle();

    expect(board.written.first[9], 0x01, reason: 'the Wi-Fi command goes first');
    expect(wled?.host, '10.0.0.7');
    final ins = ((wled!.sent.single['hw'] as Map)['led'] as Map)['ins'] as List;
    expect((ins.single as Map)['len'], 190);
    expect((ins.single as Map)['pin'], [2]);
    expect(wled!.rebooted, isTrue);
    expect(find.textContaining('10.0.0.7'), findsOneWidget);
    await tester.tap(find.text('Conectar a este letrero'));
    expect(connected, '10.0.0.7');
  });

  testWidgets('an empty Wi-Fi name is asked for before anything is sent', (tester) async {
    final board = _Board();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BoardSetupCard(port: 'COM5', serial: (_) => board, settle: Duration.zero, onConnect: (_) {}),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Guardar en la placa'));
    await tester.pump();
    expect(find.textContaining('Escribe el nombre de la Wi‑Fi'), findsOneWidget);
    expect(board.written, isEmpty);
  });
}
