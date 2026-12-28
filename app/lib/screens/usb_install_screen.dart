import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../usb/esptool.dart';
import '../usb/serial_port.dart';
import '../wled/wled_client.dart';
import 'board_setup_card.dart';
import '../version.dart';

/// Downloads [url] to a file and returns its path.
typedef Downloader = Future<String> Function(Uri url);

Future<String> _download(Uri url) async {
  final r = await http.get(url).timeout(const Duration(minutes: 2));
  if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}', uri: url);
  final f = File('${Directory.systemTemp.path}${Platform.pathSeparator}${url.pathSegments.last}');
  await f.writeAsBytes(r.bodyBytes, flush: true);
  return f.path;
}

/// "Instalar en una placa nueva": erases an ESP32 over USB and writes the
/// whole Pixel Fox firmware (for an empty board, or one that no longer
/// starts). Updates of a working sign keep going over Wi-Fi (OTA).
class UsbInstallScreen extends StatefulWidget {
  final FlashTool tool;
  final Downloader download;

  /// Reads the firmware file for the check before erasing.
  final Future<Uint8List> Function(String path) readFile;

  /// The USB port for the Wi-Fi step, and the client for the LED step.
  final SerialOpener serial;
  final WledClient Function(String host) wledFor;

  UsbInstallScreen({
    super.key,
    FlashTool? tool,
    Downloader? download,
    Future<Uint8List> Function(String)? readFile,
    this.serial = openSerial,
    this.wledFor = WledClient.new,
  }) : tool = tool ?? WindowsFlashTool(),
       download = download ?? _download,
       readFile = readFile ?? ((p) => File(p).readAsBytes());

  @override
  State<UsbInstallScreen> createState() => _UsbInstallScreenState();
}

enum _Stage { idle, detecting, erasing, downloading, writing, done, failed }

class _UsbInstallScreenState extends State<UsbInstallScreen> with LangAware {
  List<String> _ports = [];
  String? _port;
  ChipInfo? _chip;
  String? _ownFile;
  _Stage _stage = _Stage.idle;
  int _percent = 0;
  String _message = '';
  final List<String> _log = [];

  /// "Ya tiene el programa": show the Wi-Fi and LED step without installing.
  bool _setupOnly = false;

  bool get _busy =>
      _stage == _Stage.detecting ||
      _stage == _Stage.erasing ||
      _stage == _Stage.downloading ||
      _stage == _Stage.writing;

  @override
  void initState() {
    super.initState();
    unawaited(_findPorts());
  }

