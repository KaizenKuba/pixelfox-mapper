import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../signs/sign_book_store.dart';
import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../usb/improv_setup.dart';
import '../usb/serial_port.dart';
import '../wled/wled_client.dart';

/// After the USB install (v0.37): the shop Wi-Fi, the LED type, count and
/// pin, all in one place. The Wi-Fi goes over the USB cable (Improv), the
/// board answers with its new address, and the LED settings go over that
/// Wi-Fi, so nobody has to open the WLED pages.
class BoardSetupCard extends StatefulWidget {
  final String? port;
  final SerialOpener serial;
  final WledClient Function(String host) wledFor;

  /// The board is ready at this address: connect the app to it.
  final void Function(String host) onConnect;

  /// Waits between steps (shorter in tests).
  final Duration settle;

  /// Also write the LED type, count and pin (on after a fresh install). Off
  /// for a board that already has Pixel Fox: its LED setup, a matrix
  /// included, stays as it is unless the user switches this on.
  final bool setLeds;

  const BoardSetupCard({
    super.key,
    required this.port,
    required this.onConnect,
    this.serial = openSerial,
    this.wledFor = WledClient.new,
    this.settle = const Duration(seconds: 3),
    this.setLeds = true,
  });

  @override
  State<BoardSetupCard> createState() => _BoardSetupCardState();
}

enum _Step { idle, wifi, leds, done, failed }

class _BoardSetupCardState extends State<BoardSetupCard> {
  static const _defaultPin = 16, _defaultCount = 30;
  final _ssid = TextEditingController(), _pass = TextEditingController();
  final _name = TextEditingController(text: 'Pixel Fox');
  final _count = TextEditingController(text: '$_defaultCount');
  final _pin = TextEditingController(text: '$_defaultPin'), _clock = TextEditingController(text: '18');
  LedChip _chip = ledChips.first;
  bool _hidePass = true;
  late bool _withLeds = widget.setLeds;
  _Step _step = _Step.idle;
  String _status = '';
  String? _host;

  bool get _busy => _step == _Step.wifi || _step == _Step.leds;

  @override
  void dispose() {
    for (final c in [_ssid, _pass, _name, _count, _pin, _clock]) {
      c.dispose();
    }
    super.dispose();
  }

  void _show(_Step s, String text) {
    if (mounted) {
      setState(() {
        _step = s;
        _status = text;
      });
    }
  }

  LedOutput _output() => LedOutput(
    type: _chip.type,
    order: _chip.order,
    pins: [int.tryParse(_pin.text) ?? -1, if (_chip.twoWire) int.tryParse(_clock.text) ?? -1],
    count: int.tryParse(_count.text) ?? 0,
  );

  String? _check() {
    final ssid = _ssid.text.trim();
    if (ssid.isEmpty) return tr('Escribe el nombre de la Wi‑Fi del local.', 'Type the name of the shop Wi‑Fi.');
    try {
      improvWifiPacket(ssid, _pass.text);
    } on ArgumentError {
      return tr('El nombre de la Wi‑Fi o la clave es demasiado largo.', 'The Wi‑Fi name or password is too long.');
    }
    return _withLeds ? checkOutput(_output(), _chip, en: S.lang.value != 'es') : null;
  }

  /// Asks the board for its address over USB; with [ssid] also gives it the
  /// Wi-Fi first.
  Future<WifiSetupResult?> _overUsb(String port, {String? ssid, String password = ''}) async {
    SerialLink link;
    try {
      link = widget.serial(port);
    } on Exception {
      _show(
        _Step.failed,
        tr(
          'No se pudo abrir $port. Cierra otros programas que usen la placa y prueba otra vez.',
          'Could not open $port. Close other programs that use the board and try again.',
        ),
      );
      return null;
    }
    try {
      return await improvJoin(link, ssid: ssid, password: password);
    } on Exception {
      return const WifiNoAnswer();
    } finally {
      link.close();
    }
  }

