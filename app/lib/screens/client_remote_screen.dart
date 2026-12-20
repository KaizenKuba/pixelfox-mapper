import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../studio/studio_common.dart' show tr;
import '../wled/wled_client.dart';

/// Icons the installer can give to a client button.
const Map<String, IconData> clientIcons = {
  'star': Icons.star,
  'show': Icons.auto_awesome,
  'sun': Icons.wb_sunny,
  'moon': Icons.nightlight,
  'heart': Icons.favorite,
  'music': Icons.music_note,
  'xmas': Icons.park,
  'party': Icons.celebration,
  'sale': Icons.local_offer,
  'coffee': Icons.local_cafe,
};

IconData clientIcon(String key) => clientIcons[key] ?? Icons.star;

/// Asks the installer PIN. True when it is right.
Future<bool> askInstallerPin(BuildContext context, ClientSetup setup) async {
  final ok = await showDialog<bool>(context: context, builder: (_) => _PinDialog(setup: setup));
  return ok ?? false;
}

class _PinDialog extends StatefulWidget {
  final ClientSetup setup;
  const _PinDialog({required this.setup});

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _pin = TextEditingController();
  bool _wrong = false;

  void _check() {
    if (widget.setup.checkPin(_pin.text.trim())) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _wrong = true);
      _pin.clear();
    }
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('PIN del instalador', 'Installer PIN')),
        content: TextField(
          controller: _pin,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: ClientSetup.maxPin,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(errorText: _wrong ? tr('PIN incorrecto', 'Wrong PIN') : null),
          onSubmitted: (_) => _check(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancelar', 'Cancel'))),
          FilledButton(onPressed: _check, child: Text(tr('Entrar', 'Enter'))),
        ],
      );
}

/// The shop owner's remote: on/off, brightness and big buttons. Leaving it
/// needs the installer PIN; the screen pops with true when unlocked.
class ClientRemoteScreen extends StatefulWidget {
  final WledClient wled;
  final ClientSetup setup;
  const ClientRemoteScreen({super.key, required this.wled, required this.setup});

  @override
  State<ClientRemoteScreen> createState() => _ClientRemoteScreenState();
}

class _ClientRemoteScreenState extends State<ClientRemoteScreen> {
  static const _briDelay = Duration(milliseconds: 250);

  bool _on = true;
  double _bri = 128;
  int? _playing;
  String? _error;
  Timer? _briTimer;
  bool _unlocking = false;

  ClientSetup get _setup => widget.setup;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _briTimer?.cancel();
    super.dispose();
  }

  /// Reads the sign and pulls its brightness down to the installer's
  /// maximum (a preset or a power-on can bring back a higher value).
  Future<void> _load() async {
    await _run(() async {
      final p = await widget.wled.power();
      final capped = _setup.clampBrightness(p.brightness);
      if (p.on && capped < p.brightness) await widget.wled.setBrightness(capped);
      if (!mounted) return;
      setState(() {
        _on = p.on;
        _bri = capped.toDouble();
      });
    });
  }

  /// Runs a call to the sign and shows a simple message when it fails.
  Future<void> _run(Future<void> Function() call) async {
    try {
      await call();
      if (mounted && _error != null) setState(() => _error = null);
    } on Exception {
      if (mounted) {
        setState(() => _error = tr('No se pudo hablar con el letrero. Revisa el Wi‑Fi.',
            'Could not reach the sign. Check the Wi‑Fi.'));
      }
    }
  }

  void _setOn(bool on) {
    _briTimer?.cancel();
    setState(() => _on = on);
    unawaited(_afterSend(widget.wled.setPower(on)));
  }

  /// After a command: read the sign back (true state, brightness cap).
  Future<void> _afterSend(Future<void> command) async {
    await _run(() => command);
    await _load();
  }

  void _setBri(double v) {
    setState(() => _bri = v);
    _briTimer?.cancel();
    _briTimer = Timer(_briDelay, () => unawaited(_run(() => widget.wled.setBrightness(v.round()))));
  }

  void _play(ClientButton b) {
    _briTimer?.cancel();
    setState(() {
      _playing = b.presetId;
      _on = true;
    });
    unawaited(_afterSend(widget.wled.playPreset(b.presetId)));
  }

  Future<void> _unlock() async {
    if (_unlocking) return;
    _unlocking = true;
    try {
      if (await askInstallerPin(context, _setup) && mounted) Navigator.of(context).pop(true);
    } finally {
      _unlocking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final title = _setup.name.isEmpty ? tr('Mi letrero', 'My sign') : _setup.name;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_unlock());
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(title),
          actions: [
            IconButton(
              tooltip: tr('Instalador (PIN)', 'Installer (PIN)'),
              icon: const Icon(Icons.lock_outline),
              onPressed: _unlock,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  SwitchListTile(
                    value: _on,
                    onChanged: _setOn,
                    secondary: Icon(_on ? Icons.lightbulb : Icons.lightbulb_outline, size: 32),
                    title: Text(_on ? tr('Encendido', 'On') : tr('Apagado', 'Off'), style: t.titleLarge),
                  ),
                  Row(children: [
                    const Icon(Icons.brightness_low),
                    Expanded(
                      child: Slider(
                        value: _bri.clamp(1, _setup.maxBrightness.toDouble()),
                        min: 1,
                        max: _setup.maxBrightness.toDouble(),
                        onChanged: _on ? _setBri : null,
                        label: tr('Brillo', 'Brightness'),
                      ),
                    ),
                    const Icon(Icons.brightness_high),
                  ]),
                ]),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(_error!, style: t.bodyMedium?.copyWith(color: cs.error)),
              ),
            const SizedBox(height: 12),
            if (_setup.buttons.isEmpty)
              Text(tr('El instalador todavía no eligió programas.', 'The installer has not picked any programs yet.'))
            else
              GridView.count(
                crossAxisCount: MediaQuery.sizeOf(context).width > 700 ? 4 : 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.3,
                children: [for (final b in _setup.buttons) _button(b, cs, t)],
              ),
          ],
        ),
      ),
    );
  }

  Widget _button(ClientButton b, ColorScheme cs, TextTheme t) {
    final active = _playing == b.presetId;
    return Material(
      color: active ? cs.primaryContainer : cs.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _play(b),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(clientIcon(b.icon), size: 40, color: active ? cs.primary : cs.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(b.label, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleMedium),
          ]),
        ),
      ),
    );
  }
}
