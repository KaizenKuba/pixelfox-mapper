import 'dart:math' as math;

import 'layout.dart';

/// Cut / drill files from the sign layout, for the CNC or laser
/// (Vectric Aspire, LightBurn, Illustrator all open SVG and DXF).
///
/// Layers (DXF layers, SVG groups with the same id and colour):
/// - `CORTE` (red): the drawing of every group.
/// - `AGUJEROS` (blue): a round hole for each pixel module (12 mm pixel
///   strings push into the face), only for module groups or when asked.
/// - `RUTA` (green): the path of the strip, LED by LED, a straight jump
///   wire (dashed in SVG) where it goes to the next shape or group, and a
///   circle on the first LED of each group.
/// - `TEXTO` (black): group name and its LED numbers at the start.
/// All in millimetres, 1:1.
class CutOptions {
  /// Hole diameter for pixel modules, mm (0 = no holes).
  final double holeMm;

  /// Holes for every LED, also on strip groups (e.g. a face with a hole
  /// per LED of a strip behind it).
  final bool holesForAll;
  final bool route;
  final bool labels;
  const CutOptions({this.holeMm = 12, this.holesForAll = false, this.route = true, this.labels = true});
}

const _layerColours = {'CORTE': 1, 'AGUJEROS': 5, 'RUTA': 3, 'TEXTO': 7};
const _svgColours = {'CORTE': '#ff0000', 'AGUJEROS': '#0000ff', 'RUTA': '#00a000', 'TEXTO': '#000000'};

class _Holes {
  final List<math.Point<double>> at;
  final double r;
  const _Holes(this.at, this.r);
}

_Holes _holes(SignLayout l, CutOptions o) {
  if (o.holeMm <= 0) return const _Holes([], 0);
  final at = <math.Point<double>>[];
  final seen = <String>{};
  for (final g in l.groups) {
    if (!g.modules && !o.holesForAll) continue;
    for (var i = g.first; i <= g.last && i < l.spots.length; i++) {
      final p = l.spots[i];
      // Copies share spots: one hole each.
      if (p != null && seen.add('${p.x.toStringAsFixed(1)},${p.y.toStringAsFixed(1)}')) at.add(p);
    }
  }
  return _Holes(at, o.holeMm / 2);
}

/// The LEDs of [g] in strip order, cut into runs where the strip jumps
/// (a wire from one shape to the next, longer than 2.5 x the usual step).
List<List<math.Point<double>>> _routeOf(SignLayout l, LayoutGroup g) {
  final pts = <math.Point<double>>[];
  for (var i = g.first; i <= g.last && i < l.spots.length; i++) {
    final p = l.spots[i];
    if (p != null && (pts.isEmpty || pts.last != p)) pts.add(p);
  }
  if (pts.length < 2) return const [];
  final steps = [for (var i = 1; i < pts.length; i++) pts[i].distanceTo(pts[i - 1])]..sort();
  final jump = steps[steps.length ~/ 2] * 2.5;
  final runs = <List<math.Point<double>>>[
    [pts.first]
  ];
  for (var i = 1; i < pts.length; i++) {
    if (pts[i].distanceTo(pts[i - 1]) > jump) {
      runs.add([pts[i]]);
    } else {
      runs.last.add(pts[i]);
    }
  }
  return runs;
}

String _f(double v) => v.toStringAsFixed(2);

/// SVG cut file, 1:1 in millimetres.
String cutSvg(SignLayout l, {CutOptions options = const CutOptions(), String title = ''}) {
  final b = l.bounds;
  final pad = 10.0;
  final w = b.width + 2 * pad, h = b.height + 2 * pad;
  final ox = pad - b.left, oy = pad - b.top;
  String pt(math.Point<double> p) => '${_f(p.x + ox)},${_f(p.y + oy)}';
  final s = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<svg xmlns="http://www.w3.org/2000/svg" width="${_f(w)}mm" height="${_f(h)}mm" '
        'viewBox="0 0 ${_f(w)} ${_f(h)}">')
    ..writeln('<title>${_esc(title.isEmpty ? 'Pixel Fox' : title)}</title>');
  void group(String id, void Function() body, {String fill = 'none', double width = 0.3}) {
    s.writeln('<g id="$id" fill="$fill" stroke="${fill == 'none' ? _svgColours[id] : 'none'}" '
        'stroke-width="$width">');
    body();
    s.writeln('</g>');
  }

  group('CORTE', () {
    for (final d in l.drawings) {
      for (final line in d.shape.where((x) => x.length >= 2)) {
        final closed = line.length > 3 && line.first.distanceTo(line.last) < 0.5;
        s.writeln('<${closed ? 'polygon' : 'polyline'} points="${line.map(pt).join(' ')}"/>');
      }
    }
  });
  final holes = _holes(l, options);
  if (holes.at.isNotEmpty) {
    group('AGUJEROS', () {
      for (final p in holes.at) {
        s.writeln('<circle cx="${_f(p.x + ox)}" cy="${_f(p.y + oy)}" r="${_f(holes.r)}"/>');
      }
    });
  }
  if (options.route) {
    group('RUTA', () {
      math.Point<double>? prevEnd;
      for (final g in l.groups) {
        final runs = _routeOf(l, g);
        for (var k = 0; k < runs.length; k++) {
          final r = runs[k];
          if (prevEnd != null) {
            s.writeln('<line x1="${_f(prevEnd.x + ox)}" y1="${_f(prevEnd.y + oy)}" '
                'x2="${_f(r.first.x + ox)}" y2="${_f(r.first.y + oy)}" stroke-dasharray="4 3" stroke-width="0.25"/>');
          }
          if (r.length >= 2) s.writeln('<polyline points="${r.map(pt).join(' ')}"/>');
          if (k == 0) s.writeln('<circle cx="${_f(r.first.x + ox)}" cy="${_f(r.first.y + oy)}" r="3"/>');
          prevEnd = r.last;
        }
      }
    }, width: 0.5);
  }
  if (options.labels) {
    group('TEXTO', () {
      for (final g in l.groups) {
        final r = _routeOf(l, g);
        if (r.isEmpty) continue;
        final p = r.first.first;
        s.writeln('<text x="${_f(p.x + ox + 4)}" y="${_f(p.y + oy - 4)}" font-family="Arial" font-size="6">'
            '${_esc('${g.name} · LED ${g.first}–${g.last}')}</text>');
      }
    }, fill: '#000000');
  }
  s.writeln('</svg>');
  return s.toString();
}

