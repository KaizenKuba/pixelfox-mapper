import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../studio/studio_common.dart';

bool get _es => S.lang.value == 'es';

/// Result of the import: groups to add (in sign order).
/// What the import adds to the plan: one group per shape and, for a
/// sandwich sign, the reference materials read from the drawing.
typedef SvgImportResult = ({List<PlanGroup> groups, List<PlanExtra> extras});

/// Shows the parts of an SVG logo, lets the user set the real width,
/// join / drop parts, pick the light and how it is lit, then returns plan
/// groups with the measured lengths / areas.
class SvgImportDialog extends StatefulWidget {
  final SvgDesign design;
  final ComponentLibrary library;
  final String defaultLight;
  const SvgImportDialog({super.key, required this.design, required this.library, required this.defaultLight});

  @override
  State<SvgImportDialog> createState() => _SvgImportDialogState();
}

class _SvgImportDialogState extends State<SvgImportDialog> {
  late SvgDesign _d = widget.design;

  /// Line colours used (Mamfred draws LED shapes in one colour, cuts in
  /// another): only shapes in these colours are imported.
  late final Set<String> _colors = {for (final c in widget.design.colors) c.$1};

  /// Sandwich sign (PVC base + spacer strip + PVC front + film): the cut
  /// colour gives the board outline, the guide colour the strip metres.
  /// Null = not used. Only a reference for the quote (Mamfred).
  String? _cutColor;
  String? _spacerColor;

  /// Shapes closer than this (real size) become one group: a fox made of
  /// many pieces is one group, each word another.
  static const double _nearGapMm = 20;
  late final _width = TextEditingController(text: num2(widget.design.widthMm / 10, decimals: 1, spanish: _es));
  final Set<int> _off = {};
  final Set<int> _picked = {};
  late String _light = widget.defaultLight;
  // Backlit signs: strip in columns inside each cut-out (Mamfred's way).
  GroupMode _mode = GroupMode.fill;
  double _spacing = 3;

  /// Below 1 cm strip can't be laid in columns; ignore such typing.
  static const double _minSpacingCm = 1;
  List<String> _names = [];

  @override
  void initState() {
    super.initState();
    _names = [for (final p in _d.parts) p.name];
  }

  SvgDesign get _scaled {
    final w = parseNumber(_width.text);
    return w != null && w > 0 ? _d.withWidth(w * 10) : _d;
  }

  void _reset(SvgDesign d) {
    setState(() {
      _d = d;
      _fillCache.clear();
      _off.clear();
      _picked.clear();
      _names = [for (final p in d.parts) p.name];
    });
  }

  void _toggleColor(String c) {
    // First tap while all are on keeps only that colour; then taps add or
    // remove colours one by one.
    final all = _colors.length == widget.design.colors.length;
    final next = all ? {c} : {..._colors};
    if (!all) next.contains(c) ? next.remove(c) : next.add(c);
    if (next.isEmpty) return;
    _colors
      ..clear()
      ..addAll(next);
    final d = widget.design.onlyColors(next);
    // Keep the scale the user typed (the file's mm per unit), not the width:
    // the filtered drawing is narrower than the whole file.
    final w = parseNumber(_width.text);
    final f = w != null && w > 0 && _d.widthMm > 0 ? w * 10 / _d.widthMm : 1.0;
    _width.text = num2(d.widthMm * f / 10, decimals: 1, spanish: _es);
    _reset(d);
  }

  /// Whole drawing (all colours) at the typed real size.
  SvgDesign get _fullScaled {
    final w = parseNumber(_width.text);
    final f = w != null && w > 0 && _d.widthMm > 0 ? w * 10 / _d.widthMm : 1.0;
    return SvgDesign([for (final p in widget.design.parts) p.scaled(f)], const [], '');
  }

  SandwichMaterials get _sandwich => _cutColor == null && _spacerColor == null
      ? const SandwichMaterials(0, 0)
      : SandwichMaterials.of(_fullScaled, cutColor: _cutColor, spacerColor: _spacerColor);