  /// The port picked above, or null after telling the user to pick one.
  String? _port() {
    final port = widget.port;
    if (port == null) _show(_Step.failed, tr('Elige el puerto de la placa arriba.', 'Pick the board\'s port above.'));
    return port;
  }

  Future<void> _save() async {
    final port = _port();
    if (port == null) return;
    final problem = _check();
    if (problem != null) {
      _show(_Step.failed, problem);
      return;
    }
    final ssid = _ssid.text.trim();
    _show(
      _Step.wifi,
      tr(
        'Dando la Wi‑Fi «$ssid» a la placa por USB… (hasta 45 s)',
        'Giving the Wi‑Fi "$ssid" to the board over USB… (up to 45 s)',
      ),
    );
    // A board just installed restarts first.
    await Future<void>.delayed(widget.settle);
    if (!mounted) return;
    final r = await _overUsb(port, ssid: ssid, password: _pass.text);
    if (r == null || !mounted) return;
    switch (r) {
      case WifiRefused():
        _show(
          _Step.failed,
          tr(
            'La placa no pudo entrar a «$ssid». Revisa el nombre y la clave (las mayúsculas cuentan) y que la Wi‑Fi sea de 2,4 GHz.',
            'The board could not join "$ssid". Check the name and password (capitals count) and that the Wi‑Fi is 2.4 GHz.',
          ),
        );
      case WifiNoAnswer():
        _show(
          _Step.failed,
          tr(
            'La placa no contesta por USB. Desenchúfala y enchúfala, espera 10 segundos y prueba otra vez.',
            'The board does not answer over USB. Unplug and plug it in, wait 10 seconds and try again.',
          ),
        );
      case WifiJoined(:final host):
        if (_withLeds) {
          await _sendLeds(host);
        } else {
          setState(() => _host = host);
          _show(_Step.done, '');
        }
    }
  }

  Future<void> _sendLeds(String host) async {
    _show(_Step.leds, tr('La placa está en $host. Guardando los LED…', 'The board is at $host. Saving the LEDs…'));
    final w = widget.wledFor(host);
    try {
      await _waitForBoard(w);
      final name = _name.text.trim().isEmpty ? 'Pixel Fox' : _name.text.trim();
      // No brightness limiter: WLED's 850 mA default made a new board look
      // very dim (Mamfred 28.12). "Placa y LED" can switch it on.
      final o = _output();
      await w.setConfig({
        ...BoardLayout([
          BoardOutput(o, [SignPiece.strip(tr('Cinta', 'Strip'), o.count)]),
        ]).cfg(),
        'id': {'name': name},
      });
      await w.reboot();
      unawaited(SignBookStore.remember(name, host).catchError((_) {}));
      if (!mounted) return;
      setState(() => _host = host);
      _show(_Step.done, '');
    } on Exception {
      if (!mounted) return;
      setState(() => _host = host);
      _show(
        _Step.failed,
        tr(
          'La Wi‑Fi quedó bien (la placa está en $host), pero no se pudieron guardar los LED. '
              'Conecta el PC a la misma Wi‑Fi y prueba otra vez, o ponlos en «Placa y LED».',
          'The Wi‑Fi is set (the board is at $host), but the LEDs could not be saved. '
              'Put the PC on the same Wi‑Fi and try again, or set them in "Board and LEDs".',
        ),
      );
    }
  }

  /// The board needs a moment on the new Wi-Fi before it answers.
  Future<void> _waitForBoard(WledClient w) async {
    const tries = 10;
    for (var k = 0; ; k++) {
      try {
        await w.info();
        return;
      } on Exception {
        if (k >= tries) rethrow;
        await Future<void>.delayed(widget.settle);
      }
    }
  }

