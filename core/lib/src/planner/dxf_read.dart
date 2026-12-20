import 'dart:math' as math;

import 'cut_files.dart' show cutHelperLayers;
import 'svg_measure.dart';

typedef _Pt = math.Point<double>;
typedef _Line = List<math.Point<double>>;

/// Ends closer than this (mm) count as touching when loose lines and arcs
/// are chained into outlines.
const double _joinMm = 0.05;

/// Straight pieces per full circle when arcs become lines.
const int _arcSteps = 72;

/// Most straight pieces one curve may become, so a broken file can't hang
/// the app.
const int _maxSteps = 4096;

/// Points per B-spline drawn from its control points.
const int _splineSteps = 64;

/// Reads an ASCII DXF (Aspire, LightBurn, AutoCAD, Illustrator export) into
/// the same design the SVG import gives: one part per outline, in mm,
/// y down, starting at 0,0. Throws [FormatException] for text that is not
/// a DXF.
SvgDesign readDxf(String text) {
  final pairs = _pairs(text);
  if (!pairs.any((p) => p.code == 0 && p.value == 'SECTION')) {
    throw const FormatException('No es un archivo DXF (ASCII)');
  }
  final warnings = <String>[];
  final (scale, note) = _units(pairs);
  final lines = <_Line>[];
  final loose = <_Line>[];
  var skipped = 0, hiddenCount = 0;

  final hidden = {..._hiddenLayers(pairs), ...cutHelperLayers};
  final ents = _entities(pairs);
  for (var i = 0; i < ents.length; i++) {
    final e = ents[i];
    if (hidden.contains(e.layer)) {
      hiddenCount++;
      if (e.type == 'POLYLINE') i = _skipVertices(ents, i);
      continue;
    }
    try {
      switch (e.type) {
        case 'LINE':
          loose.add([_p(e, 10, 20), _p(e, 11, 21)]);
        case 'ARC':
          loose.add(_mirror(e, _arc(_p(e, 10, 20), e.d(40), e.d(50), e.d(51))));
        case 'CIRCLE':
          lines.add(_mirror(e, _arc(_p(e, 10, 20), e.d(40), 0, 360)));
        case 'ELLIPSE':
          final (pts, full) = _ellipse(e);
          (full ? lines : loose).add(_mirror(e, pts));
        case 'LWPOLYLINE':
          _addPoly(_lwVertices(e), (e.i(70) & 1) == 1, lines, loose, e);
        case 'POLYLINE':
          final verts = <({_Pt p, double bulge})>[];
          while (i + 1 < ents.length && ents[i + 1].type == 'VERTEX') {
            final v = ents[++i];
            // 16 = spline frame point, 64 = polyface mesh vertex: not on the line.
            if ((v.i(70) & (16 | 64)) != 0) continue;
            verts.add((p: _p(v, 10, 20), bulge: v.d(42)));
          }
          if (i + 1 < ents.length && ents[i + 1].type == 'SEQEND') i++;
          _addPoly(verts, (e.i(70) & 1) == 1, lines, loose, e);
        case 'SPLINE':
          final s = _spline(e);
          if (s.length > 1) ((e.i(70) & 1) == 1 ? lines : loose).add(s);
        case 'INSERT' || 'TEXT' || 'MTEXT':
          skipped++;
        default:
          break;
      }
    } on FormatException {
      skipped++;
    }
  }
  if (skipped > 0) {
    warnings.add('$skipped textos, bloques o formas dañadas no se leyeron: '
        'explota los bloques y convierte los textos a curvas antes de exportar.');
  }
  if (hiddenCount > 0) {
    warnings.add('$hiddenCount formas en capas apagadas, congeladas o de ayuda '
        '(${cutHelperLayers.join(', ')}) no se usaron.');
  }
  lines.addAll(_chain(loose, _joinMm / scale));
  lines.removeWhere((l) => l.length < 2);

  final parts = _normalize(lines, scale);
  if (parts.isEmpty) warnings.add('No encontré formas en el DXF.');
  return SvgDesign(parts, warnings, note).sortedLeftToRight();
}

// ------------------------------------------------------------ parsing

class _Pair {
  final int code;
  final String value;
  const _Pair(this.code, this.value);
}