  Widget _colorMenu(String label, String? value, ValueChanged<String?> onChanged, Key key) => DropdownButtonFormField<String?>(
        key: key,
        initialValue: value,
        isDense: true,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [
          DropdownMenuItem<String?>(value: null, child: Text(tr('No usar', 'Not used'))),
          for (final (c, n) in widget.design.colors)
            DropdownMenuItem<String?>(
              value: c,
              child: Row(children: [
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(color: _hex(c), shape: BoxShape.circle, border: Border.all(color: Colors.black26)),
                ),
                const SizedBox(width: 6),
                Text(tr('$n líneas', '$n lines')),
              ]),
            ),
        ],
        onChanged: onChanged,
      );

  Widget _sandwichPanel(BuildContext context) {
    final m = _sandwich;
    final small = Theme.of(context).textTheme.bodySmall;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 10),
      Text(tr('Letrero sándwich (PVC + separador + PVC): materiales de referencia', 'Sandwich sign (PVC + spacer + PVC): reference materials'),
          style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 4),
      _colorMenu(tr('Color de la línea de corte', 'Cut line colour'), _cutColor, (v) => setState(() => _cutColor = v),
          const ValueKey('cut-color')),
      const SizedBox(height: 6),
      _colorMenu(tr('Color de la guía de la tira 30 mm', 'Colour of the 30 mm strip guide'), _spacerColor,
          (v) => setState(() => _spacerColor = v), const ValueKey('spacer-color')),
      if (_cutColor != null && m.boardM2 <= 0)
        Text(tr('No hay un contorno cerrado en ese color.', 'No closed outline in that colour.'),
            style: small?.copyWith(color: Theme.of(context).colorScheme.error)),
      if (!m.isEmpty) ...[
        const SizedBox(height: 4),
        Text(
          tr('PVC 5 mm: ${num2(m.boardM2 * 2, spanish: _es)} m² (base + frente) · tira: ${num2(m.spacerM, spanish: _es)} m · film: ${num2(m.boardM2, spanish: _es)} m². Solo referencia: revísalo en la cotización.',
              'PVC 5 mm: ${num2(m.boardM2 * 2, spanish: _es)} m² (base + front) · strip: ${num2(m.spacerM, spanish: _es)} m · film: ${num2(m.boardM2, spanish: _es)} m². Reference only: check it in the quote.'),
          key: const ValueKey('sandwich-total'),
          style: small,
        ),
      ],
    ]);
  }

  /// Joins shapes closer than [_nearGapMm] at the typed real width.
  void _joinNear() {
    final w = parseNumber(_width.text);
    final f = w != null && w > 0 && _d.widthMm > 0 ? w * 10 / _d.widthMm : 1.0;
    _reset(_d.groupNear(_nearGapMm / f));
  }

  void _join() {
    if (_picked.length < 2) return;
    final idx = _picked.toList()..sort();
    var d = _d;
    final name = _names[idx.first];
    for (final j in idx.skip(1).toList().reversed) {
      d = d.mergeParts(idx.first, j, name);
    }
    _reset(d);
  }

  /// Column metres per part, by part, width and spacing: a big drawing
  /// is measured once, not on every rebuild.
  final _fillCache = <String, double>{};

  /// Metres of strip for part [i]: its outline, or the columns inside it.
  double _stripM(int i, SvgPart p) => _mode == GroupMode.fill
      ? _fillCache.putIfAbsent('$i|${_width.text}|$_spacing', () => fillLengthM(p.lines, _spacing))
      : p.lengthMm / 1000;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = _scaled;
    final lights = [for (final c in widget.library.items) if (c.cat.isLight) c];
    final light = widget.library.byId(_light);
    final on = [for (var i = 0; i < s.parts.length; i++) if (!_off.contains(i)) i];
    final total = [for (final i in on) s.parts[i]];
    final metres = on.fold(0.0, (a, i) => a + _stripM(i, s.parts[i]));
    return AlertDialog(
      title: Text(tr('Importar logo (SVG / DXF)', 'Import logo (SVG / DXF)')),
      content: SizedBox(
        // Never bigger than the window (phones, small laptops).
        width: math.max(320, math.min(900, MediaQuery.sizeOf(context).width - 80)),
        height: math.max(300, math.min(700, MediaQuery.sizeOf(context).height - 180)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 3,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(color: const Color(0xFF111114), borderRadius: BorderRadius.circular(10)),
                  child: CustomPaint(painter: _PartsPainter(s, _off, _picked), size: Size.infinite),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tr('Tamaño del archivo: ${num2(widget.design.widthMm / 10, decimals: 1)} × ${num2(widget.design.heightMm / 10, decimals: 1)} cm (${widget.design.unitNote}). '
                    'Escribe el ancho real del letrero y todo se ajusta. Cambiar los colores deshace las uniones.',
                    'File size: ${num2(widget.design.widthMm / 10, decimals: 1, spanish: false)} × ${num2(widget.design.heightMm / 10, decimals: 1, spanish: false)} cm (${widget.design.unitNote}). '
                    'Type the real sign width and everything scales. Changing colours undoes the joins.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              for (final w in _d.warnings)
                Text('⚠ $w', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.error)),
            ]),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: 330,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                // Settings and the part list scroll together on small screens.
                child: SingleChildScrollView(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _width,
                          decoration: InputDecoration(labelText: tr('Ancho real', 'Real width'), suffixText: 'cm', isDense: true),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('${tr('alto', 'height')} ${num2(s.heightMm / 10, decimals: 1, spanish: _es)} cm'),
                    ]),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: light == null ? null : _light,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: tr('Luz', 'Light'), isDense: true),
                      items: [for (final c in lights) DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis))],
                      onChanged: (v) => setState(() => _light = v ?? _light),
                    ),
                    const SizedBox(height: 10),
                    SegmentedButton<GroupMode>(
                      segments: [
                        ButtonSegment(value: GroupMode.outline, label: Text(tr('Contorno', 'Outline'))),
                        ButtonSegment(value: GroupMode.fill, label: Text(tr('Relleno', 'Fill'))),
                      ],
                      selected: {_mode},
                      onSelectionChanged: (v) => setState(() => _mode = v.first),
                    ),
                    if (_mode == GroupMode.fill)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextFormField(
                          initialValue: num2(_spacing, spanish: _es),
                          decoration: InputDecoration(
                              labelText: tr('Separación entre columnas de cinta', 'Spacing between strip columns'),
                              helperText: tr('Cinta por dentro de cada forma, ~3 cm', 'Strip inside each shape, ~3 cm'),
                              suffixText: 'cm',
                              isDense: true),
                          onChanged: (v) {
                            final x = parseNumber(v);
                            if (x != null && x.isFinite && x >= _minSpacingCm) setState(() => _spacing = x);
                          },
                        ),
                      ),
                    if (widget.design.colors.length > 1) ...[
                      const SizedBox(height: 10),
                      Text(tr('Toca el color de las formas con LED (las demás líneas son cortes)', 'Tap the colour of the LED shapes (other lines are cuts)'),
                          style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 4),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final (c, n) in widget.design.colors)
                          FilterChip(
                            key: ValueKey('color-$c'),
                            avatar: Container(
                              width: 16,
                              height: 16,
                              decoration: BoxDecoration(color: _hex(c), shape: BoxShape.circle, border: Border.all(color: Colors.black26)),
                            ),
                            label: Text(tr('$n líneas', '$n lines')),
                            showCheckmark: false,
                            tooltip: c.isEmpty ? tr('sin color', 'no colour') : c,
                            selected: _colors.contains(c),
                            onSelected: (_) => _toggleColor(c),
                          ),
                      ]),
                      _sandwichPanel(context),
                    ],
                    const SizedBox(height: 10),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      OutlinedButton.icon(
                        key: const ValueKey('join-near'),
                        icon: const Icon(Icons.workspaces_outline, size: 18),
                        label: Text(tr('Unir formas cercanas (< ${num2(_nearGapMm / 10, decimals: 0)} cm)',
                            'Join nearby shapes (< ${num2(_nearGapMm / 10, decimals: 0, spanish: false)} cm)')),
                        onPressed: _joinNear,
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.join_full, size: 18),
                        label: Text(tr('Unir las que se tocan', 'Join touching parts')),
                        onPressed: () => _reset(_d.mergeTouching()),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.merge, size: 18),
                        label: Text(tr('Unir marcadas (${_picked.length})', 'Join ticked (${_picked.length})')),
                        onPressed: _picked.length >= 2 ? _join : null,
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Text(tr('Orden = orden del cable de datos (de izquierda a derecha).', 'Order = data cable order (left to right).'),
                        style: Theme.of(context).textTheme.bodySmall),
                    ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: s.parts.length,
                      itemBuilder: (_, i) {
                        final p = s.parts[i];
                        final size = _mode == GroupMode.fill
                            ? '${num2(p.areaMm2 / 1e6, spanish: _es)} m² · ${num2(_stripM(i, p), spanish: _es)} m'
                            : '${num2(p.lengthMm / 1000, spanish: _es)} m';
                        return Row(children: [
                          Checkbox(
                              value: _picked.contains(i),
                              onChanged: (v) => setState(() => v == true ? _picked.add(i) : _picked.remove(i))),
                          Expanded(
                            child: TextFormField(
                              key: ValueKey('n$i-${_d.hashCode}'),
                              initialValue: _names[i],
                              style: TextStyle(decoration: _off.contains(i) ? TextDecoration.lineThrough : null),
                              decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                              onChanged: (v) => _names[i] = v,
                            ),
                          ),
                          Text(size),
                          IconButton(
                            tooltip: _off.contains(i) ? tr('Usar', 'Use') : tr('No usar', 'Skip'),
                            icon: Icon(_off.contains(i) ? Icons.visibility_off : Icons.visibility, size: 18),
                            onPressed: () => setState(() => _off.contains(i) ? _off.remove(i) : _off.add(i)),
                          ),
                        ]);
                      },
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${total.length} ${tr('grupos', 'groups')} · ${num2(metres, spanish: _es)} m'
                '${light != null && light.cat != CompCat.module ? ' · ${(metres * light.spec('pixelsPerM')).round()} px' : ''}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(S.of('cancel'))),
        FilledButton(
          onPressed: total.isEmpty || light == null
              ? null
              : () {
                  final out = <PlanGroup>[];
                  for (var i = 0; i < s.parts.length; i++) {
                    if (_off.contains(i)) continue;
                    final p = s.parts[i];
                    out.add(PlanGroup(
                      name: _names[i].trim().isEmpty ? 'Parte ${i + 1}' : _names[i].trim(),
                      componentId: _light,
                      mode: _mode,
                      lengthM: _round(p.lengthMm / 1000),
                      areaM2: _round(p.areaMm2 / 1e6, 4),
                      spacingCm: _spacing,
                      shape: p.simplified(0.3).lines,
                    ));
                  }
                  final SvgImportResult r = (groups: out, extras: _sandwich.extras());
                  Navigator.pop(context, r);
                },
          child: Text(tr('Agregar ${total.length} grupos', 'Add ${total.length} groups')),
        ),
      ],
    );
  }
}