String _esc(String v) =>
    v.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

/// DXF (R12, ASCII) cut file, millimetres (R12 has no unit field: import
/// as mm), y up as CAD expects.
String cutDxf(SignLayout l, {CutOptions options = const CutOptions()}) {
  final b = l.bounds;
  final top = b.top + b.height;
  // Flip y so the sign is not upside down, origin at the bottom left.
  double x(math.Point<double> p) => p.x - b.left;
  double y(math.Point<double> p) => top - p.y;
  final s = StringBuffer();
  void c(int code, Object v) => s
    ..write(code)
    ..write('\n')
    ..write(v)
    ..write('\n');

  c(0, 'SECTION');
  c(2, 'HEADER');
  c(9, r'$ACADVER');
  c(1, 'AC1009');
  c(0, 'ENDSEC');
  c(0, 'SECTION');
  c(2, 'TABLES');
  c(0, 'TABLE');
  c(2, 'LTYPE');
  c(70, 1);
  c(0, 'LTYPE');
  c(2, 'CONTINUOUS');
  c(70, 0);
  c(3, 'Solid line');
  c(72, 65);
  c(73, 0);
  c(40, 0.0);
  c(0, 'ENDTAB');
  c(0, 'TABLE');
  c(2, 'LAYER');
  c(70, _layerColours.length);
  _layerColours.forEach((name, colour) {
    c(0, 'LAYER');
    c(2, name);
    c(70, 0);
    c(62, colour);
    c(6, 'CONTINUOUS');
  });
  c(0, 'ENDTAB');
  c(0, 'ENDSEC');
  c(0, 'SECTION');
  c(2, 'ENTITIES');
  void poly(String layer, List<math.Point<double>> pts, {bool closed = false}) {
    c(0, 'POLYLINE');
    c(8, layer);
    c(66, 1);
    c(10, 0.0);
    c(20, 0.0);
    c(30, 0.0);
    c(70, closed ? 1 : 0);
    for (final p in pts) {
      c(0, 'VERTEX');
      c(8, layer);
      c(10, _f(x(p)));
      c(20, _f(y(p)));
      c(30, 0.0);
    }
    c(0, 'SEQEND');
    c(8, layer);
  }

  void circle(String layer, math.Point<double> p, double r) {
    c(0, 'CIRCLE');
    c(8, layer);
    c(10, _f(x(p)));
    c(20, _f(y(p)));
    c(30, 0.0);
    c(40, _f(r));
  }

  for (final d in l.drawings) {
    for (final line in d.shape.where((x) => x.length >= 2)) {
      final closed = line.length > 3 && line.first.distanceTo(line.last) < 0.5;
      poly('CORTE', closed ? line.sublist(0, line.length - 1) : line, closed: closed);
    }
  }
  final holes = _holes(l, options);
  for (final p in holes.at) {
    circle('AGUJEROS', p, holes.r);
  }
  if (options.route) {
    math.Point<double>? prevEnd;
    for (final g in l.groups) {
      final runs = _routeOf(l, g);
      for (var k = 0; k < runs.length; k++) {
        final r = runs[k];
        if (prevEnd != null) poly('RUTA', [prevEnd, r.first]);
        if (r.length >= 2) poly('RUTA', r);
        if (k == 0) circle('RUTA', r.first, 3);
        prevEnd = r.last;
      }
    }
  }
  if (options.labels) {
    for (final g in l.groups) {
      final r = _routeOf(l, g);
      if (r.isEmpty) continue;
      final p = r.first.first;
      c(0, 'TEXT');
      c(8, 'TEXTO');
      c(10, _f(x(p) + 4));
      c(20, _f(y(p) + 4));
      c(30, 0.0);
      c(40, 6);
      // R12 text is plain ASCII.
      c(1, '${g.name} LED ${g.first}-${g.last}'.replaceAll(RegExp(r'[^\x20-\x7E]'), '?'));
    }
  }
  c(0, 'ENDSEC');
  c(0, 'EOF');
  return s.toString();
}