  Future<void> _findAddress() async {
    final port = _port();
    if (port == null) return;
    _show(_Step.wifi, tr('Preguntando su dirección a la placa por USB…', 'Asking the board for its address over USB…'));
    final r = await _overUsb(port);
    if (r == null || !mounted) return;
    if (r case WifiJoined(:final host)) {
      setState(() => _host = host);
      _show(_Step.done, '');
    } else {
      _show(
        _Step.failed,
        tr(
          'La placa no tiene Wi‑Fi todavía (o no contesta). Escribe tu Wi‑Fi arriba y toca «Guardar en la placa».',
          'The board has no Wi‑Fi yet (or does not answer). Type your Wi‑Fi above and tap "Save to the board".',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    Widget field(TextEditingController c, String label, {bool number = false, bool secret = false, Widget? suffix}) =>
        TextField(
          controller: c,
          enabled: !_busy,
          obscureText: secret,
          keyboardType: number ? TextInputType.number : null,
          inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
          decoration: InputDecoration(labelText: label, isDense: true, suffixIcon: suffix),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('2. Tu Wi‑Fi y tus LED', '2. Your Wi‑Fi and your LEDs'), style: t.titleMedium),
            Text(
              tr(
                'Todo por el mismo cable USB: no hace falta entrar a WLED.',
                'All through the same USB cable: no need to open WLED.',
              ),
              style: t.bodySmall,
            ),
            const SizedBox(height: 8),
            field(_ssid, tr('Nombre de la Wi‑Fi del local', 'Shop Wi‑Fi name')),
            const SizedBox(height: 6),
            field(
              _pass,
              tr('Clave de la Wi‑Fi', 'Wi‑Fi password'),
              secret: _hidePass,
              suffix: IconButton(
                tooltip: tr('Mostrar u ocultar', 'Show or hide'),
                icon: Icon(_hidePass ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hidePass = !_hidePass),
              ),
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _withLeds,
              onChanged: _busy ? null : (v) => setState(() => _withLeds = v),
              title: Text(tr('Poner también los LED (tipo, cantidad, pin)', 'Also set the LEDs (type, count, pin)')),
              subtitle: _withLeds
                  ? null
                  : Text(tr('Los LED de la placa se quedan como están.', 'The board\'s LEDs stay as they are.')),
            ),
            if (_withLeds) ...[
              field(_name, tr('Nombre del letrero', 'Sign name')),
              const SizedBox(height: 6),
              DropdownButtonFormField<LedChip>(
                initialValue: _chip,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('Tipo de LED', 'LED type'), isDense: true),
                items: [
                  for (final c in ledChips)
                    DropdownMenuItem(
                      value: c,
                      child: Text(c.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _busy ? null : (c) => setState(() => _chip = c ?? _chip),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: field(_count, tr('Cantidad de LED (píxeles)', 'Number of LEDs (pixels)'), number: true),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: field(_pin, tr('Pin de datos (GPIO)', 'Data pin (GPIO)'), number: true)),
                  if (_chip.twoWire) ...[
                    const SizedBox(width: 8),
                    Expanded(child: field(_clock, tr('Pin de reloj', 'Clock pin'), number: true)),
                  ],
                ],
              ),
              Text(
                tr(
                  'El pin es donde va el cable de datos de la cinta (en muchas placas 16 o 2).',
                  'The pin is where the strip\'s data wire goes (on many boards 16 or 2).',
                ),
                style: t.bodySmall,
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.icon(
                  icon: const Icon(Icons.save_alt),
                  label: Text(tr('Guardar en la placa', 'Save to the board')),
                  onPressed: _busy ? null : _save,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.search),
                  label: Text(tr('Ya tiene Wi‑Fi: buscar su dirección', 'Already has Wi‑Fi: find its address')),
                  onPressed: _busy ? null : _findAddress,
                ),
              ],
            ),
            if (_busy) ...[
              const SizedBox(height: 10),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text(_status),
            ],
            if (_step == _Step.failed && _status.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_status, style: TextStyle(color: cs.error)),
              ),
            if (_host != null && !_busy)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('¡Listo! El letrero está en $_host.', 'Done! The sign is at $_host.'),
                        style: t.titleSmall,
                      ),
                    ),
                    FilledButton(
                      onPressed: () => widget.onConnect(_host!),
                      child: Text(tr('Conectar a este letrero', 'Connect to this sign')),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