  Future<void> _findPorts() async {
    try {
      final p = await widget.tool.ports();
      if (!mounted) return;
      setState(() {
        _ports = p;
        if (!p.contains(_port)) _port = p.isEmpty ? null : p.last;
        _chip = null;
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _message = '${S.of('error')}: $e');
    }
  }

  Future<int> _run(List<String> args) => widget.tool.run(args, (l) {
    _log.add(l);
    final pc = parseProgress(l);
    if (mounted) setState(() => _percent = pc ?? _percent);
  });

  bool get _en => S.lang.value == 'en';

  Future<void> _detect() async {
    final port = _port;
    if (port == null) return;
    setState(() {
      _stage = _Stage.detecting;
      _log.clear();
      _chip = null;
      _message = '';
    });
    int code;
    try {
      code = await _run(['--port', port, 'flash_id']);
    } on Exception catch (e) {
      _log.add('$e');
      code = -1;
    }
    if (!mounted) return;
    final out = _log.join('\n');
    final chip = parseChip(out);
    setState(() {
      _chip = chip.kind == BoardKind.unknown ? null : chip;
      _stage = code == 0 && chip.kind != BoardKind.unknown ? _Stage.idle : _Stage.failed;
      _message = _stage == _Stage.failed ? explainFailure(out, en: _en) : '';
    });
  }

  Future<void> _install() async {
    final port = _port, chip = _chip;
    if (port == null || chip == null || !chip.installable) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('¿Borrar la placa?', 'Erase the board?')),
        content: Text(
          tr(
            'Se borra todo lo que tiene la placa (programa, Wi-Fi, LED, matriz, mapa y shows) y se instala Pixel Fox '
                'desde cero.\n\nSi la placa ya tiene Pixel Fox y solo quieres conectarla, no la borres: cancela y usa '
                '«Buscar placas en la red» en la pantalla de inicio.',
            'Everything on the board is erased (program, Wi-Fi, LEDs, matrix, map and shows) and Pixel Fox is '
                'installed from scratch.\n\nIf the board already has Pixel Fox and you only want to connect it, do not '
                'erase it: cancel and use "Find boards on the network" on the start screen.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancelar', 'Cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Borrar e instalar', 'Erase and install')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _log.clear();
    String file;
    try {
      final own = _ownFile;
      if (own != null) {
        file = own;
      } else {
        setState(() => _stage = _Stage.downloading);
        file = await widget.download(firmwareUrl(appVersion, chip.suffix));
      }
      // Never erase the board for a file that can not start it.
      final bad = checkImage(await widget.readFile(file), chip.kind, en: _en);
      if (bad != null) {
        if (mounted) {
          setState(() {
            _stage = _Stage.failed;
            _message = bad;
          });
        }
        return;
      }
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _message = tr(
          'No se pudo descargar el firmware ($e). Revisa internet o elige el archivo .bin a mano.',
          'Could not download the firmware ($e). Check the internet or pick the .bin file yourself.',
        );
      });
      return;
    }
    // From here on the job runs to the end even if the page is left
    // (leaving is blocked while busy): an erased board must get written.
    try {
      _setStage(_Stage.erasing);
      if (await _run(eraseArgs(port)) != 0) return _fail();
      _setStage(_Stage.writing);
      if (await _run(writeArgs(port, chip.kind == BoardKind.esp32s3 ? 'esp32s3' : 'esp32', file)) != 0) {
        return _fail();
      }
      _setStage(_Stage.done);
    } on Exception catch (e) {
      _log.add('$e');
      _fail();
    }
  }

  void _setStage(_Stage st) {
    if (!mounted) return;
    setState(() {
      _stage = st;
      _percent = 0;
    });
  }

  void _fail() {
    if (!mounted) return;
    setState(() {
      _stage = _Stage.failed;
      _message = explainFailure(_log.join('\n'), en: _en);
    });
  }

  Future<void> _pickFile() async {
    final f = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: 'Firmware', extensions: ['bin']),
      ],
    );
    if (f != null && mounted) setState(() => _ownFile = f.path);
  }

  String _chipText(ChipInfo c) => switch (c.kind) {
    BoardKind.esp32 => tr('ESP32 clásica', 'Classic ESP32'),
    BoardKind.esp32s3 => 'ESP32-S3',
    BoardKind.esp8266 => 'ESP8266',
    _ => c.name,
  };

  String get _stageText => switch (_stage) {
    _Stage.detecting => tr('Buscando la placa…', 'Looking for the board…'),
    _Stage.downloading => tr('Descargando Pixel Fox $appVersion…', 'Downloading Pixel Fox $appVersion…'),
    _Stage.erasing => tr('Borrando la placa (unos 15 s)…', 'Erasing the board (about 15 s)…'),
    _Stage.writing => tr('Instalando: $_percent %', 'Installing: $_percent %'),
    _ => '',
  };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final chip = _chip;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(tr('Instalar en una placa nueva (USB)', 'Install on a new board (USB)'))),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!widget.tool.available)
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    tr(
                      'Falta esptool.exe junto al programa. Descomprime de nuevo el zip completo de la versión.',
                      'esptool.exe is missing next to the program. Unzip the whole release zip again.',
                    ),
                  ),
                ),
              ),
            Text(
              tr(
                'Para una placa vacía (nueva) o que ya no arranca. Si el letrero funciona, actualiza por Wi-Fi como siempre.',
                'For an empty (new) board or one that no longer starts. If the sign works, update over Wi-Fi as usual.',
              ),
              style: t.bodyMedium,
            ),
            const SizedBox(height: 16),
            Text(
              tr('1. Enchufa la placa al PC con un cable USB', '1. Plug the board into the PC with a USB cable'),
              style: t.titleMedium,
            ),
            Text(
              tr('Usa un cable de datos (algunos cables solo cargan).', 'Use a data cable (some cables only charge).'),
              style: t.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(_ports.join(',')),
                    initialValue: _port,
                    decoration: InputDecoration(labelText: tr('Puerto', 'Port')),
                    items: [for (final p in _ports) DropdownMenuItem(value: p, child: Text(p))],
                    onChanged: _busy
                        ? null
                        : (v) => setState(() {
                            // Another port may be another board: detect again.
                            _port = v;
                            _chip = null;
                            _stage = _Stage.idle;
                            _message = '';
                          }),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: Text(tr('Buscar de nuevo', 'Search again')),
                  onPressed: _busy ? null : _findPorts,
                ),
              ],
            ),
            if (_ports.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  tr(
                    'No veo ninguna placa. Enchúfala y toca «Buscar de nuevo». Si sigue sin aparecer, instala el driver '
                        'CH340 o CP2102 (el chip USB de tu placa).',
                    'No board found. Plug it in and tap "Search again". If it still does not show, install the CH340 '
                        'or CP2102 driver (the USB chip of your board).',
                  ),
                  style: t.bodySmall,
                ),
              ),
            const SizedBox(height: 16),
            Text(tr('2. Reconocer la placa', '2. Recognise the board'), style: t.titleMedium),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.memory),
                label: Text(tr('Detectar placa', 'Detect board')),
                onPressed: _busy || _port == null || !widget.tool.available ? null : _detect,
              ),
            ),
            if (chip != null)
              ListTile(
                leading: Icon(
                  chip.installable ? Icons.check_circle : Icons.block,
                  color: chip.installable ? Colors.green : Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  '${_chipText(chip)}${chip.flash.isEmpty ? '' : ' · ${tr('memoria', 'flash')} ${chip.flash}'}',
                ),
                subtitle: Text(
                  chip.supported && !chip.flashOk
                      ? tr(
                          'Esta placa tiene ${chip.flash} de memoria y Pixel Fox necesita ${chip.minFlashMb}MB. Usa otra placa.',
                          'This board has ${chip.flash} of flash and Pixel Fox needs ${chip.minFlashMb}MB. Use another board.',
                        )
                      : chip.supported && !chip.psramOk
                      ? tr(
                          '${chip.name}. Ojo: no veo PSRAM; la versión S3 la necesita (placas N8R8 o N16R8).',
                          '${chip.name}. Note: no PSRAM found; the S3 version needs it (N8R8 or N16R8 boards).',
                        )
                      : chip.supported
                      ? chip.name
                      : chip.kind == BoardKind.esp8266
                      ? tr(
                          'Pixel Fox necesita una ESP32: la ESP8266 no tiene memoria para el mapa, el sonido y los shows.',
                          'Pixel Fox needs an ESP32: the ESP8266 has no room for the map, sound and shows.',
                        )
                      : tr(
                          'Esta placa todavía no tiene firmware Pixel Fox. Usa una ESP32 o ESP32-S3.',
                          'There is no Pixel Fox firmware for this board yet. Use an ESP32 or ESP32-S3.',
                        ),
                ),
              ),
            const SizedBox(height: 16),
            Text(tr('3. Instalar', '3. Install'), style: t.titleMedium),
            Text(
              _ownFile == null
                  ? tr(
                      'Se descarga Pixel Fox $appVersion para tu placa.',
                      'Pixel Fox $appVersion for your board is downloaded.',
                    )
                  : '${tr('Archivo', 'File')}: ${_ownFile!}',
              style: t.bodySmall,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _busy ? null : _pickFile,
                child: Text(tr('Elegir otro archivo .bin (-usb.bin)', 'Pick another .bin file (-usb.bin)')),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                icon: const Icon(Icons.system_update_alt),
                label: Text(tr('Borrar e instalar', 'Erase and install')),
                onPressed: _busy || chip == null || !chip.installable ? null : _install,
              ),
            ),
            if (_busy) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: _stage == _Stage.writing ? _percent / 100 : null),
              const SizedBox(height: 6),
              Text(_stageText),
            ],
            if (_stage == _Stage.done)
              Card(
                color: Colors.green.withValues(alpha: 0.15),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    tr(
                      '¡Programa instalado! Deja la placa enchufada y sigue abajo con tu Wi‑Fi y tus LED.',
                      'Program installed! Keep the board plugged in and go on below with your Wi‑Fi and your LEDs.',
                    ),
                  ),
                ),
              ),
            if (_stage == _Stage.done || _setupOnly) ...[
              const SizedBox(height: 12),
              BoardSetupCard(
                port: _port,
                serial: widget.serial,
                wledFor: widget.wledFor,
                setLeds: _stage == _Stage.done,
                onConnect: (host) => Navigator.of(context).pop(host),
              ),
            ],
            if (_stage != _Stage.done && !_setupOnly && !_busy)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.wifi),
                  label: Text(
                    tr(
                      'La placa ya tiene Pixel Fox: solo poner Wi‑Fi y LED',
                      'The board already has Pixel Fox: only set Wi‑Fi and LEDs',
                    ),
                  ),
                  onPressed: () => setState(() => _setupOnly = true),
                ),
              ),
            if (_message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            if (_log.isNotEmpty)
              ExpansionTile(
                title: Text(tr('Detalles', 'Details')),
                children: [
                  SelectableText(
                    _log.length > 200 ? _log.sublist(_log.length - 200).join('\n') : _log.join('\n'),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
