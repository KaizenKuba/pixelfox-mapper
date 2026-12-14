import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:pixelfox_core/pixelfox_core.dart';

import 'studio_common.dart';

/// Settings of the selected clip.
class ClipPanel extends StatelessWidget {
  final StudioProject project;
  final StudioClip clip;

  /// While a slider moves (no undo step yet).
  final VoidCallback onChanged;

  /// When a change is finished (one undo step).
  final VoidCallback onCommit;
  final VoidCallback onDelete;
  final VoidCallback onDuplicate;

  const ClipPanel({
    super.key,
    required this.project,
    required this.clip,
    required this.onChanged,
    required this.onCommit,
    required this.onDelete,
    required this.onDuplicate,
  });

  @override
  Widget build(BuildContext context) {
    final c = clip;
    final t = Theme.of(context).textTheme;
    final title = switch (c.kind) {
      ClipKind.effect => effectLabel(c.name),
      ClipKind.image => project.image(c.imageId)?.name ?? tr('Imagen', 'Picture'),
      ClipKind.color => tr('Color fijo', 'Plain colour'),
      ClipKind.paint => tr('Pintura a mano', 'Hand painting'),
      ClipKind.output => '${tr('Relé', 'Relay')} ${c.fx + 1}',
    };

    Widget slider(String label, int value, int max, void Function(int) set,
        {String Function(int)? show, int min = 0}) {
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(children: [
          SizedBox(width: 92, child: Text(label, style: t.bodySmall)),
          Expanded(
            child: Slider(
              value: value.clamp(min, max).toDouble(),
              min: min.toDouble(),
              max: max.toDouble(),
              onChanged: (v) {
                set(v.round());
                onChanged();
              },
              onChangeEnd: (_) => onCommit(),
            ),
          ),
          SizedBox(
              width: 42,
              child: Text(show?.call(value) ?? '$value', textAlign: TextAlign.right, style: t.bodySmall)),
        ]),
      );
    }

