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
  var skipped = 0;

  final hidden = {..._hiddenLayers(pairs), ...cutHelperLayers};
  final ents = _entities(pairs);
  for (var i = 0; i < ents.length; i++) {
    final e = ents[i];
    if (hidden.contains(e.layer)) {
      if (e.type == 'POLYLINE') i = _skipVertices(ents, i);
      continue;
    }
    switch (e.type) {
      case 'LINE':
        loose.add([_p(e, 10, 20), _p(e, 11, 21)]);
      case 'ARC':
        loose.add(_arc(_p(e, 10, 20), e.d(40), e.d(50), e.d(51)));
      case 'CIRCLE':
        lines.add(_arc(_p(e, 10, 20), e.d(40), 0, 360));
      case 'ELLIPSE':
        lines.add(_ellipse(e));
      case 'LWPOLYLINE':
        _addPoly(_lwVertices(e), (e.i(70) & 1) == 1, lines, loose);
      case 'POLYLINE':
        final verts = <({_Pt p, double bulge})>[];
        while (i + 1 < ents.length && ents[i + 1].type == 'VERTEX') {
          final v = ents[++i];
          verts.add((p: _p(v, 10, 20), bulge: v.d(42)));
        }
        if (i + 1 < ents.length && ents[i + 1].type == 'SEQEND') i++;
        _addPoly(verts, (e.i(70) & 1) == 1, lines, loose);
      case 'SPLINE':
        final s = _spline(e);
        if (s.length > 1) ((e.i(70) & 1) == 1 ? lines : loose).add(s);
      case 'INSERT' || 'TEXT' || 'MTEXT' || 'HATCH' || 'DIMENSION':
        skipped++;
      default:
        break;
    }
  }
  if (skipped > 0) {
    warnings.add('$skipped textos, bloques o rellenos no se leyeron: '
        'explota los bloques y convierte los textos a curvas antes de exportar.');
  }
  lines.addAll(_chain(loose));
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
  final rows = text.split(RegExp(r'\r?\n'));
  final out = <_Pair>[];
  for (var i = 0; i + 1 < rows.length; i += 2) {
    final code = int.tryParse(rows[i].trim());
    if (code == null) return const [];
    out.add(_Pair(code, rows[i + 1].trim()));
  }
  return out;
}

/// One entity: its type and its group codes in order (codes can repeat).
class _Ent {
  final String type;
  final List<_Pair> codes;
  _Ent(this.type, this.codes);

  double d(int code, [double fallback = 0]) {
    for (final c in codes) {
      if (c.code == code) return double.tryParse(c.value) ?? fallback;
    }
    return fallback;
  }

  int i(int code) => d(code).round();

  String get layer {
    for (final c in codes) {
      if (c.code == 8) return c.value;
    }
    return '0';
  }

  List<double> all(int code) => [
        for (final c in codes)
          if (c.code == code) double.tryParse(c.value) ?? 0,
      ];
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

/// Names of layers that are turned off (negative colour) or frozen.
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
          name = v;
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
        _ => (1.0, 'mm'),
      };
    }
  }
  return (1.0, 'mm');
}

_Pt _p(_Ent e, int x, int y) => math.Point(e.d(x), e.d(y));

// ------------------------------------------------------------ geometry

List<({_Pt p, double bulge})> _lwVertices(_Ent e) {
  final out = <({_Pt p, double bulge})>[];
  double? x;
  for (final c in e.codes) {
    final v = double.tryParse(c.value) ?? 0;
    if (c.code == 10) {
      x = v;
    } else if (c.code == 20 && x != null) {
      out.add((p: math.Point(x, v), bulge: 0));
      x = null;
    } else if (c.code == 42 && out.isNotEmpty) {
      out[out.length - 1] = (p: out.last.p, bulge: v);
    }
  }
  return out;
}

/// Polyline with bulges (arcs between vertices) as points.
void _addPoly(List<({_Pt p, double bulge})> v, bool closed, List<_Line> lines, List<_Line> loose) {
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
  (closed ? lines : loose).add(out);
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
  final steps = math.max(2, (_arcSteps * theta.abs() / (2 * math.pi)).ceil());
  return [
    for (var k = 0; k <= steps; k++)
      if (k == steps) b else math.Point(c.x + r * math.cos(start + theta * k / steps), c.y + r * math.sin(start + theta * k / steps)),
  ];
}

/// Counter-clockwise arc in degrees, like DXF ARC.
List<_Pt> _arc(_Pt c, double r, double fromDeg, double toDeg) {
  var sweep = toDeg - fromDeg;
  while (sweep <= 0) {
    sweep += 360;
  }
  final steps = math.max(4, (_arcSteps * sweep / 360).ceil());
  final a0 = fromDeg * math.pi / 180, a1 = sweep * math.pi / 180;
  return [
    for (var k = 0; k <= steps; k++)
      math.Point(c.x + r * math.cos(a0 + a1 * k / steps), c.y + r * math.sin(a0 + a1 * k / steps)),
  ];
}

List<_Pt> _ellipse(_Ent e) {
  final c = _p(e, 10, 20), major = _p(e, 11, 21);
  final ratio = e.d(40, 1);
  var t0 = e.d(41), t1 = e.d(42, 2 * math.pi);
  if (t1 <= t0) t1 += 2 * math.pi;
  final minor = math.Point(-major.y * ratio, major.x * ratio);
  final steps = math.max(8, (_arcSteps * (t1 - t0) / (2 * math.pi)).ceil());
  return [
    for (var k = 0; k <= steps; k++)
      () {
        final t = t0 + (t1 - t0) * k / steps;
        return math.Point(c.x + major.x * math.cos(t) + minor.x * math.sin(t),
            c.y + major.y * math.cos(t) + minor.y * math.sin(t));
      }(),
  ];
}

/// Fit points when the spline has them, else the B-spline curve from its
/// control points and knots.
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
  if (deg < 1 || knots.length != n + deg + 1) return ctrl;
  final lo = knots[deg], hi = knots[n];
  const steps = 64;
  return [for (var k = 0; k <= steps; k++) _deBoor(ctrl, knots, deg, lo + (hi - lo) * k / steps)];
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

/// Joins open pieces whose ends touch into longer outlines.
List<_Line> _chain(List<_Line> pieces) {
  final left = [for (final p in pieces) if (p.length > 1) [...p]];
  final out = <_Line>[];
  bool near(_Pt a, _Pt b) => a.distanceTo(b) <= _joinMm;
  while (left.isNotEmpty) {
    final line = left.removeLast();
    var grew = true;
    while (grew) {
      grew = false;
      for (var k = 0; k < left.length; k++) {
        final p = left[k];
        if (near(line.last, p.first)) {
          line.addAll(p.skip(1));
        } else if (near(line.last, p.last)) {
          line.addAll(p.reversed.skip(1));
        } else if (near(line.first, p.last)) {
          line.insertAll(0, p.take(p.length - 1));
        } else if (near(line.first, p.first)) {
          line.insertAll(0, p.reversed.take(p.length - 1));
        } else {
          continue;
        }
        left.removeAt(k);
        grew = true;
        break;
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
