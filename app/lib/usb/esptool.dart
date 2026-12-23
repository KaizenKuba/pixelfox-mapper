import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Board families the Pixel Fox firmware is built for.
enum BoardKind { esp32, esp32s3, esp8266, other, unknown }

/// What `esptool chip_id` said about the board on the port.
class ChipInfo {
  final BoardKind kind;

  /// esptool's own words, e.g. "ESP32-D0WD-V3 (revision v3.1)".
  final String name;

  /// Flash size, e.g. "4MB"; empty when esptool did not say.
  final String flash;

  const ChipInfo(this.kind, this.name, [this.flash = '']);

  /// We have a firmware file for this board.
  bool get supported => kind == BoardKind.esp32 || kind == BoardKind.esp32s3;

  /// Part of the release file name: `pixelfox-wled-VER-SUFFIX-usb.bin`.
  String get suffix => kind == BoardKind.esp32s3 ? 'esp32s3' : 'esp32';
}

/// COM ports from `reg query HKLM\HARDWARE\DEVICEMAP\SERIALCOMM`, sorted.
List<String> parseSerialComm(String out) {
  final ports = <String>{};
  for (final m in RegExp(r'REG_SZ\s+(COM\d+)', caseSensitive: false).allMatches(out)) {
    ports.add(m.group(1)!.toUpperCase());
  }
  final list = ports.toList()
    ..sort((a, b) => int.parse(a.substring(3)).compareTo(int.parse(b.substring(3))));
  return list;
}

/// Reads the chip from esptool's output ("Chip is ESP32-S3 (QFN56) ...").
ChipInfo parseChip(String out) {
  final m = RegExp(r'Chip is ([^\r\n]+)').firstMatch(out) ??
      RegExp(r'Detecting chip type\.*\s*([^\r\n]+)').firstMatch(out);
  final flash = RegExp(r'Detected flash size:\s*(\S+)').firstMatch(out)?.group(1) ?? '';
  if (m == null) return ChipInfo(BoardKind.unknown, '', flash);
  final name = m.group(1)!.trim();
  final u = name.toUpperCase();
  final kind = u.startsWith('ESP8266')
      ? BoardKind.esp8266
      : u.startsWith('ESP32-S3')
          ? BoardKind.esp32s3
          : u.startsWith('ESP32') && !RegExp(r'^ESP32-(S2|C\d|H\d|P4)').hasMatch(u)
              ? BoardKind.esp32
              : BoardKind.other;
  return ChipInfo(kind, name, flash);
}

/// "Writing at 0x00010000... (3 %)" -> 3.
int? parseProgress(String line) {
  final m = RegExp(r'\((\d{1,3}) ?%\)').firstMatch(line);
  return m == null ? null : int.parse(m.group(1)!);
}

/// A short, simple explanation (Spanish) of an esptool failure.
String explainFailure(String out) {
  final o = out.toLowerCase();
  if (o.contains('could not open port') || o.contains('access is denied') || o.contains('permissionerror')) {
    return 'No se pudo abrir el puerto. Cierra otros programas que usen la placa (Arduino, otra ventana) '
        'y vuelve a enchufar el cable.';
  }
  if (o.contains('no serial data received') || o.contains('failed to connect') || o.contains('wrong boot mode')) {
    return 'La placa no respondió. Mantén apretado el botón BOOT de la placa, toca de nuevo «Borrar e instalar» '
        'y suéltalo cuando empiece a escribir.';
  }
  if (o.contains('serial exception') || o.contains('device not configured') || o.contains('disconnected')) {
    return 'Se cortó la conexión USB. Prueba otro cable (algunos solo cargan, no pasan datos) u otro puerto USB.';
  }
  return 'Algo falló. Desenchufa la placa, enchúfala de nuevo y prueba otra vez.';
}

/// esptool arguments: erase everything, then write the whole image at 0x0.
List<String> eraseArgs(String port) => ['--port', port, '--baud', '460800', 'erase_flash'];
List<String> writeArgs(String port, String chip, String file) =>
    ['--chip', chip, '--port', port, '--baud', '460800', 'write_flash', '-z', '0x0', file];

/// Runs esptool and lists serial ports. Swappable in tests.
abstract class FlashTool {
  Future<List<String>> ports();

  /// Runs esptool with [args]; every output line goes to [onLine].
  /// Returns the exit code.
  Future<int> run(List<String> args, void Function(String line) onLine);

  /// esptool is there (bundled next to the app).
  bool get available;
}

/// Windows: esptool.exe next to pixelfox_mapper.exe (the release zip has it).
class WindowsFlashTool implements FlashTool {
  String get _exe => '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}esptool.exe';

  @override
  bool get available => Platform.isWindows && File(_exe).existsSync();

  @override
  Future<List<String>> ports() async {
    final r = await Process.run('reg', ['query', r'HKLM\HARDWARE\DEVICEMAP\SERIALCOMM']);
    return parseSerialComm('${r.stdout}');
  }

  @override
  Future<int> run(List<String> args, void Function(String line) onLine) async {
    final p = await Process.start(_exe, args);
    // esptool rewrites the progress line with \r: split on both.
    final splitter = const LineSplitter();
    final done = [
      p.stdout.transform(const SystemEncoding().decoder).transform(splitter).forEach(_splitCr(onLine)),
      p.stderr.transform(const SystemEncoding().decoder).transform(splitter).forEach(_splitCr(onLine)),
    ];
    final code = await p.exitCode;
    await Future.wait(done);
    return code;
  }

  static void Function(String) _splitCr(void Function(String) f) =>
      (s) => s.split('\r').where((l) => l.trim().isNotEmpty).forEach(f);
}

/// Address of the update file for [suffix] in the release of [version].
Uri firmwareUrl(String version, String suffix) => Uri.parse(
    'https://github.com/KaizenKuba/pixelfox-mapper/releases/download/v$version/pixelfox-wled-$version-$suffix-usb.bin');
