import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../wled/wled_client.dart';

/// "Tipo de LED": which strip is on each output of the board, its colour
/// order, pin and number of pixels (hw.led.ins in cfg.json).
class LedSetupScreen extends StatefulWidget {
  final WledClient wled;
  const LedSetupScreen({super.key, required this.wled});

  @override
  State<LedSetupScreen> createState() => _LedSetupScreenState();
}

class _LedSetupScreenState extends State<LedSetupScreen> with LangAware {
  List<LedOutput>? _outs;

  /// The strip picked per output. Several strips share one WLED type
  /// (WS2812B and WS2815), so the board alone can't tell them apart.
  List<String?> _chipIds = [];
  String? _error;
  bool _saving = false;
  String _saved = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final cfg = await widget.wled.config();
      if (!mounted) return;
      setState(() {
        _outs = ledOutputsFromCfg(cfg);
        _chipIds = [for (final o in _outs!) chipFor(o.type, o.order)?.id];
        _error = null;
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '${tr('No pude leer el letrero', 'Could not read the sign')}: $e');
    }
  }

  void _set(int i, LedOutput o) => setState(() {
    _outs = [..._outs!]..[i] = o;
    _saved = '';
  });

  Future<void> _save() async {
    final outs = _outs;
    if (outs == null) return;
    setState(() {
      _saving = true;
      _error = null;
      _saved = '';
    });
    try {
      await widget.wled.setConfig(ledOutputsCfg(outs));
      // The board applies new outputs in its loop: read them back to be sure.
      await Future<void>.delayed(const Duration(seconds: 2));
      final back = ledOutputsFromCfg(await widget.wled.config());
      if (!mounted) return;
      setState(() {
        if (sameOutputs(outs, back)) {
          _saved = tr(
            'Guardado. El letrero ya usa la nueva configuración.',
            'Saved. The sign already uses the new setup.',
          );
        } else {
          _error = tr(
            'El letrero no aceptó todo (quizás ese pin no sirve en esta placa). Muestro lo que quedó guardado.',
            'The sign did not accept everything (maybe that pin does not work on this board). Showing what was saved.',
          );
          _outs = back;
          _chipIds = [for (final o in back) chipFor(o.type, o.order)?.id];
        }
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '${S.of('error')}: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final outs = _outs;
    final en = S.lang.value == 'en';
    final shared = outs == null ? const <int>{} : sharedPins(outs);
    final problems = [
      if (outs != null)
        for (final o in outs)
          checkOutput(o, chipFor(o.type, o.order), en: en) ??
              (o.pins.any(shared.contains)
                  ? tr('Dos salidas no pueden usar el mismo pin.', 'Two outputs can not use the same pin.')
                  : null),
    ];
    final ok = outs != null && problems.every((p) => p == null);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Tipo de LED', 'LED type'))),
      body: _error != null && outs == null
          ? Center(child: Text(_error!))
          : outs == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  tr(
                    'Elige la cinta que tiene cada salida de la placa. Si los colores salen cambiados '
                        '(pides rojo y sale verde), cambia el orden de colores.',
                    'Pick the strip on each board output. If colours come out swapped (red shows green), '
                        'change the colour order.',
                  ),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < outs.length; i++)
                  _OutputCard(
                    index: i,
                    out: outs[i],
                    chipId: _chipIds[i],
                    problem: problems[i],
                    onChanged: (o) => _set(i, o),
                    onChip: (id) => setState(() => _chipIds = [..._chipIds]..[i] = id),
                  ),
                if (outs.isEmpty) Text(tr('La placa no tiene salidas LED.', 'The board has no LED outputs.')),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.save),
                    label: Text(tr('Guardar en el letrero', 'Save to the sign')),
                    onPressed: ok && !_saving && outs.isNotEmpty ? _save : null,
                  ),
                ),
                if (_saved.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_saved)),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
              ],
            ),
    );
  }
}

/// Usual clock pin for two-wire strips (APA102) on an ESP32 DevKit.
const _defaultClockPin = 18;

class _OutputCard extends StatelessWidget {
  final int index;
  final LedOutput out;
  final String? chipId;
  final String? problem;
  final ValueChanged<LedOutput> onChanged;
  final ValueChanged<String> onChip;

  const _OutputCard({
    required this.index,
    required this.out,
    required this.chipId,
    required this.problem,
    required this.onChanged,
    required this.onChip,
  });

  @override
  Widget build(BuildContext context) {
    final chip =
        ledChips.where((c) => c.id == chipId && c.type == out.type).firstOrNull ?? chipFor(out.type, out.order);
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${tr('Salida', 'Output')} ${index + 1}', style: t.titleMedium),
            DropdownButtonFormField<String>(
              initialValue: chip?.id,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Cinta', 'Strip')),
              hint: Text('${tr('Otro tipo', 'Other type')} (${out.type})'),
              items: [for (final c in ledChips) DropdownMenuItem(value: c.id, child: Text(c.name))],
              onChanged: (id) {
                final c = ledChips.firstWhere((c) => c.id == id);
                onChip(c.id);
                final data = out.pins.isEmpty ? 2 : out.pins[0];
                final clock = out.pins.length > 1 ? out.pins[1] : (data == _defaultClockPin ? 19 : _defaultClockPin);
                // Keep the white-swap bits WLED stores in the high nibble.
                onChanged(
                  out.copyWith(
                    type: c.type,
                    order: (out.order & 0xF0) | c.order,
                    pins: c.twoWire ? [data, clock] : [data],
                  ),
                );
              },
            ),
            if (chip != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('${chip.volts} V · ${chip.hint}', style: t.bodySmall),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: 130,
                  child: DropdownButtonFormField<int>(
                    initialValue: out.order & 0x0F,
                    decoration: InputDecoration(labelText: tr('Orden de colores', 'Colour order')),
                    items: [
                      for (var i = 0; i < colourOrders.length; i++)
                        DropdownMenuItem(value: i, child: Text(colourOrders[i])),
                    ],
                    onChanged: (v) => onChanged(out.copyWith(order: (out.order & 0xF0) | (v ?? 0))),
                  ),
                ),
                _NumberField(
                  label: tr('Píxeles', 'Pixels'),
                  value: out.count,
                  onChanged: (v) => onChanged(out.copyWith(count: v)),
                ),
                _NumberField(
                  label: chip?.twoWire ?? false ? tr('Pin datos', 'Data pin') : tr('Pin', 'Pin'),
                  value: out.pins.isEmpty ? 0 : out.pins[0],
                  onChanged: (v) => onChanged(out.copyWith(pins: [v, ...out.pins.skip(1)])),
                ),
                if (chip?.twoWire ?? false)
                  _NumberField(
                    label: tr('Pin reloj', 'Clock pin'),
                    value: out.pins.length > 1 ? out.pins[1] : 0,
                    onChanged: (v) => onChanged(out.copyWith(pins: [out.pins.isEmpty ? 0 : out.pins[0], v])),
                  ),
              ],
            ),
            if (problem != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(problem!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
    );
  }
}

class _NumberField extends StatelessWidget {
  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  const _NumberField({required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 110,
    child: TextFormField(
      key: ValueKey(label),
      initialValue: '$value',
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label),
      onFieldSubmitted: (s) => onChanged(int.tryParse(s.trim()) ?? value),
      onChanged: (s) {
        final v = int.tryParse(s.trim());
        if (v != null) onChanged(v);
      },
    ),
  );
}