List<_Pair> _pairs(String text) {
  final rows = text.split(RegExp(r'\r\n|\r|\n'));
  final out = <_Pair>[];
  for (var i = 0; i + 1 < rows.length; i += 2) {
    final code = int.tryParse(rows[i].trim());
    if (code == null) return const [];
    out.add(_Pair(code, rows[i + 1].trim()));
  }
  return out;
}

/// A finite number, else a [FormatException] (caught per entity).
double _num(String v) {
  final n = double.tryParse(v);
  if (n == null || !n.isFinite) throw FormatException('Número inválido: $v');
  return n;
}

/// One entity: its type and its group codes in order (codes can repeat).
class _Ent {
  final String type;
  final List<_Pair> codes;
  _Ent(this.type, this.codes);

  String? _raw(int code) {
    for (final c in codes) {
      if (c.code == code) return c.value;
    }
    return null;
  }

  double d(int code, [double fallback = 0]) {
    final v = _raw(code);
    return v == null ? fallback : _num(v);
  }

  int i(int code) => int.tryParse(_raw(code) ?? '') ?? 0;

  List<double> all(int code) => [
        for (final c in codes)
          if (c.code == code) _num(c.value),
      ];

  String get layer => (_raw(8) ?? '0').toUpperCase();

  /// Seen from below (extrusion z = -1): AutoCAD mirrors these in x.
  bool get flipped => d(230, 1) < 0;
}

List<_Ent> _entities(List<_Pair> pairs) {
  final out = <_Ent>[];
  var inEntities = false;
  _Ent? cur;
  for (var k = 0; k < pairs.length; k++) {
    final p = pairs[k];
    if (p.code == 0 && p.value == 'SECTION' && k + 1 < pairs.length && pairs[k + 1].code == 2) {
      inEntities = pairs[k + 1].value == 'ENTITIES';
      cur = null;
      continue;
    }
    if (!inEntities) continue;
    if (p.code == 0) {
      if (p.value == 'ENDSEC') {
        inEntities = false;
        cur = null;
        continue;
      }
      cur = _Ent(p.value, []);
      out.add(cur);
    } else {
      cur?.codes.add(p);
    }
  }
  return out;
}

/// Upper-case names of layers that are turned off (negative colour) or frozen.
Set<String> _hiddenLayers(List<_Pair> pairs) {
  final out = <String>{};
  for (var k = 0; k < pairs.length; k++) {
    if (pairs[k].code != 0 || pairs[k].value != 'LAYER') continue;
    String? name;
    var off = false;
    for (var j = k + 1; j < pairs.length && pairs[j].code != 0; j++) {
      final v = pairs[j].value;
      switch (pairs[j].code) {
        case 2:
          name = v.toUpperCase();
        case 62:
          off = off || (int.tryParse(v) ?? 0) < 0;
        case 70:
          off = off || ((int.tryParse(v) ?? 0) & 1) == 1;
      }
    }
    if (name != null && off) out.add(name);
  }
  return out;
}

/// Index of the last VERTEX or SEQEND that belongs to the POLYLINE at [i].
int _skipVertices(List<_Ent> ents, int i) {
  while (i + 1 < ents.length && (ents[i + 1].type == 'VERTEX' || ents[i + 1].type == 'SEQEND')) {
    i++;
    if (ents[i].type == 'SEQEND') break;
  }
  return i;
}

/// mm per drawing unit from $INSUNITS (default mm, like Aspire).
(double, String) _units(List<_Pair> pairs) {
  for (var k = 0; k + 1 < pairs.length; k++) {
    if (pairs[k].code == 9 && pairs[k].value == r'$INSUNITS') {
      return switch (int.tryParse(pairs[k + 1].value) ?? 4) {
        1 => (25.4, 'in'),
        2 => (304.8, 'ft'),
        5 => (10.0, 'cm'),
        6 => (1000.0, 'm'),
        9 => (0.0254, 'mil'),
        10 => (914.4, 'yd'),
        14 => (100.0, 'dm'),
        _ => (1.0, 'mm'),
      };
    }
  }
  return (1.0, 'mm');
}

_Pt _p(_Ent e, int x, int y) => math.Point(e.d(x), e.d(y));

/// Arcs, circles and polylines are drawn in their own plane: one seen from
/// below (extrusion -z) is mirrored in x.
List<_Pt> _mirror(_Ent e, List<_Pt> pts) => e.flipped ? [for (final p in pts) math.Point(-p.x, p.y)] : pts;

int _stepsFor(double fraction, int min) => (_arcSteps * fraction).ceil().clamp(min, _maxSteps);

