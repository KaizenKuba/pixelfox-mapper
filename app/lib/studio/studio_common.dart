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
  const PaletteItem(this.kind, {this.fx = 0, this.name = '', this.imageId});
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
  };
  return es[n] ?? n;
}

bool isSoundEffect(String name) => name == 'PF Sound shapes' || name == 'PF Music heart';

String zoneLabel(Zone z) => switch (z) {
      Zone.all => tr('Todo el letrero', 'Whole sign'),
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
