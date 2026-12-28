import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:pixelfox_core/pixelfox_core.dart';

import 'picture_import_dialog.dart';
import 'studio_common.dart';

/// Settings of the selected clip.
/// Height of one slider or switch line in the panel.
const _rowHeight = 32.0;

/// Latest start of a block, and how far past the other blocks it can go.
const _startLimitMs = 600000, _startRoomMs = 30000;

class ClipPanel extends StatelessWidget {
  final StudioProject project;
  final StudioClip clip;

  /// While a slider moves (no undo step yet).
  final VoidCallback onChanged;

  /// When a change is finished (one undo step).
  final VoidCallback onCommit;
  final VoidCallback onDelete;
  final VoidCallback onDuplicate;

  /// "Save as my effect" (designer clips).
  final VoidCallback? onSaveDesign;

  /// "Probar en el letrero": plays this effect on the sign with its real
  /// microphone; null when no sign is connected or the clip can't.
  final VoidCallback? onTryOnSign;

  /// True while this clip plays on the sign.
  final bool tryingOnSign;

  /// The board's microphone while trying ("Micrófono: 23 %"), or null.
  final String? boardMic;

  /// How the picture file of an image block is used (null: no file kept,
  /// e.g. a recording), and its change.
  final PictureMode? pictureMode;
  final bool pictureOverSign;
  final ValueChanged<PictureMode>? onPictureMode;

  const ClipPanel({
    super.key,
    required this.project,
    required this.clip,
    required this.onChanged,
    required this.onCommit,
    required this.onDelete,
    required this.onDuplicate,
    this.onSaveDesign,
    this.onTryOnSign,
    this.tryingOnSign = false,
    this.boardMic,
    this.pictureMode,
    this.pictureOverSign = false,
    this.onPictureMode,
  });

  @override
  Widget build(BuildContext context) {
    final c = clip;
    final t = Theme.of(context).textTheme;
    // "Inicio" reaches a little past the end of the other blocks, not ten
    // minutes away: a far start made a huge timeline and froze the PC
    // (Mamfred 26.12). Steps of 0.1 s.
    final othersEnd = project.clips.where((x) => !identical(x, c)).fold(0, (m, x) => math.max(m, x.endMs));
    final startMax = math.max(c.startMs, math.min(_startLimitMs, othersEnd + _startRoomMs)) ~/ 100;
    final title = switch (c.kind) {
      ClipKind.effect => effectLabel(c.name),
      ClipKind.image => project.image(c.imageId)?.name ?? tr('Imagen', 'Picture'),
      ClipKind.color => tr('Color fijo', 'Plain colour'),
      ClipKind.paint => tr('Pintura a mano', 'Hand painting'),
      ClipKind.output => '${tr('Relé', 'Relay')} ${c.fx + 1}',
      ClipKind.design => designLabel(c),
    };

    Widget slider(String label, int value, int max, void Function(int) set, {String Function(int)? show, int min = 0}) {
      return SizedBox(
        height: _rowHeight,
        child: Row(
          children: [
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
              child: Text(show?.call(value) ?? '$value', textAlign: TextAlign.right, style: t.bodySmall),
            ),
          ],
        ),
      );
    }

