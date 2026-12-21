import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../studio/studio_common.dart';

bool get _es => S.lang.value == 'es';

typedef _Pt = math.Point<double>;
typedef _Line = List<_Pt>;

/// "Dibujar la cinta": the sign maker clicks where the strip goes over the
/// drawing (or lets "Proponer" lay it), and sees every LED of the chosen
/// strip at its real width, the cuts with room to solder, the wires
/// between pieces and the totals. Returns the group with its drawn strip.
class StripDrawDialog extends StatefulWidget {
  final PlanGroup group;
  final Component light;

  /// The other groups' drawings, shown in grey for orientation.
  final List<List<math.Point<double>>> context;

  /// Sign size (mm) when the group has no drawing.
  final Size signMm;

  const StripDrawDialog({
    super.key,
    required this.group,
    required this.light,
    this.context = const [],
    this.signMm = const Size(1000, 500),
  });

  @override
  State<StripDrawDialog> createState() => _StripDrawDialogState();
}

class _StripDrawDialogState extends State<StripDrawDialog> {
  late List<_Line> _runs = [for (final l in widget.group.strip) [...l]];
  _Line _cur = [];
  /// Mouse position (mm), repaints only the canvas.
  final _hover = ValueNotifier<_Pt?>(null);

  /// The drawing and its checks, kept until the strip or a setting changes
  /// (a big sign has thousands of LEDs).
  StripDrawing? _cache;
  int? _emptyCache;
  Object? _cacheKey;
  bool _spacingEdited = false;

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }
  late double _spacingCm = widget.group.spacingCm > 0 ? widget.group.spacingCm : 3;
  late double _edgeMm = widget.group.stripEdgeMm;
  late double _gapMm = widget.group.stripGapMm;
  StripDirection _dir = StripDirection.vertical;

  /// "Proponer" skips pieces with fewer LEDs: each piece costs two solders.
  double _minLeds = 2;
  final _undo = <List<_Line>>[];

  /// Below these the numbers make no sense for strip; typing is ignored.
  static const double _minSpacingCm = 1;
  static const double _maxSpacingCm = 50;
  static const double _maxMarginMm = 100;

  double get _pitch {
    final ppm = widget.light.spec('pixelsPerM');
    return ppm > 0 ? 1000 / ppm : 0;
  }

  double get _width => widget.light.spec('widthMm', 10);

  List<_Line> get _all => [..._runs, if (_cur.length >= 2) _cur];

  StripDrawing get _drawing {
    _refresh();
    return _cache!;
  }

  int get _empty {
    _refresh();
    return _emptyCache!;
  }

  void _refresh() {
    // Lists are replaced (never changed in place), so identity is enough.
    final key = (_runs, _cur, _gapMm);
    if (_cache != null && _cacheKey == key) return;
    final all = _all;
    _cache = StripDrawing.of(all, _pitch, endGapMm: _gapMm, widthMm: _width, shape: widget.group.shape);
    _emptyCache = piecesWithoutStrip(widget.group.shape, all);
    _cacheKey = key;
  }

  Rect get _bounds {
    final pts = [
      for (final l in widget.group.shape) ...l,
      for (final l in _runs) ...l,
    ];
    if (pts.isEmpty) return Offset.zero & widget.signMm;
    var r = Rect.fromPoints(Offset(pts.first.x, pts.first.y), Offset(pts.first.x, pts.first.y));
    for (final p in pts) {
      r = r.expandToInclude(Rect.fromLTWH(p.x, p.y, 0, 0));
    }
    return r.inflate(math.max(20, r.longestSide * 0.04));
  }

  void _snapshot() {
    _undo.add([for (final l in _runs) [...l]]);
    if (_undo.length > 50) _undo.removeAt(0);
  }

  void _endLine() {
    if (_cur.length < 2) {
      setState(() => _cur = []);
      return;
    }
    setState(() {
      _snapshot();
      _runs = [..._runs, _cur];
      _cur = [];
    });
  }

  void _undoOne() {
    setState(() {
      if (_cur.isNotEmpty) {
        _cur = _cur.sublist(0, _cur.length - 1);
      } else if (_undo.isNotEmpty) {
        _runs = _undo.removeLast();
      }
    });
  }

  void _propose() {
    final r = autoStrips(widget.group.shape,
        spacingMm: _spacingCm * 10,
        widthMm: _width,
        edgeMm: _edgeMm,
        endGapMm: _gapMm,
        minLenMm: _pitch * _minLeds,
        direction: _dir);
    setState(() {
      _snapshot();
      _runs = r;
      _cur = [];
    });
  }

  void _lessWire() => setState(() {
        _snapshot();
        _runs = orderRuns(_runs);
      });

  @override
  Widget build(BuildContext context) {
    final d = _drawing;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final hasShape = widget.group.hasShape;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): _endLine,
        const SingleActivator(LogicalKeyboardKey.escape): () => setState(() => _cur = []),
        const SingleActivator(LogicalKeyboardKey.backspace): _undoOne,
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undoOne,
      },
      child: Focus(
        autofocus: true,
        child: AlertDialog(
          title: Text('${tr('Dibujar la cinta', 'Draw the strip')}: ${widget.group.name}'),
          content: SizedBox(
            width: 1100,
            height: 640,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(
                    tr('Tú decides cómo va la cinta: haz clic donde la pegas y el programa cuenta LED, cortes y cable. Clic derecho o Enter termina la línea. Retroceso deshace. Rueda: zoom.',
                        'You decide how the strip goes: click where you glue it and the program counts LEDs, cuts and wire. Right click or Enter ends the line. Backspace undoes. Wheel: zoom.'),
                    style: t.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ColoredBox(color: const Color(0xFF15171C), child: _canvas(d)),
                    ),
                  ),
                ]),
              ),
              const SizedBox(width: 14),
              SizedBox(width: 300, child: _panel(d, t, cs, hasShape)),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: _all.isEmpty ? null : () => setState(() {
                    _snapshot();
                    _runs = [];
                    _cur = [];
                  }),
              child: Text(tr('Borrar todo', 'Clear all')),
            ),
            TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar', 'Cancel'))),
            FilledButton(
              onPressed: () => Navigator.pop(
                  context,
                  widget.group.copyWith(
                    // Saved plans keep 0.1 mm: round now so the LED count
                    // is the same after reopening.
                    strip: [
                      for (final l in _all) [for (final p in l) math.Point(_r1(p.x), _r1(p.y))]
                    ],
                    stripGapMm: _gapMm,
                    stripEdgeMm: _edgeMm,
                    spacingCm: _spacingEdited ? _spacingCm : null,
                  )),
              child: Text(tr('Guardar', 'Save')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _canvas(StripDrawing d) => LayoutBuilder(builder: (context, box) {
        final b = _bounds;
        final scale = math.min(box.maxWidth / b.width, box.maxHeight / b.height);
        final off = Offset((box.maxWidth - b.width * scale) / 2, (box.maxHeight - b.height * scale) / 2);
        _Pt toMm(Offset o) => math.Point((o.dx - off.dx) / scale + b.left, (o.dy - off.dy) / scale + b.top);
        final size = Size(box.maxWidth, box.maxHeight);
        return InteractiveViewer(
          maxScale: 12,
          child: MouseRegion(
            cursor: SystemMouseCursors.precise,
            onHover: (e) => _hover.value = toMm(e.localPosition),
            onExit: (_) => _hover.value = null,
            child: GestureDetector(
              onTapUp: (e) => setState(() => _cur = [..._cur, toMm(e.localPosition)]),
              onSecondaryTapUp: (_) => _endLine(),
              child: CustomPaint(
                size: size,
                painter: _StripPainter(
                  drawing: d,
                  shape: widget.group.shape,
                  context: widget.context,
                  current: _cur,
                  hover: _hover,
                  widthMm: _width,
                  scale: scale,
                  origin: off - Offset(b.left * scale, b.top * scale),
                ),
              ),
            ),
          ),
        );
      });

  Widget _panel(StripDrawing d, TextTheme t, ColorScheme cs, bool hasShape) {
    Widget num(String label, double v, String suffix, void Function(double) set, bool Function(double) ok) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextFormField(
            key: ValueKey(label),
            initialValue: num2(v, decimals: 1, spanish: _es),
            decoration: InputDecoration(labelText: label, suffixText: suffix, isDense: true),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (s) {
              final x = parseNumber(s);
              if (x != null && x.isFinite && ok(x)) setState(() => set(x));
            },
          ),
        );
    final freeMm = _spacingCm * 10 - _width;
    final warn = cs.error;
    // A Column (not a lazy list) so the fields keep their text when the
    // warnings above them come and go.
    return SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(widget.light.name, style: t.titleSmall),
      Text(
        tr('LED cada ${num2(_pitch, decimals: 1, spanish: _es)} mm · ancho ${num2(_width, decimals: 0, spanish: _es)} mm',
            'LED every ${num2(_pitch, decimals: 1, spanish: _es)} mm · ${num2(_width, decimals: 0, spanish: _es)} mm wide'),
        style: t.bodySmall,
      ),
      const SizedBox(height: 8),
      _stat(t, tr('LED', 'LEDs'), '${d.leds.length}'),
      _stat(t, tr('Cinta', 'Strip'), '${num2(d.stripM, spanish: _es)} m'),
      _stat(t, tr('Trozos de cinta', 'Strip pieces'), '${d.pieces.length}'),
      _stat(t, tr('Uniones con cable', 'Wire joints'), '${d.joints}'),
      _stat(t, tr('Puntos de soldadura', 'Solder points'), '${d.solderPoints}'),
      _stat(t, tr('Cable entre trozos', 'Wire between pieces'), '${num2(d.wireMm / 1000, spanish: _es)} m'),
      const SizedBox(height: 6),
      if (d.outside > 0)
        _warn(t, warn, tr('${d.outside} LED pasan más de ${num2(defaultOutsideTolMm, decimals: 0, spanish: _es)} mm fuera del recorte (no se verán).',
            '${d.outside} LEDs are more than ${num2(defaultOutsideTolMm, decimals: 0, spanish: _es)} mm outside the cut-out (hidden).')),
      if (d.tooClose > 0)
        _warn(t, warn, tr('${d.tooClose} trozos se tocan con otro: sepáralos.', '${d.tooClose} pieces touch another: move them apart.')),
      if (hasShape && _empty > 0)
        _warn(t, warn, tr('$_empty formas sin cinta (muy chicas para el margen y el espacio de soldar, o sin dibujar).',
            '$_empty shapes without strip (too small for margin and solder room, or not drawn).')),
      if (d.tooShort > 0)
        _warn(t, warn, tr('${d.tooShort} trozos son más cortos que un LED.', '${d.tooShort} pieces are shorter than one LED.')),
      if (d.joints > 0)
        Text(
          tr('Consejo: líneas largas y rectas = menos uniones. Un zigzag se arma con un cable corto en cada vuelta.',
              'Tip: long straight lines = fewer joints. A zigzag needs a short wire at each turn.'),
          style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      const Divider(height: 20),
      num(tr('Entre cintas (centro a centro)', 'Between strips (centre to centre)'), _spacingCm, 'cm', (x) {
        _spacingCm = x;
        _spacingEdited = true;
      },
          (x) => x >= _minSpacingCm && x <= _maxSpacingCm),
      Text(
        tr('Quedan ${num2(freeMm, decimals: 0, spanish: _es)} mm libres entre cinta y cinta.',
            '${num2(freeMm, decimals: 0, spanish: _es)} mm free between strips.'),
        style: t.bodySmall?.copyWith(color: freeMm < 0 ? warn : null),
      ),
      const SizedBox(height: 8),
      num(tr('Margen al borde del recorte', 'Margin to the cut-out edge'), _edgeMm, 'mm', (x) => _edgeMm = x,
          (x) => x >= 0 && x <= _maxMarginMm),
      num(tr('Espacio para soldar en cada corte', 'Room to solder at each cut'), _gapMm, 'mm', (x) => _gapMm = x,
          (x) => x >= 0 && x <= _maxMarginMm),
      Text(
        tr('Entre dos trozos quedan ${num2(_gapMm * 2, decimals: 0, spanish: _es)} mm para el cable.',
            '${num2(_gapMm * 2, decimals: 0, spanish: _es)} mm between two pieces for the wire.'),
        style: t.bodySmall,
      ),
      const SizedBox(height: 10),
      if (hasShape) ...[
        DropdownButtonFormField<StripDirection>(
          key: const ValueKey('dir'),
          initialValue: _dir,
          isDense: true,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('Dirección', 'Direction'), isDense: true),
          items: [
            DropdownMenuItem(value: StripDirection.best, child: Text(tr('Según la forma (recomendado)', 'Follow the shape (recommended)'))),
            DropdownMenuItem(value: StripDirection.centre, child: Text(tr('Por el centro del trazo', 'Down the middle of the stroke'))),
            DropdownMenuItem(value: StripDirection.along, child: Text(tr('Paralelas, a lo largo', 'Parallel, lengthwise'))),
            DropdownMenuItem(value: StripDirection.vertical, child: Text(tr('Vertical (columnas)', 'Vertical (columns)'))),
            DropdownMenuItem(value: StripDirection.horizontal, child: Text(tr('Horizontal (filas)', 'Horizontal (rows)'))),
          ],
          onChanged: (v) => setState(() => _dir = v ?? _dir),
        ),
        const SizedBox(height: 8),
        num(tr('Mínimo de LED por trozo', 'Fewest LEDs per piece'), _minLeds, '', (x) => _minLeds = x.roundToDouble(),
            (x) => x >= 1 && x <= 100),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.auto_fix_high, size: 18),
          label: Text(tr('Sugerir cintas (opcional)', 'Suggest strips (optional)')),
          onPressed: _pitch > 0 ? _propose : null,
        ),
        const SizedBox(height: 6),
      ],
      OutlinedButton.icon(
        icon: const Icon(Icons.route, size: 18),
        label: Text(tr('Menos cable', 'Less wire')),
        onPressed: _runs.length >= 2 ? _lessWire : null,
      ),
      const SizedBox(height: 6),
      OutlinedButton.icon(
        icon: const Icon(Icons.undo, size: 18),
        label: Text(tr('Deshacer', 'Undo')),
        onPressed: _cur.isNotEmpty || _undo.isNotEmpty ? _undoOne : null,
      ),
    ]));
  }

  Widget _stat(TextTheme t, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [Expanded(child: Text(k, style: t.bodyMedium)), Text(v, style: t.titleSmall)]),
      );

  Widget _warn(TextTheme t, Color c, String s) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.warning_amber, size: 16, color: c),
          const SizedBox(width: 4),
          Expanded(child: Text(s, style: t.bodySmall?.copyWith(color: c))),
        ]),
      );
}

