import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../scan/rig.dart';
import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../wled/wled_client.dart';
import 'result_screen.dart';

/// Scan by parts, for big signs (letters of a metre or more) that do not
/// fit in one photo:
///   1. the installer lists the parts in strip order (name + LEDs),
///   2. scans each part close up (the phone near the letter),
///   3. steps back and takes one photo of the whole sign: every part
///      lights up alone for a moment, so the app sees where it is,
///   4. the app puts the parts together (with a hand correction if needed)
///      and sends one map + the parts as LED groups.
class PartsScanScreen extends StatefulWidget {
  final int ledCount;
  final ScanRig rig;
  final CameraController? camera;
  final WledClient? wled;

  /// Groups from a hardware plan (name + LED count, in strip order).
  final List<({String name, int count})>? planGroups;

  const PartsScanScreen(
      {super.key, required this.ledCount, required this.rig, this.camera, this.wled, this.planGroups});

  @override
  State<PartsScanScreen> createState() => _PartsScanScreenState();
}

enum _Step { setup, part, overview, combine }

class _PartsScanScreenState extends State<PartsScanScreen> with LangAware {
  final List<TextEditingController> _names = [];
  final List<TextEditingController> _counts = [];
  _Step _step = _Step.setup;
  List<ScanPart> _parts = [];
  final List<ScanResult?> _results = [];
  int _k = 0;
  bool _busy = false;
  String _status = '';
  int _done = 0, _total = 1;

  // Overview.
  GrayImage? _ovFull;
  ui.Image? _ovImage;
  List<math.Rectangle<double>?> _boxes = [];
  List<PartAdjust> _adjust = [];
  int _selPart = 0;

  @override
  void initState() {
    super.initState();
    if (widget.camera != null) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    final fromPlan = widget.planGroups;
    if (fromPlan != null && fromPlan.isNotEmpty) {
      for (final g in fromPlan) {
        _addPart(g.name, g.count);
      }
    } else {
      // Start with two parts sharing the LEDs; the installer changes them.
      _setGroupCount(2);
    }
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([]);
    for (final c in [..._names, ..._counts]) {
      c.dispose();
    }
    super.dispose();
  }

  void _addPart(String name, int count) {
    _names.add(TextEditingController(text: name));
    _counts.add(TextEditingController(text: '$count'));
  }

  /// Makes the list [n] groups long: keeps what is typed in the first
  /// ones and shares the LEDs not yet given out among the new ones.
  void _setGroupCount(int n) {
    n = n.clamp(1, 64);
    while (_names.length > n) {
      _removeGroup(_names.length - 1);
    }
    final add = n - _names.length;
    if (add > 0) {
      final left = math.max(0, widget.ledCount - _sum);
      for (var i = 0; i < add; i++) {
        final share = left ~/ add + (i < left % add ? 1 : 0);
        _addPart('${tr('Grupo', 'Group')} ${_names.length + 1}', share);
      }
    }
  }

  /// Removes group [i]; its LEDs go to the group before it (or after), so
  /// the total stays right.
  void _removeGroup(int i) {
    final moved = int.tryParse(_counts[i].text.trim()) ?? 0;
    _names.removeAt(i).dispose();
    _counts.removeAt(i).dispose();
    if (_counts.isEmpty) return;
    final to = _counts[math.max(0, i - 1)];
    to.text = '${(int.tryParse(to.text.trim()) ?? 0) + moved}';
  }

  /// Same number of LEDs in every group (the last ones get the rest).
  void _shareEqually() {
    final n = _counts.length;
    for (var i = 0; i < n; i++) {
      _counts[i].text = '${widget.ledCount ~/ n + (i < widget.ledCount % n ? 1 : 0)}';
    }
  }

  int get _sum => _counts.fold(0, (s, c) => s + (int.tryParse(c.text.trim()) ?? 0));

  void _start() {
    _parts = ScanPart.fromCounts(
        [for (final c in _names) c.text], [for (final c in _counts) int.tryParse(c.text.trim()) ?? 0]);
    _results
      ..clear()
      ..addAll(List<ScanResult?>.filled(_parts.length, null));
    setState(() {
      _k = 0;
      _step = _Step.part;
      _status = '';
    });
  }