    Widget toggle(String label, bool value, void Function(bool) set, {String? hint}) => SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          subtitle: hint == null ? null : Text(hint, style: t.bodySmall),
          value: value,
          onChanged: (v) {
            set(v);
            onCommit();
          },
        );

    Widget colorButton(String label, int value, void Function(int) set) => Expanded(
          child: OutlinedButton.icon(
            icon: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(color: Color(value), borderRadius: BorderRadius.circular(4))),
            label: Text(label),
            onPressed: () async {
              final v = await pickColor(context, value);
              if (v != null) {
                set(v);
                onCommit();
              }
            },
          ),
        );

    String pct(int v) => '${(v * 100 / 255).round()}%';

    Widget choice<T>(String label, T value, List<T> values, String Function(T) name, void Function(T) set) =>
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            SizedBox(width: 92, child: Text(label, style: t.bodySmall)),
            Expanded(
              child: DropdownButton<T>(
                isExpanded: true,
                value: value,
                items: [for (final v in values) DropdownMenuItem(value: v, child: Text(name(v)))],
                onChanged: (v) {
                  if (v == null) return;
                  set(v);
                  onCommit();
                },
              ),
            ),
          ]),
        );

    // "Direction" + moving position, like pro LED designers.
    List<Widget> direction() => [
          choice<ClipDirection>(tr('Dirección', 'Direction'), c.direction, ClipDirection.values,
              (d) => switch (d) {
                    ClipDirection.auto => c.kind == ClipKind.image
                        ? tr('Orden de la cinta', 'Strip order')
                        : tr('Izquierda → derecha', 'Left → right'),
                    ClipDirection.sequential => tr('Secuencial (cinta)', 'Sequential (strip)'),
                    ClipDirection.x => tr('Horizontal (X)', 'Horizontal (X)'),
                    ClipDirection.y => tr('Vertical (Y)', 'Vertical (Y)'),
                    ClipDirection.circular => tr('Circular (desde el centro)', 'Circular (from the centre)'),
                    ClipDirection.angular => tr('Angular (como un reloj)', 'Angular (like a clock)'),
                  },
              (v) => c.direction = v),
          if (c.direction == ClipDirection.x ||
              c.direction == ClipDirection.y ||
              (c.direction == ClipDirection.auto && c.kind == ClipKind.color))
            slider(tr('Ángulo', 'Angle'), c.amount, 255, (v) => c.amount = v,
                show: (v) => '${((v - 128) * 360 / 256).round()}°'),
          slider(tr('Tamaño', 'Size'), c.size, 255, (v) => c.size = v,
              show: (v) => '${math.pow(2, (v - 128) / 64).toStringAsFixed(1)}x'),
          slider(tr('Posición', 'Position'), c.position, 255, (v) => c.position = v, show: pct),
          toggle(tr('Espejo', 'Mirror'), c.mirror, (v) => c.mirror = v),
          choice<ClipMotion>(tr('Mover', 'Move'), c.motion, ClipMotion.values,
              (m) => switch (m) {
                    ClipMotion.none => tr('Quieto', 'Still'),
                    ClipMotion.sawtooth => tr('Avanzar (diente de sierra)', 'Run on (sawtooth)'),
                    ClipMotion.triangle => tr('Ida y vuelta', 'There and back'),
                    ClipMotion.sine => tr('Ola (ida y vuelta suave)', 'Wave (soft there and back)'),
                    ClipMotion.wiggle => tr('Temblor (wiggle)', 'Wiggle'),
                  },
              (v) => c.motion = v),
          if (c.motion != ClipMotion.none)
            slider(tr('Ritmo', 'Rate'), c.rate, 100, (v) => c.rate = v,
                min: 1, show: (v) => '${(v / 10).toStringAsFixed(1)}/s'),
        ];

    String secs(int ms) => '${seconds(ms)} s';

    if (c.kind == ClipKind.output) {
      return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 20), children: [
        Text(title, style: t.titleMedium),
        const SizedBox(height: 8),
        choice<int>(tr('Salida', 'Output'), c.fx.clamp(0, studioOutputs - 1),
            [for (var k = 0; k < studioOutputs; k++) k], (k) => '${tr('Relé', 'Relay')} ${k + 1}', (v) {
          c.fx = v;
          c.name = 'Relay ${v + 1}';
        }),
        slider(tr('Inicio', 'Start'), c.startMs ~/ 100, 6000, (v) => c.startMs = v * 100,
            show: (v) => '${seconds(v * 100)} s'),
        slider(tr('Duración', 'Length'), c.durMs ~/ 100, 1200, (v) => c.durMs = v * 100,
            min: 1, show: (v) => '${seconds(v * 100)} s'),
        const SizedBox(height: 8),
        Text(
            tr('El relé está ENCENDIDO mientras dura este bloque y APAGADO fuera de él. '
                    'El pin GPIO de cada relé se elige en WLED: Config > Usermods > PixelFox > relayPins. '
                    'Usa un módulo de relé con optoacoplador, nunca un motor directo al pin.',
                'The relay is ON while this block lasts and OFF outside it. '
                    'Pick the GPIO pin of each relay in WLED: Config > Usermods > PixelFox > relayPins. '
                    'Use a relay module with an optocoupler, never a motor straight on the pin.'),
            style: t.bodySmall),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: OutlinedButton.icon(
                  onPressed: onDuplicate, icon: const Icon(Icons.copy, size: 18), label: Text(tr('Duplicar', 'Duplicate')))),
          const SizedBox(width: 8),
          Expanded(
              child: OutlinedButton.icon(
                  onPressed: onDelete, icon: const Icon(Icons.delete_outline, size: 18), label: Text(tr('Borrar', 'Delete')))),
        ]),
      ]);
    }

    return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 20), children: [
      Text(title, style: t.titleMedium),
      Text('${tr('Pista', 'Track')}: ${project.tracks[c.track].name} · ${zoneLabel(project.tracks[c.track].zone)}',
          style: t.bodySmall),
      const SizedBox(height: 8),
      slider(tr('Inicio', 'Start'), c.startMs ~/ 100, 6000, (v) => c.startMs = v * 100,
          show: (v) => '${seconds(v * 100)} s'),
      slider(tr('Duración', 'Length'), c.durMs ~/ 100, 1200, (v) => c.durMs = v * 100,
          min: 2, show: (v) => '${seconds(v * 100)} s'),
      slider(tr('Aparecer', 'Fade in'), c.fadeInMs, 5000, (v) => c.fadeInMs = (v / 100).round() * 100,
          show: secs),
      slider(tr('Desaparecer', 'Fade out'), c.fadeOutMs, 5000, (v) => c.fadeOutMs = (v / 100).round() * 100,
          show: secs),
      slider(tr('Brillo', 'Brightness'), c.bright, 255, (v) => c.bright = v, show: pct),
      if (c.kind == ClipKind.effect) ...[
        const Divider(),
        slider(tr('Velocidad', 'Speed'), c.speed, 255, (v) => c.speed = v),
        slider(isSoundEffect(c.name) ? tr('Sensibilidad', 'Sensitivity') : tr('Cantidad', 'Amount'),
            c.amount, 255, (v) => c.amount = v),
        slider(tr('Tamaño', 'Size'), c.size, 255, (v) => c.size = v),
        slider(tr('Cambiar color', 'Colour shift'), c.hue, 255, (v) => c.hue = v),
        toggle(tr('Espejo', 'Mirror'), c.mirror, (v) => c.mirror = v),
        toggle(tr('Al revés', 'Reverse'), c.reverse, (v) => c.reverse = v),
        toggle(tr('Mis colores', 'My colours'), c.tint, (v) => c.tint = v,
            hint: tr('Pinta el efecto con los colores A y B', 'Paint the effect with colours A and B')),
        if (c.tint)
          Row(children: [
            colorButton('A', c.colorA, (v) => c.colorA = v),
            const SizedBox(width: 8),
            colorButton('B', c.colorB, (v) => c.colorB = v),
          ]),
      ],
      if (c.kind == ClipKind.color) ...[
        const Divider(),
        Row(children: [
          colorButton('A', c.colorA, (v) => c.colorA = v),
          if (c.tint) ...[const SizedBox(width: 8), colorButton('B', c.colorB, (v) => c.colorB = v)],
        ]),
        toggle(tr('Degradado A → B', 'Gradient A → B'), c.tint, (v) => c.tint = v,
            hint: tr('Elige la dirección abajo', 'Pick the direction below')),
        if (c.tint) ...direction(),
      ],
      if (c.kind == ClipKind.paint) ...[
        const Divider(),
        Text(
            tr('Pinta con el ratón directo sobre el letrero (arriba). Herramientas: barra sobre el letrero. '
                    'Los LEDs sin pintar dejan ver las pistas de abajo. '
                    'Solo se ven los LEDs de la zona de esta pista (Todo / Logo / Texto).',
                'Paint with the mouse right on the sign (above). Tools: bar over the sign. '
                    'LEDs not painted show the tracks below. '
                    'Only the LEDs of this track\'s zone show (Whole / Logo / Text).'),
            style: t.bodySmall),
        const SizedBox(height: 4),
        Text(
            '${tr('LEDs pintados', 'Painted LEDs')}: ${(c.paint ?? const <int>[]).where((v) => (v >> 24) & 255 != 0).length}',
            style: t.bodySmall),
        slider(tr('Cambiar color', 'Colour shift'), c.hue, 255, (v) => c.hue = v),
      ],
      if (c.kind == ClipKind.image) ...[
        const Divider(),
        toggle(tr('Imagen sobre el letrero', 'Picture over the sign'), c.overSign, (v) => c.overSign = v,
            hint: c.overSign
                ? tr('La imagen se ve encima del letrero y avanza de izquierda a derecha',
                    'The picture lies over the sign and scrolls left to right')
                : tr('Cada fila = un LED (orden de la cinta), cada columna = un momento',
                    'Each row = one LED (strip order), each column = a moment')),
        slider(tr('Velocidad', 'Speed'), c.speed, 255, (v) => c.speed = v,
            show: (v) => '${math.pow(2, (v - 128) / 64).toStringAsFixed(1)}x'),
        slider(tr('Repetir', 'Repeat'), c.repeat, 20, (v) => c.repeat = v, min: 1, show: (v) => '${v}x'),
        toggle(tr('Al revés', 'Reverse'), c.reverse, (v) => c.reverse = v),
        slider(tr('Cambiar color', 'Colour shift'), c.hue, 255, (v) => c.hue = v),
        toggle(tr('Mis colores', 'My colours'), c.tint, (v) => c.tint = v,
            hint: tr('Pinta la imagen con los colores A y B', 'Paint the picture with colours A and B')),
        if (c.tint)
          Row(children: [
            colorButton('A', c.colorA, (v) => c.colorA = v),
            const SizedBox(width: 8),
            colorButton('B', c.colorB, (v) => c.colorB = v),
          ]),
        if (!c.overSign) ...direction(),
      ],
      const Divider(),
      toggle(tr('Sumar luz (transparente)', 'Add light (see-through)'), c.add, (v) => c.add = v,
          hint: tr('Las partes negras dejan ver las pistas de abajo', 'Black parts show the tracks below')),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
            child: OutlinedButton.icon(
                onPressed: onDuplicate, icon: const Icon(Icons.copy, size: 18), label: Text(tr('Duplicar', 'Duplicate')))),
        const SizedBox(width: 8),
        Expanded(
            child: OutlinedButton.icon(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: Text(tr('Borrar', 'Delete')))),
      ]),
    ]);
  }
}