    // One line per switch; the explanation is behind the (i), so the panel
    // stays short.
    Widget toggle(String label, bool value, void Function(bool) set, {String? hint}) => SizedBox(
      height: _rowHeight,
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: t.bodyMedium, overflow: TextOverflow.ellipsis),
          ),
          if (hint != null)
            Tooltip(
              message: hint,
              child: Icon(Icons.info_outline, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          Transform.scale(
            scale: 0.75,
            child: Switch(
              value: value,
              onChanged: (v) {
                set(v);
                onCommit();
              },
            ),
          ),
        ],
      ),
    );

    // A part of the panel that folds away; it stays folded or open when
    // another block is picked.
    Widget section(String key, String name, List<Widget> children, {bool open = true}) => ExpansionTile(
      key: PageStorageKey<String>('pf-props-$key'),
      title: Text(name, style: t.titleSmall),
      initiallyExpanded: open,
      dense: true,
      visualDensity: VisualDensity.compact,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 4),
      shape: const Border(),
      collapsedShape: const Border(),
      children: children,
    );

    Widget colorButton(String label, int value, void Function(int) set) => Expanded(
      child: OutlinedButton.icon(
        icon: Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(color: Color(value), borderRadius: BorderRadius.circular(4)),
        ),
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

    Widget choice<T>(String label, T value, List<T> values, String Function(T) name, void Function(T) set) => Padding(
      padding: EdgeInsets.zero,
      child: Row(
        children: [
          SizedBox(width: 92, child: Text(label, style: t.bodySmall)),
          Expanded(
            child: DropdownButton<T>(
              isExpanded: true,
              isDense: true,
              value: value,
              items: [for (final v in values) DropdownMenuItem(value: v, child: Text(name(v)))],
              onChanged: (v) {
                if (v == null) return;
                set(v);
                onCommit();
              },
            ),
          ),
        ],
      ),
    );

    // "Direction" + moving position, like pro LED designers.
    List<Widget> direction() => [
      choice<ClipDirection>(
        tr('Dirección', 'Direction'),
        c.direction,
        ClipDirection.values,
        (d) => switch (d) {
          ClipDirection.auto =>
            c.kind == ClipKind.image
                ? tr('Orden de la cinta', 'Strip order')
                : tr('Izquierda → derecha', 'Left → right'),
          ClipDirection.sequential => tr('Secuencial (cinta)', 'Sequential (strip)'),
          ClipDirection.x => tr('Horizontal (X)', 'Horizontal (X)'),
          ClipDirection.y => tr('Vertical (Y)', 'Vertical (Y)'),
          ClipDirection.circular => tr('Circular (desde el centro)', 'Circular (from the centre)'),
          ClipDirection.angular => tr('Angular (como un reloj)', 'Angular (like a clock)'),
        },
        (v) => c.direction = v,
      ),
      if (c.direction == ClipDirection.x ||
          c.direction == ClipDirection.y ||
          (c.direction == ClipDirection.auto && c.kind == ClipKind.color))
        slider(
          tr('Ángulo', 'Angle'),
          c.amount,
          255,
          (v) => c.amount = v,
          show: (v) => '${((v - 128) * 360 / 256).round()}°',
        ),
      slider(
        tr('Tamaño', 'Size'),
        c.size,
        255,
        (v) => c.size = v,
        show: (v) => '${math.pow(2, (v - 128) / 64).toStringAsFixed(1)}x',
      ),
      slider(tr('Posición', 'Position'), c.position, 255, (v) => c.position = v, show: pct),
      toggle(tr('Espejo', 'Mirror'), c.mirror, (v) => c.mirror = v),
      choice<ClipMotion>(
        tr('Mover', 'Move'),
        c.motion,
        ClipMotion.values,
        (m) => switch (m) {
          ClipMotion.none => tr('Quieto', 'Still'),
          ClipMotion.sawtooth => tr('Avanzar (diente de sierra)', 'Run on (sawtooth)'),
          ClipMotion.triangle => tr('Ida y vuelta', 'There and back'),
          ClipMotion.sine => tr('Ola (ida y vuelta suave)', 'Wave (soft there and back)'),
          ClipMotion.wiggle => tr('Temblor (wiggle)', 'Wiggle'),
        },
        (v) => c.motion = v,
      ),
      if (c.motion != ClipMotion.none)
        slider(
          tr('Ritmo', 'Rate'),
          c.rate,
          100,
          (v) => c.rate = v,
          min: 1,
          show: (v) => '${(v / 10).toStringAsFixed(1)}/s',
        ),
    ];

    String secs(int ms) => '${seconds(ms)} s';

    if (c.kind == ClipKind.output) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 20),
        children: [
          Text(title, style: t.titleMedium),
          const SizedBox(height: 8),
          choice<int>(
            tr('Salida', 'Output'),
            c.fx.clamp(0, studioOutputs - 1),
            [for (var k = 0; k < studioOutputs; k++) k],
            (k) => '${tr('Relé', 'Relay')} ${k + 1}',
            (v) {
              c.fx = v;
              c.name = 'Relay ${v + 1}';
            },
          ),
          slider(
            tr('Inicio', 'Start'),
            c.startMs ~/ 100,
            startMax,
            (v) => c.startMs = v * 100,
            show: (v) => '${seconds(v * 100)} s',
          ),
          slider(
            tr('Duración', 'Length'),
            c.durMs ~/ 100,
            1200,
            (v) => c.durMs = v * 100,
            min: 1,
            show: (v) => '${seconds(v * 100)} s',
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'El relé está ENCENDIDO mientras dura este bloque y APAGADO fuera de él. '
                  'Va en su propia pista, así que puede encenderse en cualquier momento, '
                  'también en medio de un efecto (humo, neblina, luces...). '
                  'El pin GPIO de cada relé se elige en WLED: Config > Usermods > PixelFox > relayPins. '
                  'Usa un módulo de relé con optoacoplador, nunca un motor directo al pin.',
              'The relay is ON while this block lasts and OFF outside it. '
                  'It sits on its own track, so it can switch at any moment, '
                  'also in the middle of an effect (smoke, fog, lights...). '
                  'Pick the GPIO pin of each relay in WLED: Config > Usermods > PixelFox > relayPins. '
                  'Use a relay module with an optocoupler, never a motor straight on the pin.',
            ),
            style: t.bodySmall,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onDuplicate,
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(tr('Duplicar', 'Duplicate')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text(tr('Borrar', 'Delete')),
                ),
              ),
            ],
          ),
        ],
      );
    }

    final header = Row(
      children: [
        Expanded(
          child: Text(title, style: t.titleMedium, overflow: TextOverflow.ellipsis),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: tr('Duplicar', 'Duplicate'),
          onPressed: onDuplicate,
          icon: const Icon(Icons.copy, size: 18),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: tr('Borrar', 'Delete'),
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline, size: 18),
        ),
      ],
    );

    final List<Widget> main = switch (c.kind) {
      ClipKind.design => [
        if (c.design != null) ..._designer(context, c, c.design!, slider, toggle, choice),
        ...direction(),
        if (onSaveDesign != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: FilledButton.tonalIcon(
              onPressed: onSaveDesign,
              icon: const Icon(Icons.bookmark_add_outlined, size: 18),
              label: Text(tr('Guardar como mi efecto', 'Save as my effect')),
            ),
          ),
      ],
      ClipKind.effect => [
        if (onTryOnSign != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Tooltip(
              message: tr(
                'El letrero toca este efecto con su micrófono de verdad. Mueve los controles y lo ves al instante. '
                    'Al terminar, el letrero vuelve a tu show.',
                'The sign plays this effect with its real microphone. Move the controls and see it at once. '
                    'When you stop, the sign goes back to your show.',
              ),
              child: tryingOnSign
                  ? FilledButton.icon(
                      onPressed: onTryOnSign,
                      icon: const Icon(Icons.stop, size: 18),
                      label: Text(tr('Dejar de probar', 'Stop trying')),
                    )
                  : FilledButton.tonalIcon(
                      onPressed: onTryOnSign,
                      icon: const Icon(Icons.mic, size: 18),
                      label: Text(tr('Probar en el letrero', 'Try on the sign')),
                    ),
            ),
          ),
        if (tryingOnSign && boardMic != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('🎤 $boardMic', style: Theme.of(context).textTheme.bodySmall),
          ),
        if (!tryingOnSign && isSoundEffect(c.name))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              tr(
                'En la vista del PC y en «En vivo» el sonido es de ejemplo: el PC no escucha. '
                    'Para el micrófono real usa «Probar en el letrero».',
                'In the PC preview and in "Live" the sound is an example: the PC does not listen. '
                    'For the real microphone use "Try on the sign".',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        slider(tr('Velocidad', 'Speed'), c.speed, 255, (v) => c.speed = v),
        slider(
          isSoundEffect(c.name) ? tr('Sensibilidad', 'Sensitivity') : tr('Cantidad', 'Amount'),
          c.amount,
          255,
          (v) => c.amount = v,
        ),
        slider(tr('Tamaño', 'Size'), c.size, 255, (v) => c.size = v),
        slider(tr('Cambiar color', 'Colour shift'), c.hue, 255, (v) => c.hue = v),
        toggle(tr('Espejo', 'Mirror'), c.mirror, (v) => c.mirror = v),
        toggle(tr('Al revés', 'Reverse'), c.reverse, (v) => c.reverse = v),
        toggle(
          tr('Mis colores', 'My colours'),
          c.tint,
          (v) => c.tint = v,
          hint: tr('Pinta el efecto con los colores A y B', 'Paint the effect with colours A and B'),
        ),
        if (c.tint)
          Row(
            children: [
              colorButton('A', c.colorA, (v) => c.colorA = v),
              const SizedBox(width: 8),
              colorButton('B', c.colorB, (v) => c.colorB = v),
            ],
          ),
      ],
      ClipKind.color => [
        Row(
          children: [
            colorButton('A', c.colorA, (v) => c.colorA = v),
            if (c.tint) ...[const SizedBox(width: 8), colorButton('B', c.colorB, (v) => c.colorB = v)],
          ],
        ),
        toggle(
          tr('Degradado A → B', 'Gradient A → B'),
          c.tint,
          (v) => c.tint = v,
          hint: tr('Elige la dirección abajo', 'Pick the direction below'),
        ),
        if (c.tint) ...direction(),
      ],
      ClipKind.paint => [
        Text(
          tr(
            'Pinta con el ratón directo sobre el letrero (arriba). Herramientas: barra sobre el letrero. '
                'Los LEDs sin pintar dejan ver las pistas de abajo. '
                'Solo se ven los LEDs de la zona o el grupo de esta pista.',
            'Paint with the mouse right on the sign (above). Tools: bar over the sign. '
                'LEDs not painted show the tracks below. '
                'Only the LEDs of this track\'s zone or group show.',
          ),
          style: t.bodySmall,
        ),
        const SizedBox(height: 4),
        Text(
          '${tr('LEDs pintados', 'Painted LEDs')}: ${(c.paint ?? const <int>[]).where((v) => (v >> 24) & 255 != 0).length}',
          style: t.bodySmall,
        ),
        slider(tr('Cambiar color', 'Colour shift'), c.hue, 255, (v) => c.hue = v),
      ],
      ClipKind.image => [
        if (pictureMode != null && onPictureMode != null) ...[
          Text(tr('Cómo se usa la imagen', 'How the picture is used'), style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          PictureModeChips(mode: pictureMode!, overSign: pictureOverSign, onChanged: onPictureMode!),
          const SizedBox(height: 8),
        ],
        if (pictureMode == null)
          toggle(
            tr('Imagen sobre el letrero', 'Picture over the sign'),
            c.overSign,
            (v) => c.overSign = v,
            hint: c.overSign
                ? tr(
                    'La imagen se ve encima del letrero y avanza de izquierda a derecha',
                    'The picture lies over the sign and scrolls left to right',
                  )
                : tr(
                    'Cada fila = un LED (orden de la cinta), cada columna = un momento',
                    'Each row = one LED (strip order), each column = a moment',
                  ),
          ),
        slider(
          tr('Velocidad', 'Speed'),
          c.speed,
          255,
          (v) => c.speed = v,
          show: (v) => '${math.pow(2, (v - 128) / 64).toStringAsFixed(1)}x',
        ),
        slider(tr('Repetir', 'Repeat'), c.repeat, 20, (v) => c.repeat = v, min: 1, show: (v) => '${v}x'),
        toggle(tr('Al revés', 'Reverse'), c.reverse, (v) => c.reverse = v),
        slider(tr('Cambiar color', 'Colour shift'), c.hue, 255, (v) => c.hue = v),
        toggle(
          tr('Mis colores', 'My colours'),
          c.tint,
          (v) => c.tint = v,
          hint: tr('Pinta la imagen con los colores A y B', 'Paint the picture with colours A and B'),
        ),
        if (c.tint)
          Row(
            children: [
              colorButton('A', c.colorA, (v) => c.colorA = v),
              const SizedBox(width: 8),
              colorButton('B', c.colorB, (v) => c.colorB = v),
            ],
          ),
        if (!c.overSign) ...direction(),
      ],
      ClipKind.output => const [],
    };
    final mainName = switch (c.kind) {
      ClipKind.effect => tr('Efecto', 'Effect'),
      ClipKind.image => tr('Imagen', 'Picture'),
      ClipKind.color => tr('Color', 'Colour'),
      ClipKind.paint => tr('Pintura', 'Painting'),
      ClipKind.design => tr('Diseño', 'Design'),
      ClipKind.output => '',
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
      children: [
        header,
        Text(
          '${tr('Pista', 'Track')}: ${project.tracks[c.track].name} · '
          '${project.group(project.tracks[c.track].group)?.name ?? zoneLabel(project.tracks[c.track].zone)}',
          style: t.bodySmall,
        ),
        section('main', mainName, main),
        section('light', tr('Brillo y sonido', 'Brightness and sound'), [
          slider(tr('Brillo', 'Brightness'), c.bright, 255, (v) => c.bright = v, show: pct),
          toggle(
            tr('🎤 Reacciona al sonido', '🎤 Reacts to sound'),
            c.sound,
            (v) => c.sound = v,
            hint: tr(
              'Se apaga en silencio y se enciende con la música (micrófono del letrero). '
                  'En la vista previa usa «Simular música».',
              'Dark in silence, lights up with the music (the sign\'s microphone). '
                  'In the preview use "Simulate music".',
            ),
          ),
          toggle(
            tr('Sumar luz (transparente)', 'Add light (see-through)'),
            c.add,
            (v) => c.add = v,
            hint: tr('Las partes negras dejan ver las pistas de abajo', 'Black parts show the tracks below'),
          ),
        ]),
        section('time', tr('Tiempo, entrada y salida', 'Time, in and out'), [
          slider(
            tr('Inicio', 'Start'),
            c.startMs ~/ 100,
            startMax,
            (v) => c.startMs = v * 100,
            show: (v) => '${seconds(v * 100)} s',
          ),
          slider(
            tr('Duración', 'Length'),
            c.durMs ~/ 100,
            1200,
            (v) => c.durMs = v * 100,
            min: 2,
            show: (v) => '${seconds(v * 100)} s',
          ),
          slider(tr('Aparecer', 'Fade in'), c.fadeInMs, 5000, (v) => c.fadeInMs = (v / 100).round() * 100, show: secs),
          slider(
            tr('Desaparecer', 'Fade out'),
            c.fadeOutMs,
            5000,
            (v) => c.fadeOutMs = (v / 100).round() * 100,
            show: secs,
          ),
          choice<ClipTransition>(
            tr('Entrada', 'Comes in'),
            c.transIn,
            ClipTransition.values,
            transitionLabel,
            (v) => c.transIn = v,
          ),
          choice<ClipTransition>(
            tr('Salida', 'Goes out'),
            c.transOut,
            ClipTransition.values,
            transitionLabel,
            (v) => c.transOut = v,
          ),
        ], open: false),
      ],
    );
  }

  /// The designer: colours, how they change, the wave and its rhythm.
  List<Widget> _designer(
    BuildContext context,
    StudioClip c,
    DesignParams d,
    Widget Function(String, int, int, void Function(int), {String Function(int)? show, int min}) slider,
    Widget Function(String, bool, void Function(bool), {String? hint}) toggle,
    Widget Function<T>(String, T, List<T>, String Function(T), void Function(T)) choice,
  ) {
    final t = Theme.of(context).textTheme;
    String pct(int v) => '${(v * 100 / 255).round()}%';
    final flashy = const {DesignWave.sparkle, DesignWave.twinkle, DesignWave.noise, DesignWave.strobe}.contains(d.wave);
    final hasWidth = const {
      DesignWave.pulse,
      DesignWave.comet,
      DesignWave.sparkle,
      DesignWave.twinkle,
      DesignWave.noise,
      DesignWave.strobe,
    }.contains(d.wave);
    return [
      const Divider(),
      Text(tr('Colores', 'Colours'), style: t.titleSmall),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (var k = 0; k < d.colors.length; k++)
            Tooltip(
              message: tr('Clic: cambiar · clic derecho: quitar', 'Click: change · right click: remove'),
              child: GestureDetector(
                onSecondaryTap: d.colors.length > 1
                    ? () {
                        d.colors.removeAt(k);
                        onCommit();
                      }
                    : null,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () async {
                    final v = await pickColor(context, d.colors[k]);
                    if (v != null) {
                      d.colors[k] = v;
                      onCommit();
                    }
                  },
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Color(d.colors[k]),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.black26),
                    ),
                  ),
                ),
              ),
            ),
          if (d.colors.length < 8)
            IconButton(
              tooltip: tr('Añadir color', 'Add colour'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.add_circle_outline),
              onPressed: () {
                d.colors.add(d.colors.last);
                onCommit();
              },
            ),
          if (d.colors.length > 1)
            IconButton(
              tooltip: tr('Quitar el último', 'Remove the last'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () {
                d.colors.removeLast();
                onCommit();
              },
            ),
        ],
      ),
      choice<DesignColorMode>(
        tr('Los colores', 'Colours'),
        d.colorMode,
        DesignColorMode.values,
        (m) => switch (m) {
          DesignColorMode.location => tr('Varían sobre el letrero', 'Vary over the sign'),
          DesignColorMode.time => tr('Cambian con el tiempo', 'Change over time'),
          DesignColorMode.wave => tr('Uno por cada onda', 'One per wave'),
          DesignColorMode.random => tr('Al azar', 'At random'),
        },
        (v) => d.colorMode = v,
      ),
      toggle(
        tr('Cortes duros', 'Hard steps'),
        d.hard,
        (v) => d.hard = v,
        hint: tr('Sin mezclar los colores entre sí', 'No blending between the colours'),
      ),
      slider(
        tr('Cambio de color', 'Colour change'),
        d.colorSpeed,
        255,
        (v) => d.colorSpeed = v,
        show: (v) => v == 0 ? tr('quieto', 'still') : '${(v * 2 / 255).toStringAsFixed(2)}/s',
      ),
      toggle(
        tr('Fondo de color', 'Coloured background'),
        d.background != null,
        (v) => d.background = v ? 0xFF101020 : null,
        hint: tr('En vez de negro entre las ondas', 'Instead of black between the waves'),
      ),
      if (d.background != null)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(color: Color(d.background!), borderRadius: BorderRadius.circular(4)),
            ),
            label: Text(tr('Color de fondo', 'Background colour')),
            onPressed: () async {
              final v = await pickColor(context, d.background!);
              if (v != null) {
                d.background = v;
                onCommit();
              }
            },
          ),
        ),
      const Divider(),
      Text(tr('Forma de onda', 'Waveform'), style: t.titleSmall),
      choice<DesignWave>(tr('Forma', 'Shape'), d.wave, DesignWave.values, waveLabel, (v) => d.wave = v),
      if (d.wave != DesignWave.strobe)
        slider(
          tr('Repetir', 'Repeat'),
          d.repeat,
          255,
          (v) => d.repeat = v,
          min: 1,
          show: (v) => '${(v / 10).toStringAsFixed(1)}x',
        ),
      if (hasWidth)
        slider(
          switch (d.wave) {
            DesignWave.comet => tr('Cola', 'Tail'),
            DesignWave.sparkle || DesignWave.twinkle => tr('Cuántos', 'How many'),
            DesignWave.noise => tr('Contraste', 'Contrast'),
            DesignWave.strobe => tr('Encendido', 'On time'),
            _ => tr('Ancho', 'Width'),
          },
          d.width,
          255,
          (v) => d.width = v,
          show: pct,
        ),
      if (!flashy && d.wave != DesignWave.solid)
        slider(tr('Espacio', 'Spacing'), d.spacing, 255, (v) => d.spacing = v, show: pct),
      if (!flashy) slider(tr('Azar', 'Randomness'), d.random, 255, (v) => d.random = v, show: pct),
      if (flashy) slider(tr('Rapidez', 'Quickness'), d.flash, 255, (v) => d.flash = v, show: pct),
      slider(tr('Respirar', 'Breathe'), d.breathe, 255, (v) => d.breathe = v, show: pct),
      if (d.breathe > 0)
        slider(
          tr('Ritmo respirar', 'Breathe rate'),
          d.breatheRate,
          100,
          (v) => d.breatheRate = v,
          min: 1,
          show: (v) => '${(v / 10).toStringAsFixed(1)}/s',
        ),
      slider(
        tr('Velocidad', 'Speed'),
        c.speed,
        255,
        (v) => c.speed = v,
        show: (v) => '${math.pow(2, (v - 128) / 64).toStringAsFixed(1)}x',
      ),
      slider(tr('Cambiar tono', 'Hue shift'), c.hue, 255, (v) => c.hue = v),
      toggle(tr('Al revés', 'Reverse'), c.reverse, (v) => c.reverse = v),
      const Divider(),
      Text(tr('Dirección y movimiento', 'Direction and movement'), style: t.titleSmall),
    ];
  }
}