double _r1(double v) => (v * 10).roundToDouble() / 10;

class _StripPainter extends CustomPainter {
  final StripDrawing drawing;
  final List<_Line> shape;
  final List<List<math.Point<double>>> context;
  final _Line current;
  final ValueListenable<_Pt?> hover;
  final double widthMm;
  final double scale;
  final Offset origin;

  _StripPainter({
    required this.drawing,
    required this.shape,
    required this.context,
    required this.current,
    required this.hover,
    required this.widthMm,
    required this.scale,
    required this.origin,
  }) : super(repaint: hover);

  Offset _o(_Pt p) => Offset(p.x * scale, p.y * scale) + origin;

  Path _path(_Line l) {
    final p = Path()..moveTo(_o(l.first).dx, _o(l.first).dy);
    for (final q in l.skip(1)) {
      p.lineTo(_o(q).dx, _o(q).dy);
    }
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final grey = Paint()
      ..color = const Color(0x55FFFFFF)
      ..style = PaintingStyle.stroke;
    for (final l in context) {
      if (l.length >= 2) canvas.drawPath(_path(l), grey);
    }
    final cut = Paint()
      ..color = const Color(0xFFFF5A5A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final l in shape) {
      if (l.length >= 2) canvas.drawPath(_path(l), cut);
    }
    // The strip at its real width.
    final strip = Paint()
      ..color = const Color(0x99E8E2D0)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = math.max(2, widthMm * scale);
    for (final p in drawing.pieces) {
      canvas.drawPath(_path(p), strip);
    }
    // Wires between pieces and their solder points.
    final wire = Paint()
      ..color = const Color(0xFF4FC3F7)
      ..strokeWidth = 1.5;
    final solder = Paint()..color = const Color(0xFF4FC3F7);
    for (final (a, b) in drawing.wires) {
      _dashed(canvas, _o(a), _o(b), wire);
      canvas.drawCircle(_o(a), 3, solder);
      canvas.drawCircle(_o(b), 3, solder);
    }
    // LEDs.
    final led = Paint()..color = const Color(0xFFFFD54F);
    final r = math.max(1.5, math.min(4.0, drawing.pitchMm * scale * 0.25));
    for (final p in drawing.leds) {
      canvas.drawCircle(_o(p), r, led);
    }
    // Start of the data line.
    if (drawing.pieces.isNotEmpty) {
      canvas.drawCircle(
          _o(drawing.pieces.first.first),
          7,
          Paint()
            ..color = const Color(0xFF66BB6A)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5);
    }
    // The line being drawn and the rubber band to the mouse.
    final draw = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    if (current.isNotEmpty) {
      if (current.length >= 2) canvas.drawPath(_path(current), draw);
      for (final p in current) {
        canvas.drawCircle(_o(p), 2.5, Paint()..color = const Color(0xFFFFFFFF));
      }
      final h = hover.value;
      if (h != null) _dashed(canvas, _o(current.last), _o(h), draw);
    }
  }

  void _dashed(Canvas c, Offset a, Offset b, Paint p) {
    const dash = 5.0;
    final len = (b - a).distance;
    if (len == 0) return;
    final dir = (b - a) / len;
    for (var s = 0.0; s < len; s += dash * 2) {
      c.drawLine(a + dir * s, a + dir * math.min(len, s + dash), p);
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) => true;
}
