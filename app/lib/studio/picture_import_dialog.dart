import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../gallery/my_show_screen.dart' show motionLabel;
import '../gallery/dot_preview.dart';
import 'studio_common.dart';

/// How a picture file becomes a Studio picture (Mamfred 26.12): over the
/// sign like "Mi imagen" on the phone (still and whole, or moving), turned
/// if needed, or the old way (each row = one LED, each column = a moment).
/// Returns the picture to keep, or null when cancelled.
Future<ImportedPicture?> showPictureImportDialog(
  BuildContext context,
  String id,
  String name,
  Uint8List file,
  SignMap? map,
) => showDialog<ImportedPicture>(context: context, builder: (_) => _ImportDialog(id, name, file, map));

/// How a picture file is used: over the sign with [motion] (null = the old
/// way, rows = LEDs), turned [turns] times 90°.
class PictureMode {
  final PhotoMotion? motion;
  final int turns;
  const PictureMode(this.motion, this.turns);

  Map<String, dynamic> toJson() => {'motion': motion?.name, 'turns': turns};

  factory PictureMode.fromJson(Map<String, dynamic> j) => PictureMode(
    PhotoMotion.values.where((m) => m.name == j['motion']).firstOrNull,
    ((j['turns'] as num?)?.toInt() ?? 0) % 4,
  );
}

/// The picture made from a file, with the file and the mode, so the right
/// panel can change the mode later (Mamfred 28.12).
typedef ImportedPicture = ({StudioImage image, Uint8List file, PictureMode mode});

/// The Studio picture of [file] used as [mode] on the sign [map].
StudioImage? makePicture(String id, String name, Uint8List file, PictureMode mode, SignMap? map) {
  final m = mode.motion;
  final leds = map?.leds ?? const [];
  if (m == null || !leds.any((p) => p != null)) {
    var f = file;
    for (var i = 0; i < mode.turns; i++) {
      f = turnPhoto(f);
    }
    return StudioImage.decode(id, name, f);
  }
  final Uint8List small;
  try {
    small = shrinkPhoto(file);
  } on FormatException {
    return null;
  }
  return pictureOverSign(id, name, small, leds, m, turns: mode.turns);
}

/// "Cómo se usa la imagen" chips: still, the motions, the old way, turn.
class PictureModeChips extends StatelessWidget {
  final PictureMode mode;
  final bool overSign;
  final ValueChanged<PictureMode> onChanged;
  const PictureModeChips({super.key, required this.mode, required this.overSign, required this.onChanged});

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 4,
    children: [
      if (overSign)
        for (final m in PhotoMotion.values)
          ChoiceChip(
            label: Text(motionLabel(m)),
            selected: mode.motion == m,
            onSelected: (_) => onChanged(PictureMode(m, mode.turns)),
          ),
      ChoiceChip(
        label: Text(tr('Como antes: cada fila = un LED', 'As before: each row = one LED')),
        selected: mode.motion == null,
        onSelected: (_) => onChanged(PictureMode(null, mode.turns)),
      ),
      OutlinedButton.icon(
        onPressed: () => onChanged(PictureMode(mode.motion, (mode.turns + 1) % 4)),
        icon: const Icon(Icons.rotate_90_degrees_cw_outlined, size: 18),
        label: Text('${tr('Girar 90°', 'Turn 90°')}${mode.turns == 0 ? '' : ' (${mode.turns * 90}°)'}'),
      ),
    ],
  );
}

class _ImportDialog extends StatefulWidget {
  final String id, name;
  final Uint8List file;
  final SignMap? map;
  const _ImportDialog(this.id, this.name, this.file, this.map);

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  /// null = the old way, rows = LEDs.
  PhotoMotion? _motion = PhotoMotion.still;
  int _turns = 0;

  List<math.Point<double>> get _found => widget.map?.leds.whereType<math.Point<double>>().toList() ?? const [];

  /// The picture made small once, for the preview and the sign.
  Uint8List? _small;

  @override
  void initState() {
    super.initState();
    try {
      _small = shrinkPhoto(widget.file);
    } on FormatException {
      _small = null;
    }
    if (_found.isEmpty) _motion = null;
  }

  Uint8List? _preview() {
    final p = _small, m = _motion, map = widget.map;
    if (p == null || m == null || map == null || _found.isEmpty) return null;
    return pictureOverSignPreview(p, map.leds, m, turns: _turns);
  }

  ImportedPicture? _make() {
    final mode = PictureMode(_motion, _turns);
    final im = makePicture(widget.id, widget.name, widget.file, mode, widget.map);
    return im == null ? null : (image: im, file: widget.file, mode: mode);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final rgb = _preview();
    return AlertDialog(
      title: Text(tr('¿Cómo uso esta imagen?', 'How do I use this picture?')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_found.isNotEmpty) ...[
                Text(tr('Sobre el letrero', 'Over the sign'), style: t.titleSmall),
                PictureModeChips(
                  mode: PictureMode(_motion, _turns),
                  overSign: true,
                  onChanged: (m) => setState(() {
                    _motion = m.motion;
                    _turns = m.turns;
                  }),
                ),
                const SizedBox(height: 4),
                Text(
                  _motion == PhotoMotion.still
                      ? tr(
                          'Quieta: la imagen entera, ajustada al letrero.',
                          'Still: the whole picture, fitted to the sign.',
                        )
                      : tr(
                          'En movimiento la imagen llena todo el letrero.',
                          'Moving, the picture fills the whole sign.',
                        ),
                  style: t.bodySmall,
                ),
                const SizedBox(height: 8),
              ],
              if (_found.isEmpty)
                PictureModeChips(
                  mode: PictureMode(_motion, _turns),
                  overSign: false,
                  onChanged: (m) => setState(() {
                    _motion = m.motion;
                    _turns = m.turns;
                  }),
                ),
              if (rgb != null) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 180,
                  child: DotPreview(leds: widget.map!.leds, rgb: rgb),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar', 'Cancel'))),
        FilledButton(
          onPressed: _small == null ? null : () => Navigator.pop(context, _make()),
          child: Text(tr('Guardar en Mis imágenes', 'Save in My pictures')),
        ),
      ],
    );
  }
}
