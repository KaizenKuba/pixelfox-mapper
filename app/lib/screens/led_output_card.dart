import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../studio/studio_common.dart' show tr;

/// Usual clock pin for two-wire strips (APA102) on an ESP32 DevKit.
const _defaultClockPin = 18;

/// One output of the board: its strip type, colour order and pins (and
/// its pixel count when [showCount]). [footer] goes under the fields
/// ("Placa y LED" puts the output's pieces there).
class LedOutputCard extends StatelessWidget {
  final int index;
  final LedOutput out;
  final String? chipId;
  final String? problem;
  final ValueChanged<LedOutput> onChanged;
  final ValueChanged<String> onChip;

  final bool showCount;
  final Widget? title;
  final Widget? footer;

  const LedOutputCard({
    super.key,
    this.showCount = true,
    this.title,
    this.footer,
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
            title ?? Text('${tr('Salida', 'Output')} ${index + 1}', style: t.titleMedium),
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
                  width: 170,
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
                if (showCount)
                  NumberField(
                    label: tr('Píxeles', 'Pixels'),
                    value: out.count,
                    onChanged: (v) => onChanged(out.copyWith(count: v)),
                  ),
                NumberField(
                  label: chip?.twoWire ?? false ? tr('Pin datos', 'Data pin') : tr('Pin', 'Pin'),
                  value: out.pins.isEmpty ? 0 : out.pins[0],
                  onChanged: (v) => onChanged(out.copyWith(pins: [v, ...out.pins.skip(1)])),
                ),
                if (chip?.twoWire ?? false)
                  NumberField(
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
            ?footer,
          ],
        ),
      ),
    );
  }
}

/// A small whole-number field.
class NumberField extends StatelessWidget {
  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  const NumberField({super.key, required this.label, required this.value, required this.onChanged});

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
