import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../studio/studio_common.dart' show tr;
import '../wled/wled_client.dart';
import 'client_remote_screen.dart';

/// One WLED preset in the setup list: shown to the client or not.
class _Choice {
  final int presetId;
  final TextEditingController label;
  bool shown;
  String icon;
  _Choice(this.presetId, String text, {this.shown = false, this.icon = 'star'})
      : label = TextEditingController(text: text);
}

/// Installer screen: name, PIN, brightness limit and which presets the
/// client may start. Saved on the sign as /pfclient.json.
class ClientSetupScreen extends StatefulWidget {
  final WledClient wled;
  const ClientSetupScreen({super.key, required this.wled});

  @override
  State<ClientSetupScreen> createState() => _ClientSetupScreenState();
}

class _ClientSetupScreenState extends State<ClientSetupScreen> {
  final _name = TextEditingController();
  final _pin = TextEditingController();
  final List<_Choice> _choices = [];
  ClientSetup? _current;
  double _maxBri = 200;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    for (final c in _choices) {
      c.label.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final current = await widget.wled.clientSetup();
      final presets = await widget.wled.presets();
      final show = await widget.wled.loadShow();
      final found = ClientSetup.buttonsFromPresets(presets, showStepCount: show?.steps.length ?? 0);
      final saved = {for (final b in current?.buttons ?? const <ClientButton>[]) b.presetId: b};
      if (!mounted) return;
      setState(() {
        _current = current;
        _name.text = current?.name ?? '';
        _maxBri = (current?.maxBrightness ?? 200).toDouble();
        for (final b in found) {
          final s = saved[b.presetId];
          _choices.add(_Choice(b.presetId, s?.label ?? b.label,
              shown: current == null || s != null, icon: s?.icon ?? b.icon));
        }
        // Buttons whose preset was renamed or is not in the list any more.
        for (final s in saved.values.where((s) => !found.any((b) => b.presetId == s.presetId))) {
          _choices.add(_Choice(s.presetId, s.label, shown: true, icon: s.icon));
        }
        _loading = false;
      });
    } on Exception catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  List<ClientButton> get _buttons => [
        for (final c in _choices)
          if (c.shown && c.label.text.trim().isNotEmpty) ClientButton(c.label.text.trim(), c.presetId, icon: c.icon),
      ];

  /// The setup from the form, or null with a message when the PIN is missing.
  ClientSetup? _build() {
    final pin = _pin.text.trim();
    final current = _current;
    if (pin.isEmpty && current != null) {
      return current.copyWith(name: _name.text, maxBrightness: _maxBri.round(), buttons: _buttons);
    }
    if (!ClientSetup.validPin(pin)) {
      _snack(tr('El PIN debe tener de 4 a 8 números.', 'The PIN must have 4 to 8 digits.'));
      return null;
    }
    return ClientSetup.create(name: _name.text, pin: pin, maxBrightness: _maxBri.round(), buttons: _buttons);
  }