Color _hex(String c) {
  final v = int.tryParse(c.replaceFirst('#', ''), radix: 16);
  return v == null ? Colors.grey : Color(0xFF000000 | v);
}

double _round(double v, [int d = 3]) {
  final f = math.pow(10, d);
  return (v * f).round() / f;
}

class _PartsPainter extends CustomPainter {
  final SvgDesign d;
  final Set<int> off;
  final Set<int> picked;
  _PartsPainter(this.d, this.off, this.picked);

  static const _colors = [
    Color(0xFF0A84FF), Color(0xFFFF9F0A), Color(0xFF30D158), Color(0xFFFF375F), Color(0xFFBF5AF2),
    Color(0xFF64D2FF), Color(0xFFFFD60A), Color(0xFFFF6482),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final b = d.bounds;
    if (b.width <= 0 || b.height <= 0) return;
    const pad = 16.0;
    final k = math.min((size.width - 2 * pad) / b.width, (size.height - 2 * pad) / b.height);
    final ox = (size.width - b.width * k) / 2 - b.left * k;
    final oy = (size.height - b.height * k) / 2 - b.top * k;
    for (var i = 0; i < d.parts.length; i++) {
      final p = d.parts[i];
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = picked.contains(i) ? 3 : 1.6
        ..color = off.contains(i) ? const Color(0x33FFFFFF) : _colors[i % _colors.length];
      for (final l in p.lines) {
        final path = Path();
        for (var j = 0; j < l.length; j++) {
          final x = l[j].x * k + ox, y = l[j].y * k + oy;
          j == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
        }
        canvas.drawPath(path, paint);
      }
      final r = p.bounds;
      final tp = TextPainter(
        text: TextSpan(text: '${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(r.left * k + ox, r.top * k + oy - 14));
    }
  }

  @override
  bool shouldRepaint(_PartsPainter old) => true;
}
