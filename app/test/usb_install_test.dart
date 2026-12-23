import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_mapper/screens/usb_install_screen.dart';
import 'package:pixelfox_mapper/usb/esptool.dart';

const _esp32Out = '''esptool.py v4.8.1
Serial port COM5
Connecting....
Detecting chip type... ESP32
Chip is ESP32-D0WD-V3 (revision v3.1)
Features: WiFi, BT, Dual Core, 240MHz
Detected flash size: 4MB
Hard resetting via RTS pin...''';

class FakeTool implements FlashTool {
  final List<List<String>> calls = [];
  String detectOut = _esp32Out;
  int writeCode = 0;

  @override
  bool get available => true;

  @override
  Future<List<String>> ports() async => ['COM3', 'COM5'];

  @override
  Future<int> run(List<String> args, void Function(String line) onLine) async {
    calls.add(args);
    if (args.contains('flash_id')) {
      detectOut.split('\n').forEach(onLine);
      return 0;
    }
    if (args.contains('write_flash')) {
      onLine('Writing at 0x00010000... (50 %)');
      if (writeCode != 0) onLine('A fatal error occurred: Failed to connect to ESP32: No serial data received.');
      return writeCode;
    }
    return 0;
  }
}

void main() {
  group('esptool output', () {
    test('lists COM ports from the registry, sorted by number', () {
      const reg = r'''HKEY_LOCAL_MACHINE\HARDWARE\DEVICEMAP\SERIALCOMM
    \Device\Silabser0    REG_SZ    COM12
    \Device\USBSER000    REG_SZ    COM3
    \Device\Serial0    REG_SZ    COM1''';
      expect(parseSerialComm(reg), ['COM1', 'COM3', 'COM12']);
      expect(parseSerialComm(''), isEmpty);
    });

    test('recognises a classic ESP32 with its flash size', () {
      final c = parseChip(_esp32Out);
      expect(c.kind, BoardKind.esp32);
      expect(c.flash, '4MB');
      expect(c.supported, isTrue);
      expect(c.suffix, 'esp32');
    });

    test('recognises ESP32-S3 and refuses ESP8266 and ESP32-C3', () {
      expect(parseChip('Chip is ESP32-S3 (QFN56) (revision v0.2)').kind, BoardKind.esp32s3);
      expect(parseChip('Chip is ESP32-S3 (QFN56)').suffix, 'esp32s3');
      final e8266 = parseChip('Chip is ESP8266EX');
      expect(e8266.kind, BoardKind.esp8266);
      expect(e8266.supported, isFalse);
      expect(parseChip('Chip is ESP32-C3 (QFN32)').kind, BoardKind.other);
      expect(parseChip('nothing here').kind, BoardKind.unknown);
    });

    test('reads the write progress', () {
      expect(parseProgress('Writing at 0x00010000... (3 %)'), 3);
      expect(parseProgress('Writing at 0x000f0000... (100 %)'), 100);
      expect(parseProgress('Erasing flash'), isNull);
    });

    test('explains common failures in simple words', () {
      expect(explainFailure('could not open port COM5: Access is denied'), contains('Cierra otros programas'));
      expect(explainFailure('Failed to connect to ESP32: No serial data received.'), contains('BOOT'));
      expect(explainFailure('whatever'), contains('prueba otra vez'));
    });

    test('erases first, then writes the whole image at 0x0', () {
      expect(eraseArgs('COM5'), ['--port', 'COM5', '--baud', '460800', 'erase_flash']);
      expect(writeArgs('COM5', 'esp32s3', 'f.bin'),
          ['--chip', 'esp32s3', '--port', 'COM5', '--baud', '460800', 'write_flash', '-z', '0x0', 'f.bin']);
      expect(firmwareUrl('0.35.0', 'esp32').toString(),
          'https://github.com/KaizenKuba/pixelfox-mapper/releases/download/v0.35.0/pixelfox-wled-0.35.0-esp32-usb.bin');
    });
  });

  group('UsbInstallScreen', () {
    Future<FakeTool> open(WidgetTester tester, {FakeTool? tool}) async {
      final t = tool ?? FakeTool();
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: UsbInstallScreen(tool: t, download: (u) async => '/tmp/fw.bin')));
      await tester.pumpAndSettle();
      return t;
    }

    testWidgets('detects the board, then erases and writes it', (tester) async {
      final t = await open(tester);
      expect(find.text('COM5'), findsOneWidget);
      await tester.tap(find.text('Detectar placa'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ESP32 clásica'), findsOneWidget);
      expect(find.textContaining('4MB'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Borrar e instalar'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Borrar e instalar').last);
      await tester.pumpAndSettle();

      expect(t.calls[0], ['--port', 'COM5', 'flash_id']);
      expect(t.calls[1], eraseArgs('COM5'));
      expect(t.calls[2], writeArgs('COM5', 'esp32', '/tmp/fw.bin'));
      expect(find.textContaining('WLED-AP'), findsOneWidget);
    });

    testWidgets('an ESP8266 is refused with a clear reason', (tester) async {
      final tool = FakeTool()..detectOut = 'Chip is ESP8266EX\nDetected flash size: 4MB';
      await open(tester, tool: tool);
      await tester.tap(find.text('Detectar placa'));
      await tester.pumpAndSettle();
      expect(find.textContaining('necesita una ESP32'), findsOneWidget);
      final btn = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Borrar e instalar'));
      expect(btn.onPressed, isNull);
    });

    testWidgets('a failed write shows the BOOT button hint', (tester) async {
      final tool = FakeTool()..writeCode = 2;
      await open(tester, tool: tool);
      await tester.tap(find.text('Detectar placa'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Borrar e instalar'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Borrar e instalar').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('BOOT'), findsOneWidget);
      expect(find.textContaining('WLED-AP'), findsNothing);
    });
  });
}