  Future<void> _save() async {
    final setup = _build();
    if (setup == null) return;
    setState(() => _busy = true);
    try {
      await widget.wled.saveClientSetup(setup);
      if (!mounted) return;
      setState(() {
        _current = setup;
        _pin.clear();
      });
      _snack(tr('Guardado en el letrero. Al conectarse se abrirá el control del cliente.',
          'Saved on the sign. On connecting, the client remote opens.'));
    } on Exception catch (e) {
      _snack(tr('No se pudo guardar: $e', 'Could not save: $e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _turnOff() async {
    setState(() => _busy = true);
    try {
      await widget.wled.saveClientSetup(null);
      if (!mounted) return;
      setState(() => _current = null);
      _snack(tr('Modo cliente desactivado.', 'Client mode turned off.'));
    } on Exception catch (e) {
      _snack(tr('No se pudo guardar: $e', 'Could not save: $e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _try() async {
    final setup = _build();
    if (setup == null) return;
    await Navigator.of(context)
        .push(MaterialPageRoute<bool>(builder: (_) => ClientRemoteScreen(wled: widget.wled, setup: setup)));
  }

  void _snack(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Modo cliente (PIN)', 'Client mode (PIN)'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  tr('El dueño del local abre la app y ve solo: encender/apagar, brillo y los programas que elijas. '
                      'Para todo lo demás se pide tu PIN.',
                      'The shop owner opens the app and sees only: on/off, brightness and the programs you pick. '
                      'Everything else asks for your PIN.'),
                  style: t.bodyMedium,
                ),
                if (_error != null) ...[
                  Text(tr('No se pudo leer el letrero: $_error', 'Could not read the sign: $_error'),
                      style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  TextButton.icon(
                    icon: const Icon(Icons.refresh),
                    label: Text(tr('Reintentar', 'Retry')),
                    onPressed: () {
                      setState(() {
                        _error = null;
                        _loading = true;
                        for (final c in _choices) {
                          c.label.dispose();
                        }
                        _choices.clear();
                      });
                      unawaited(_load());
                    },
                  ),
                ],
                const SizedBox(height: 16),
                TextField(
                  controller: _name,
                  decoration: InputDecoration(labelText: tr('Nombre del local o letrero', 'Shop or sign name')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: ClientSetup.maxPin,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: _current == null ? tr('PIN del instalador', 'Installer PIN') : tr('PIN nuevo', 'New PIN'),
                    helperText: _current == null
                        ? tr('4 a 8 números. No se lo des al cliente.', '4 to 8 digits. Don\'t give it to the client.')
                        : tr('Vacío = se mantiene el PIN actual.', 'Empty = keep the current PIN.'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(tr('Brillo máximo para el cliente: ${(_maxBri / 2.55).round()} %',
                    'Maximum brightness for the client: ${(_maxBri / 2.55).round()} %')),
                Slider(value: _maxBri, min: 20, max: 255, onChanged: (v) => setState(() => _maxBri = v)),
                const SizedBox(height: 8),
                Text(tr('Programas que ve el cliente', 'Programs the client sees'), style: t.titleMedium),
                if (_choices.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(tr(
                        'No hay programas guardados. Guarda un show (Estudio o línea de tiempo) o un preset con nombre en WLED.',
                        'No saved programs. Save a show (Studio or timeline) or a named preset in WLED.')),
                  ),
                for (final c in _choices) _choiceRow(c),
                const SizedBox(height: 20),
                Wrap(spacing: 12, runSpacing: 8, children: [
                  FilledButton.icon(
                    icon: const Icon(Icons.save),
                    label: Text(tr('Guardar en el letrero', 'Save on the sign')),
                    onPressed: _busy || _error != null ? null : _save,
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.phone_android),
                    label: Text(tr('Probar como cliente', 'Try as client')),
                    onPressed: _busy || _error != null ? null : _try,
                  ),
                  if (_current != null)
                    TextButton.icon(
                      icon: const Icon(Icons.lock_open),
                      label: Text(tr('Quitar modo cliente', 'Turn client mode off')),
                      onPressed: _busy ? null : _turnOff,
                    ),
                ]),
                const SizedBox(height: 16),
                Text(
                  tr('Consejo: en WLED (Config → Security & Updates) pon también un "Settings PIN", así nadie cambia la configuración desde el navegador.',
                      'Tip: in WLED (Config → Security & Updates) also set a "Settings PIN", so nobody changes the settings from a browser.'),
                  style: t.bodySmall,
                ),
              ],
            ),
    );
  }

  Widget _choiceRow(_Choice c) => Row(children: [
        Checkbox(value: c.shown, onChanged: (v) => setState(() => c.shown = v ?? false)),
        DropdownButton<String>(
          value: clientIcons.containsKey(c.icon) ? c.icon : 'star',
          underline: const SizedBox.shrink(),
          items: [
            for (final e in clientIcons.entries) DropdownMenuItem(value: e.key, child: Icon(e.value)),
          ],
          onChanged: (v) => setState(() => c.icon = v ?? 'star'),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: c.label,
            enabled: c.shown,
            decoration: InputDecoration(isDense: true, helperText: 'Preset ${c.presetId}'),
          ),
        ),
      ]);
}
