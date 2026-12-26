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
Future<StudioImage?> showPictureImportDialog(
  BuildContext context,
  String id,
  String name,
  Uint8List file,
  SignMap? map,
) => showDialog<StudioImage>(context: context, builder: (_) => _ImportDialog(id, name, file, map));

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

  StudioImage? _make() {
    final p = _small, m = _motion;
    if (p == null) return null;
    if (m == null) {
      final file = _turns == 0 ? widget.file : _turnTimes(widget.file, _turns);
      return StudioImage.decode(widget.id, widget.name, file);
    }
    return pictureOverSign(widget.id, widget.name, p, widget.map!.leds, m, turns: _turns);
  }

  static Uint8List _turnTimes(Uint8List file, int n) {
    var f = file;
    for (var i = 0; i < n; i++) {
      f = turnPhoto(f);
    }
    return f;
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
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final m in PhotoMotion.values)
                      ChoiceChip(
                        label: Text(motionLabel(m)),
                        selected: _motion == m,
                        onSelected: (_) => setState(() => _motion = m),
                      ),
                  ],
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
              ChoiceChip(
                label: Text(tr('Como antes: cada fila = un LED', 'As before: each row = one LED')),
                selected: _motion == null,
                onSelected: (_) => setState(() => _motion = null),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => setState(() => _turns = (_turns + 1) % 4),
                icon: const Icon(Icons.rotate_90_degrees_cw_outlined, size: 18),
                label: Text('${tr('Girar 90°', 'Turn 90°')}${_turns == 0 ? '' : ' (${_turns * 90}°)'}'),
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