// ------------------------------------------------------------ geometry

List<({_Pt p, double bulge})> _lwVertices(_Ent e) {
  final out = <({_Pt p, double bulge})>[];
  double? x;
  for (final c in e.codes) {
    if (c.code == 10) {
      x = _num(c.value);
    } else if (c.code == 20 && x != null) {
      out.add((p: math.Point(x, _num(c.value)), bulge: 0));
      x = null;
    } else if (c.code == 42 && out.isNotEmpty) {
      out[out.length - 1] = (p: out.last.p, bulge: _num(c.value));
    }
  }
  return out;
}

/// Polyline with bulges (arcs between vertices) as points.
void _addPoly(List<({_Pt p, double bulge})> v, bool closed, List<_Line> lines, List<_Line> loose, _Ent e) {
  if (v.length < 2) return;
  final out = <_Pt>[v.first.p];
  final n = closed ? v.length : v.length - 1;
  for (var k = 0; k < n; k++) {
    final a = v[k], b = v[(k + 1) % v.length];
    if (a.bulge.abs() < 1e-9) {
      out.add(b.p);
    } else {
      out.addAll(_bulgeArc(a.p, b.p, a.bulge).skip(1));
    }
  }
  (closed ? lines : loose).add(_mirror(e, out));
}

/// The arc from [a] to [b] with DXF bulge (tan of a quarter of the angle).
List<_Pt> _bulgeArc(_Pt a, _Pt b, double bulge) {
  final theta = 4 * math.atan(bulge);
  final chord = a.distanceTo(b);
  if (chord < 1e-12) return [a, b];
  final r = chord / (2 * math.sin(theta.abs() / 2));
  final mid = math.Point((a.x + b.x) / 2, (a.y + b.y) / 2);
  final h = math.sqrt(math.max(0, r * r - chord * chord / 4));
  // Centre on the left of a→b for a positive (counter-clockwise) bulge
  // under 180°, on the right otherwise.
  final dir = math.Point((b.x - a.x) / chord, (b.y - a.y) / chord);
  final left = math.Point(-dir.y, dir.x);
  final side = (bulge > 0) == (theta.abs() < math.pi) ? 1.0 : -1.0;
  final c = math.Point(mid.x + left.x * h * side, mid.y + left.y * h * side);
  final start = math.atan2(a.y - c.y, a.x - c.x);
  final steps = _stepsFor(theta.abs() / (2 * math.pi), 2);
  return [
    for (var k = 0; k <= steps; k++)
      if (k == steps) b else math.Point(c.x + r * math.cos(start + theta * k / steps), c.y + r * math.sin(start + theta * k / steps)),
  ];
}

/// Counter-clockwise arc in degrees, like DXF ARC.
List<_Pt> _arc(_Pt c, double r, double fromDeg, double toDeg) {
  var sweep = ((toDeg - fromDeg) % 360 + 360) % 360;
  if (sweep == 0) sweep = 360;
  final steps = _stepsFor(sweep / 360, 4);
  final a0 = (fromDeg % 360) * math.pi / 180, a1 = sweep * math.pi / 180;
  return [
    for (var k = 0; k <= steps; k++)
      math.Point(c.x + r * math.cos(a0 + a1 * k / steps), c.y + r * math.sin(a0 + a1 * k / steps)),
  ];
}

/// The ellipse's points and whether it is the whole ellipse.
(List<_Pt>, bool) _ellipse(_Ent e) {
  final c = _p(e, 10, 20), major = _p(e, 11, 21);
  final ratio = e.d(40, 1);
  const turn = 2 * math.pi;
  final t0 = e.d(41) % turn;
  var span = (e.d(42, turn) - e.d(41)) % turn;
  if (span < 1e-9) span = turn;
  final full = (span - turn).abs() < 1e-6;
  final minor = math.Point(-major.y * ratio, major.x * ratio);
  final steps = _stepsFor(span / turn, 8);
  final pts = [
    for (var k = 0; k <= steps; k++)
      () {
        final t = t0 + span * k / steps;
        return math.Point(c.x + major.x * math.cos(t) + minor.x * math.sin(t),
            c.y + major.y * math.cos(t) + minor.y * math.sin(t));
      }(),
  ];
  return (pts, full);
}

