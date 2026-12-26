import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';

/// Spanish / English text for the studio (kept next to the screens).
String tr(String es, String en) => S.lang.value == 'es' ? es : en;

/// Something from the side palette dropped on the timeline.
class PaletteItem {
  final ClipKind kind;
  final int fx;
  final String name;
  final String? imageId;

  /// Designer preset (kind design); null = a new empty design.
  final DesignPreset? preset;
  const PaletteItem(this.kind, {this.fx = 0, this.name = '', this.imageId, this.preset});
}

/// Short names in the palette ("PF Fire" -> "Fire"), Spanish where useful.
String effectLabel(String name) {
  final n = name.startsWith('PF ') ? name.substring(3) : name;
  if (S.lang.value != 'es') return n;
  const es = {
    'Auto show': 'Show automático',
    'Sweep': 'Barrido',
    'Fire': 'Fuego',
    'Shape chase': 'Persecución',
    'Ripples': 'Ondas',
    'Neon on': 'Neón',
    'Trace': 'Trazo',
    'Plasma': 'Plasma',
    'Radar': 'Radar',
    'Glitter': 'Brillos',
    'Heartbeat': 'Latido',
    'Shockwave': 'Onda expansiva',
    'Aurora': 'Aurora',
    'Typewriter': 'Máquina de escribir',
    'Logo & text': 'Logo y texto',
    'Sound shapes': 'Formas con sonido',
    'Logo wink': 'Guiño del logo',
    'Spell': 'Deletrear',
    'Rain': 'Lluvia',
    'Snow': 'Nieve',
    'Fireworks': 'Fuegos artificiales',
    'Lightning': 'Rayos',
    'Outline scan': 'Contorno',
    'Rainbow parts': 'Partes arcoíris',
    'Music heart': 'Corazón musical',
    'Glitch': 'Glitch',
    'Chile': 'Chile',
    'Neon classic': 'Neón clásico',
    'Neon breathe': 'Neón que respira',
    'Sound pulse': 'Pulso con la música',
    'Beat flash': 'Destellos al ritmo',
    'Sound meter': 'Medidor de volumen',
    'Beat ripples': 'Ondas al ritmo',
  };
  return es[n] ?? n;
}

/// Colours that stand for a clip on the timeline (null = draw its strip).
List<Color>? clipColors(StudioClip c) {
  switch (c.kind) {
    case ClipKind.color:
      return [Color(c.colorA), Color(c.tint ? c.colorB : c.colorA)];
    case ClipKind.output:
      return const [Color(0xFF6B4A00), Color(0xFFB07A00)];
    case ClipKind.design:
      final cols = c.design?.colors ?? const [0xFF808080];
      return [for (final v in (cols.length == 1 ? [cols[0], cols[0]] : cols)) Color(v)];
    case ClipKind.paint:
      // Up to 6 different painted colours, in strip order.
      final seen = <int>[];
      for (final v in c.paint ?? const <int>[]) {
        if ((v >> 24) & 255 == 0) continue;
        final rgb = v & 0xFFFFFF;
        if (!seen.contains(rgb)) seen.add(rgb);
        if (seen.length == 6) break;
      }
      if (seen.isEmpty) return const [Color(0xFF2A2420), Color(0xFF3A322C)];
      if (seen.length == 1) seen.add(seen.first);
      return [for (final v in seen) Color(0xFF000000 | v)];
    default:
      return null;
  }
}

/// Name of a designer clip: its preset's name, or "Diseño".
String designLabel(StudioClip c) {
  for (final d in designPresets) {
    if (d.id == c.name) return d.name(S.lang.value == 'es');
  }
  for (final d in myDesigns.value) {
    if (d.id == c.name) return d.es;
  }
  return tr('Diseño', 'Design');
}

/// The installer's own designs ("Mis efectos"), loaded by the studio.
final ValueNotifier<List<DesignPreset>> myDesigns = ValueNotifier(const []);

String transitionLabel(ClipTransition t) => switch (t) {
      ClipTransition.fade => tr('Fundido', 'Fade'),
      ClipTransition.wipe => tr('Barrido (dirección)', 'Wipe (direction)'),
      ClipTransition.centre => tr('Desde el centro', 'From the centre'),
      ClipTransition.dissolve => tr('Punto a punto', 'Dot by dot'),
    };

String waveLabel(DesignWave w) => switch (w) {
      DesignWave.solid => tr('Lleno', 'Solid'),
      DesignWave.saw => tr('Lanza (sube)', 'Spear (ramp up)'),
      DesignWave.sawDown => tr('Lanza (baja)', 'Spear (ramp down)'),
      DesignWave.triangle => tr('Triángulo', 'Triangle'),
      DesignWave.sine => tr('Ola suave', 'Soft wave'),
      DesignWave.pulse => tr('Barras', 'Bars'),
      DesignWave.comet => tr('Cometa', 'Comet'),
      DesignWave.sparkle => tr('Chispas', 'Sparkle'),
      DesignWave.twinkle => tr('Estrellas', 'Twinkle'),
      DesignWave.noise => tr('Nubes / fuego', 'Clouds / fire'),
      DesignWave.strobe => tr('Estroboscopio', 'Strobe'),
    };

String zoneLabel(Zone z) => switch (z) {
      Zone.all => tr('Todos los LED', 'All LEDs'),
      Zone.logo => tr('Logo', 'Logo'),
      Zone.text => tr('Texto', 'Text'),
    };

String seconds(int ms) => (ms / 1000).toStringAsFixed(ms % 1000 == 0 ? 0 : 1);

String clock(int ms) {
  final s = ms ~/ 1000;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}.${(ms % 1000 ~/ 100)}';
}

/// Simple colour picker: swatches + hue / saturation / brightness.
Future<int?> pickColor(BuildContext context, int initial) {
  var hsv = HSVColor.fromColor(Color(initial));
  const swatches = [
    0xFFFF0000, 0xFFFF5A00, 0xFFFFA000, 0xFFFFE000, 0xFF80FF00, 0xFF00FF00,
    0xFF00FF90, 0xFF00FFFF, 0xFF0090FF, 0xFF0000FF, 0xFF8000FF, 0xFFFF00FF,
    0xFFFF0080, 0xFFFFFFFF, 0xFFFFC080, 0xFF808080,
  ];
  return showDialog<int>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(tr('Color', 'Colour')),
        content: SizedBox(
          width: 320,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final s in swatches)
                InkWell(
                  onTap: () => set(() => hsv = HSVColor.fromColor(Color(s))),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                        color: Color(s),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.white24)),
                  ),
                ),
            ]),
            const SizedBox(height: 12),
            Container(height: 40, decoration: BoxDecoration(color: hsv.toColor(), borderRadius: BorderRadius.circular(8))),
            Row(children: [
              SizedBox(width: 70, child: Text(tr('Tono', 'Hue'))),
              Expanded(
                  child: Slider(
                      value: hsv.hue, max: 360, onChanged: (v) => set(() => hsv = hsv.withHue(v)))),
            ]),
            Row(children: [
              SizedBox(width: 70, child: Text(tr('Intensidad', 'Saturation'))),
              Expanded(
                  child: Slider(
                      value: hsv.saturation, onChanged: (v) => set(() => hsv = hsv.withSaturation(v)))),
            ]),
            Row(children: [
              SizedBox(width: 70, child: Text(tr('Brillo', 'Brightness'))),
              Expanded(
                  child:
                      Slider(value: hsv.value, onChanged: (v) => set(() => hsv = hsv.withValue(v)))),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(S.of('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, hsv.toColor().toARGB32()), child: const Text('OK')),
        ],
      ),
    ),
  );
}