  Future<void> _scanPart() async {
    final part = _parts[_k];
    final plan = ScanPlan.part(widget.ledCount, part.first, part.count);
    setState(() {
      _busy = true;
      _done = 0;
      _total = plan.photoCount;
      _status = S.of('locking');
    });
    final photos = <GrayImage>[];
    try {
      await widget.rig.prepare();
      for (var i = 0; i < plan.frames.length; i++) {
        setState(() => _status = '${S.of('photo')} ${i + 1} ${S.of('of')} ${plan.photoCount}');
        photos.add(await widget.rig.shoot(plan, plan.frames[i], i));
        if (mounted) setState(() => _done = i + 1);
      }
      await widget.rig.finish();
      setState(() => _status = S.of('decoding'));
      final r = await compute(_decode, (part.count, photos));
      _results[_k] = r;
      setState(() => _status = tr('${r.found.length} de ${part.count} LEDs encontrados.',
          '${r.found.length} of ${part.count} LEDs found.'));
    } catch (e) {
      await widget.rig.finish();
      setState(() => _status = '${S.of('error')}: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static ScanResult _decode((int, List<GrayImage>) a) => ScanDecoder(ScanPlan(a.$1)).decode(a.$2);

  /// Scanning one group again from the join screen.
  bool _redoOne = false;

  void _rescan(int k) {
    setState(() {
      _k = k;
      _redoOne = true;
      _status = '';
      _step = _Step.part;
    });
  }

  void _nextPart() {
    setState(() {
      _status = '';
      if (_redoOne) {
        _redoOne = false;
        _step = _boxes.isEmpty ? _Step.overview : _Step.combine;
      } else if (_k + 1 < _parts.length) {
        _k++;
      } else {
        _step = _Step.overview;
      }
    });
  }

  Future<void> _shootOverview() async {
    final ov = OverviewPlan(widget.ledCount, _parts);
    setState(() {
      _busy = true;
      _done = 0;
      _total = ov.photoCount;
      _status = S.of('locking');
    });
    try {
      await widget.rig.prepare();
      final photos = <GrayImage>[];
      for (var s = 0; s < ov.photoCount; s++) {
        setState(() => _status = '${S.of('photo')} ${s + 1} ${S.of('of')} ${ov.photoCount}');
        photos.add(await widget.rig.shootPattern(ov.rgb(s), ov.mask(s), 100 + s));
        if (mounted) setState(() => _done = s + 1);
      }
      await widget.rig.finish();
      final boxes = [for (var k = 0; k < _parts.length; k++) litBox(photos[0], photos[2 + k])];
      final lost = [for (var k = 0; k < _parts.length; k++) if (boxes[k] == null) _parts[k].name];
      if (lost.isNotEmpty) {
        setState(() => _status = tr('No se vio: ${lost.join(', ')}. Aléjate un poco más o apaga la luz y repite.',
            'Not seen: ${lost.join(', ')}. Step back a bit or dim the room and repeat.'));
        return;
      }
      final full = widget.rig.backgroundFor(101) ?? photos[1];
      _ovFull = full;
      _ovImage = await _toUiImage(full);
      setState(() {
        _boxes = boxes;
        _adjust = [for (final _ in _parts) PartAdjust()];
        _selPart = 0;
        _step = _Step.combine;
        _status = '';
      });
    } catch (e) {
      await widget.rig.finish();
      setState(() => _status = '${S.of('error')}: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  ScanResult get _merged => mergeParts(
        stripLength: widget.ledCount,
        parts: _parts,
        results: _results,
        boxes: _boxes,
        width: _ovFull!.width,
        height: _ovFull!.height,
        adjust: _adjust,
      );

  Future<void> _finish() async {
    await Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => ResultScreen(result: _merged, fullPhoto: _ovFull!, wled: widget.wled, parts: _parts),
    ));
  }

  static Future<ui.Image> _toUiImage(GrayImage g) async {
    final rgba = Uint8List(g.width * g.height * 4);
    for (var i = 0; i < g.data.length; i++) {
      final v = g.data[i];
      rgba[i * 4] = v;
      rgba[i * 4 + 1] = v;
      rgba[i * 4 + 2] = v;
      rgba[i * 4 + 3] = 255;
    }
    final buf = await ui.ImmutableBuffer.fromUint8List(rgba);
    final desc = ui.ImageDescriptor.raw(buf, width: g.width, height: g.height, pixelFormat: ui.PixelFormat.rgba8888);
    final codec = await desc.instantiateCodec();
    return (await codec.getNextFrame()).image;
  }

  // ------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Escanear por grupos', 'Scan by groups'))),
      body: switch (_step) {
        _Step.setup => _setup(),
        _Step.part => _camera(
            tr('Grupo ${_k + 1} de ${_parts.length}: «${_parts[_k].name}» (LEDs ${_parts[_k].first}–${_parts[_k].last})',
                'Group ${_k + 1} of ${_parts.length}: "${_parts[_k].name}" (LEDs ${_parts[_k].first}–${_parts[_k].last})'),
            tr('Acércate hasta que este grupo llene la pantalla. Solo se encienden sus LEDs.',
                'Move close until this group fills the screen. Only its LEDs light up.'),
            [
              FilledButton.icon(
                icon: const Icon(Icons.play_arrow),
                label: Text(_results[_k] == null ? tr('Escanear grupo', 'Scan group') : tr('Repetir', 'Repeat')),
                onPressed: _busy ? null : _scanPart,
              ),
              if (_results[_k] != null)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.arrow_forward),
                  label: Text(tr('Siguiente', 'Next')),
                  onPressed: _busy ? null : _nextPart,
                ),
            ]),
        _Step.overview => _camera(
            tr('Foto de conjunto', 'Overview photo'),
            tr('Aléjate hasta ver TODO el letrero en la pantalla (no hace falta ver cada LED). '
                    'Cada grupo se enciende solo un momento.',
                'Step back until the WHOLE sign is on the screen (no need to see each LED). '
                    'Each group lights up alone for a moment.'),
            [
              FilledButton.icon(
                icon: const Icon(Icons.photo_camera),
                label: Text(tr('Tomar foto de conjunto', 'Take overview photo')),
                onPressed: _busy ? null : _shootOverview,
              ),
            ]),
        _Step.combine => _combine(),
      },
    );
  }

  Widget _setup() {
    final t = Theme.of(context).textTheme;
    final sum = _sum;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(
          tr('Para letreros grandes que no caben en una foto: se escanea un grupo a la vez (por ejemplo el logo y '
                  'cada letra). Escribe los grupos en el orden de la cinta (el primero empieza en el LED 0). '
                  'Si un grupo sale mal, repites solo ese grupo. Cada grupo queda también como grupo en el Estudio.',
              'For big signs that do not fit in one photo: one group is scanned at a time (for example the logo and '
                  'each letter). List the groups in strip order (the first starts at LED 0). '
                  'If one group goes wrong, you repeat only that group. Each group also becomes a group in the Studio.'),
          style: t.bodyMedium),
      const SizedBox(height: 12),
      Text(tr('LEDs en total: ${widget.ledCount}', 'LEDs in total: ${widget.ledCount}'), style: t.titleMedium),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(child: Text(tr('Cantidad de grupos', 'Number of groups'), style: t.titleMedium)),
        IconButton.filledTonal(
          icon: const Icon(Icons.remove),
          onPressed: _names.length <= 1 ? null : () => setState(() => _setGroupCount(_names.length - 1)),
        ),
        SizedBox(width: 44, child: Text('${_names.length}', textAlign: TextAlign.center, style: t.titleLarge)),
        IconButton.filledTonal(
          icon: const Icon(Icons.add),
          onPressed: () => setState(() => _setGroupCount(_names.length + 1)),
        ),
      ]),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          icon: const Icon(Icons.balance),
          label: Text(tr('Repartir los LEDs por igual', 'Share the LEDs equally')),
          onPressed: () => setState(_shareEqually),
        ),
      ),
      const SizedBox(height: 8),
      for (var i = 0; i < _names.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            SizedBox(width: 28, child: Text('${i + 1}.', style: t.titleMedium)),
            Expanded(
              flex: 3,
              child: TextField(
                controller: _names[i],
                decoration: InputDecoration(labelText: tr('Nombre (letra, figura...)', 'Name (letter, shape...)')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _counts[i],
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'LEDs'),
                onChanged: (_) => setState(() {}),
              ),
            ),
            IconButton(
              tooltip: tr('Quitar', 'Remove'),
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: _names.length <= 1
                  ? null
                  : () => setState(() => _removeGroup(i)),
            ),
          ]),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          icon: const Icon(Icons.add),
          label: Text(tr('Añadir grupo', 'Add group')),
          onPressed: () => setState(() => _setGroupCount(_names.length + 1)),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        tr('Total: $sum de ${widget.ledCount} LEDs', 'Total: $sum of ${widget.ledCount} LEDs'),
        style: t.titleMedium?.copyWith(color: sum == widget.ledCount ? null : Theme.of(context).colorScheme.error),
      ),
      if (sum != widget.ledCount)
        Text(tr('La suma debe ser igual al número de LEDs del letrero.', 'The sum must equal the sign\'s LED count.'),
            style: t.bodySmall),
      const SizedBox(height: 16),
      FilledButton.icon(
        icon: const Icon(Icons.play_arrow),
        label: Text(tr('Empezar', 'Start')),
        onPressed: sum == widget.ledCount && _counts.every((c) => (int.tryParse(c.text.trim()) ?? 0) > 0)
            ? _start
            : null,
      ),
    ]);
  }

  Widget _camera(String title, String tip, List<Widget> buttons) {
    final cam = widget.camera;
    final t = Theme.of(context).textTheme;
    return Column(children: [
      Expanded(
        child: Container(
          color: Colors.black,
          alignment: Alignment.center,
          child: cam != null ? CameraPreview(cam) : const Icon(Icons.pets, size: 96, color: Colors.white24),
        ),
      ),
      LinearProgressIndicator(value: _busy ? _done / math.max(1, _total) : 0),
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Text(title, style: t.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(_status.isNotEmpty ? _status : tip, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 8, alignment: WrapAlignment.center, children: buttons),
        ]),
      ),
    ]);
  }

  Widget _combine() {
    final t = Theme.of(context).textTheme;
    final merged = _merged;
    final a = _adjust[_selPart];
    final step = (_ovFull!.width / 100).clamp(1, 50).toDouble();
    Widget nudge(IconData icon, VoidCallback f) => IconButton.filledTonal(
          icon: Icon(icon),
          onPressed: () => setState(f),
        );
    return ListView(padding: const EdgeInsets.all(12), children: [
      Text(
          tr('Revisa que cada grupo quede sobre su lugar en la foto. Si uno está corrido, elígelo y muévelo. '
                  'Si a un grupo le faltan LEDs, elígelo y pulsa "Repetir este grupo".',
              'Check that every group sits on its place in the photo. If one is off, pick it and move it. '
                  'If a group misses LEDs, pick it and press "Repeat this group".'),
          style: t.bodyMedium),
      const SizedBox(height: 8),
      AspectRatio(
        aspectRatio: _ovFull!.width / _ovFull!.height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: CustomPaint(painter: _CombinePainter(_ovImage!, merged, _parts, _selPart)),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 4, children: [
        for (var k = 0; k < _parts.length; k++)
          ChoiceChip(
            avatar: CircleAvatar(backgroundColor: Color(groupColors[k % groupColors.length]), radius: 6),
            label: Text('${_parts[k].name} · ${_results[k]?.found.length ?? 0}'),
            selected: _selPart == k,
            onSelected: (_) => setState(() => _selPart = k),
          ),
      ]),
      const SizedBox(height: 8),
      Wrap(alignment: WrapAlignment.center, spacing: 6, children: [
        nudge(Icons.arrow_back, () => a.dx -= step),
        nudge(Icons.arrow_upward, () => a.dy -= step),
        nudge(Icons.arrow_downward, () => a.dy += step),
        nudge(Icons.arrow_forward, () => a.dx += step),
        nudge(Icons.zoom_out, () => a.scale /= 1.05),
        nudge(Icons.zoom_in, () => a.scale *= 1.05),
        TextButton(onPressed: () => setState(() => _adjust[_selPart] = PartAdjust()), child: Text(tr('Reiniciar', 'Reset'))),
      ]),
      Align(
        child: TextButton.icon(
          icon: const Icon(Icons.refresh),
          label: Text(tr('Repetir este grupo (${_parts[_selPart].name})', 'Repeat this group (${_parts[_selPart].name})')),
          onPressed: () => _rescan(_selPart),
        ),
      ),
      const SizedBox(height: 12),
      Text(tr('${merged.found.length} de ${widget.ledCount} LEDs en el mapa.',
          '${merged.found.length} of ${widget.ledCount} LEDs on the map.')),
      const SizedBox(height: 12),
      FilledButton.icon(
        icon: const Icon(Icons.check),
        label: Text(tr('Unir y continuar', 'Join and continue')),
        onPressed: _finish,
      ),
      TextButton(
        onPressed: () => setState(() => _step = _Step.overview),
        child: Text(tr('Repetir foto de conjunto', 'Repeat overview photo')),
      ),
    ]);
  }
}

class _CombinePainter extends CustomPainter {
  final ui.Image photo;
  final ScanResult merged;
  final List<ScanPart> parts;
  final int selected;
  _CombinePainter(this.photo, this.merged, this.parts, this.selected);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / photo.width;
    canvas.drawImageRect(photo, Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()),
        Offset.zero & size, Paint()..color = const Color(0x99FFFFFF));
    final dot = Paint();
    for (final e in merged.found.entries) {
      var k = 0;
      while (k < parts.length - 1 && e.key > parts[k].last) {
        k++;
      }
      final c = Color(groupColors[k % groupColors.length]);
      dot.color = k == selected ? c : c.withValues(alpha: 0.55);
      canvas.drawCircle(Offset(e.value.x * s, e.value.y * s), k == selected ? 2.6 : 1.8, dot);
    }
  }

  @override
  bool shouldRepaint(_CombinePainter old) => true;
}