/// Fit points when the spline has them, else the B-spline curve from its
/// control points and knots (the control polygon when those don't fit).
List<_Pt> _spline(_Ent e) {
  final fx = e.all(11), fy = e.all(21);
  if (fx.length >= 2 && fx.length == fy.length) {
    return [for (var k = 0; k < fx.length; k++) math.Point(fx[k], fy[k])];
  }
  final cx = e.all(10), cy = e.all(20);
  final knots = e.all(40);
  final deg = e.i(71);
  final n = math.min(cx.length, cy.length);
  if (n < 2) return const [];
  final ctrl = [for (var k = 0; k < n; k++) math.Point(cx[k], cy[k])];
  if (deg < 1 || deg >= n || knots.length != n + deg + 1) return ctrl;
  final lo = knots[deg], hi = knots[n];
  if (!(hi > lo)) return ctrl;
  return [for (var k = 0; k <= _splineSteps; k++) _deBoor(ctrl, knots, deg, lo + (hi - lo) * k / _splineSteps)];
}

_Pt _deBoor(List<_Pt> ctrl, List<double> knots, int deg, double t) {
  var s = deg;
  while (s < ctrl.length - 1 && t >= knots[s + 1]) {
    s++;
  }
  final d = [for (var j = 0; j <= deg; j++) ctrl[j + s - deg]];
  for (var r = 1; r <= deg; r++) {
    for (var j = deg; j >= r; j--) {
      final i = j + s - deg;
      final den = knots[i + deg - r + 1] - knots[i];
      final a = den == 0 ? 0.0 : (t - knots[i]) / den;
      d[j] = math.Point((1 - a) * d[j - 1].x + a * d[j].x, (1 - a) * d[j - 1].y + a * d[j].y);
    }
  }
  return d[deg];
}

/// Joins open pieces whose ends are within [tol] (drawing units) into
/// longer outlines. A line stops growing once it closes on itself. Ends are
/// found through a grid of [tol]-sized cells, so big files stay fast.
List<_Line> _chain(List<_Line> pieces, double tol) {
  final items = [for (final p in pieces) if (p.length > 1) p];
  final used = List.filled(items.length, false);
  final cells = <(int, int), List<int>>{};
  (int, int) cell(_Pt p) => ((p.x / tol).floor(), (p.y / tol).floor());
  for (var k = 0; k < items.length; k++) {
    for (final end in [items[k].first, items[k].last]) {
      (cells[cell(end)] ??= []).add(k);
    }
  }
  bool near(_Pt a, _Pt b) => a.distanceTo(b) <= tol;

  /// An unused piece with an end near [p], or -1.
  int find(_Pt p) {
    final (cx, cy) = cell(p);
    for (var dx = -1; dx <= 1; dx++) {
      for (var dy = -1; dy <= 1; dy++) {
        for (final k in cells[(cx + dx, cy + dy)] ?? const <int>[]) {
          if (!used[k] && (near(p, items[k].first) || near(p, items[k].last))) return k;
        }
      }
    }
    return -1;
  }

  final out = <_Line>[];
  for (var s = 0; s < items.length; s++) {
    if (used[s]) continue;
    used[s] = true;
    final line = [...items[s]];
    bool closed() => line.length > 2 && near(line.first, line.last);
    // Grow at the end, then at the start.
    for (final atEnd in [true, false]) {
      while (!closed()) {
        final tip = atEnd ? line.last : line.first;
        final k = find(tip);
        if (k < 0) break;
        used[k] = true;
        final p = items[k];
        final forward = near(tip, atEnd ? p.first : p.last);
        final piece = forward ? p : p.reversed.toList();
        if (atEnd) {
          line.addAll(piece.skip(1));
        } else {
          line.insertAll(0, piece.take(piece.length - 1));
        }
      }
    }
    out.add(line);
  }
  return out;
}

/// To mm, y down, starting at 0,0; one part per outline.
List<SvgPart> _normalize(List<_Line> lines, double scale) {
  if (lines.isEmpty) return const [];
  var minX = double.infinity, maxY = -double.infinity;
  for (final l in lines) {
    for (final p in l) {
      minX = math.min(minX, p.x);
      maxY = math.max(maxY, p.y);
    }
  }
  return [
    for (var k = 0; k < lines.length; k++)
      SvgPart('Parte ${k + 1}', [
        [for (final p in lines[k]) math.Point((p.x - minX) * scale, (maxY - p.y) * scale)],
      ]),
  ];
}
