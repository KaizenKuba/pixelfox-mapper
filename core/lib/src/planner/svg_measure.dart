import 'dart:math' as math;

import 'package:xml/xml.dart';

/// Reads a logo / lettering SVG (Illustrator, Vectric Aspire, Inkscape,
/// CorelDRAW) and measures every part: outline length (for strip or neon
/// along the edge) and area (for backlit fill). Each part becomes a
/// group of the plan.
///
/// Parts = the top-level shapes and groups of the drawing (a letter
/// converted to outlines is one compound path = one part). The planner
/// screen lets the user merge, rename and drop parts.

class SvgPart {
  final String name;

  /// Closed or open polylines in millimetres (y down, like the SVG).
  final List<List<math.Point<double>>> lines;

  /// Line colour of each line (same order as [lines]), like "#409a47";
  /// empty when unknown. Sign files use colours for layers: cut, score,
  /// LED shapes...
  final List<String> colors;
  SvgPart(this.name, this.lines, [List<String>? colors]) : colors = colors ?? List.filled(lines.length, '');

  String colorOf(int i) => i < colors.length ? colors[i] : '';

  double get lengthMm {
    var l = 0.0;
    for (final p in lines) {
      for (var i = 1; i < p.length; i++) {
        l += p[i].distanceTo(p[i - 1]);
      }
    }
    return l;
  }

  /// Filled area with holes (even-odd rule), mm².
  double get areaMm2 {
    var a = 0.0;
    for (var i = 0; i < lines.length; i++) {
      final poly = lines[i];
      if (poly.length < 3) continue;
      final ai = _area(poly).abs();
      var depth = 0;
      for (var j = 0; j < lines.length; j++) {
        if (j != i && lines[j].length >= 3 && _inside(poly.first, lines[j])) depth++;
      }
      a += depth.isEven ? ai : -ai;
    }
    return math.max(0, a);
  }

  math.Rectangle<double> get bounds => _bounds(lines);

  SvgPart scaled(double f) => SvgPart(
      name,
      [
        for (final p in lines) [for (final q in p) math.Point(q.x * f, q.y * f)]
      ],
      colors);

  /// Fewer points, same shape within [tolMm] (Douglas-Peucker): smaller
  /// plan and cut files.
  SvgPart simplified(double tolMm) => SvgPart(name, [for (final l in lines) simplifyLine(l, tolMm)], colors);

  SvgPart merged(SvgPart other, String newName) => SvgPart(newName, [...lines, ...other.lines],
      [for (var i = 0; i < lines.length; i++) colorOf(i), for (var i = 0; i < other.lines.length; i++) other.colorOf(i)]);

  /// Only the lines drawn in one of [keep] colours (null when none is left).
  SvgPart? onlyColors(Set<String> keep) {
    final idx = [for (var i = 0; i < lines.length; i++) if (keep.contains(colorOf(i))) i];
    if (idx.isEmpty) return null;
    return SvgPart(name, [for (final i in idx) lines[i]], [for (final i in idx) colorOf(i)]);
  }

  /// Points every [stepMm] along the outlines (LED positions for a map
  /// without scanning).
  List<math.Point<double>> pointsEvery(double stepMm) {
    final out = <math.Point<double>>[];
    if (stepMm <= 0) return out;
    for (final p in lines) {
      var carry = stepMm / 2;
      for (var i = 1; i < p.length; i++) {
        final a = p[i - 1], b = p[i];
        final seg = a.distanceTo(b);
        var at = carry;
        while (at <= seg) {
          final t = seg == 0 ? 0.0 : at / seg;
          out.add(math.Point(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t));
          at += stepMm;
        }
        carry = at - seg;
      }
    }
    return out;
  }
}

class SvgDesign {
  final List<SvgPart> parts;
  final List<String> warnings;

  /// How the size was found ("mm", "px@72"...), for the screen.
  final String unitNote;
  SvgDesign(this.parts, this.warnings, this.unitNote);

  math.Rectangle<double> get bounds => _bounds([for (final p in parts) ...p.lines]);
  double get widthMm => bounds.width;
  double get heightMm => bounds.height;

  /// Same drawing scaled so the whole design is [widthMm] wide.
  SvgDesign withWidth(double widthMm) {
    final w = this.widthMm;
    if (w <= 0) return this;
    final f = widthMm / w;
    return SvgDesign([for (final p in parts) p.scaled(f)], warnings, unitNote);
  }

  /// Joins parts whose boxes overlap (a letter drawn as several
  /// pieces, an outline plus its fill...). Order and names of the first
  /// part of each cluster are kept.
  SvgDesign mergeTouching() {
    final ps = [...parts];
    var changed = true;
    while (changed) {
      changed = false;
      outer:
      for (var i = 0; i < ps.length; i++) {
        for (var j = i + 1; j < ps.length; j++) {
          if (ps[i].bounds.intersects(ps[j].bounds)) {
            ps[i] = ps[i].merged(ps[j], ps[i].name);
            ps.removeAt(j);
            changed = true;
            break outer;
          }
        }
      }
    }
    return SvgDesign(ps, warnings, unitNote).sortedLeftToRight();
  }

  /// Line colours in the drawing with how many lines use each, most used
  /// first.
  List<(String, int)> get colors {
    final n = <String, int>{};
    for (final p in parts) {
      for (var i = 0; i < p.lines.length; i++) {
        n.update(p.colorOf(i), (v) => v + 1, ifAbsent: () => 1);
      }
    }
    return n.entries.map((e) => (e.key, e.value)).toList()..sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$1.compareTo(b.$1));
  }

  /// Only the lines in the [keep] colours (e.g. the score lines that mark
  /// where the LEDs go); parts left empty are dropped.
  SvgDesign onlyColors(Set<String> keep) => SvgDesign(
      _renumber([
        for (final p in parts)
          if (p.onlyColors(keep) case final q?) q
      ]),
      warnings,
      unitNote);

  /// Parts closer than [gapMm] to each other become one group (a logo
  /// drawn as many separate shapes, a word of separate letters).
  SvgDesign groupNear(double gapMm) {
    // Single linkage over the parts' boxes (computed once), union-find.
    final boxes = [for (final p in parts) p.bounds];
    final root = [for (var i = 0; i < parts.length; i++) i];
    int find(int i) => root[i] == i ? i : root[i] = find(root[i]);
    for (var i = 0; i < parts.length; i++) {
      for (var j = i + 1; j < parts.length; j++) {
        if (_boxGap(boxes[i], boxes[j]) <= gapMm) root[find(j)] = find(i);
      }
    }
    final groups = <int, SvgPart>{};
    for (var i = 0; i < parts.length; i++) {
      final r = find(i);
      groups[r] = groups[r]?.merged(parts[i], groups[r]!.name) ?? parts[i];
    }
    return SvgDesign(groups.values.toList(), warnings, unitNote).sortedLeftToRight();
  }

  /// Joins parts [a] and [b] (indexes) into one named [name].
  SvgDesign mergeParts(int a, int b, String name) {
    final ps = [...parts];
    final keep = math.min(a, b), drop = math.max(a, b);
    ps[keep] = ps[keep].merged(ps[drop], name);
    ps.removeAt(drop);
    return SvgDesign(ps, warnings, unitNote);
  }

  /// Parts ordered left to right (then top to bottom), the usual data
  /// order of a sign.
  SvgDesign sortedLeftToRight() {
    final ps = [...parts]..sort((a, b) {
        final ra = a.bounds, rb = b.bounds;
        final rowA = ra.top + ra.height / 2, rowB = rb.top + rb.height / 2;
        // Same row when the centres are within half a part height.
        if ((rowA - rowB).abs() > math.max(ra.height, rb.height) / 2) return rowA.compareTo(rowB);
        return ra.left.compareTo(rb.left);
      });
    return SvgDesign(_renumber(ps), warnings, unitNote);
  }
}

double _boxGap(math.Rectangle<double> a, math.Rectangle<double> b) {
  final dx = math.max(0.0, math.max(a.left - (b.left + b.width), b.left - (a.left + a.width)));
  final dy = math.max(0.0, math.max(a.top - (b.top + b.height), b.top - (a.top + a.height)));
  return math.sqrt(dx * dx + dy * dy);
}

/// Generic names ("Parte 12") follow the order on the sign.
List<SvgPart> _renumber(List<SvgPart> ps) => [
      for (var i = 0; i < ps.length; i++)
        RegExp(r'^Parte \d+$').hasMatch(ps[i].name) ? SvgPart('Parte ${i + 1}', ps[i].lines, ps[i].colors) : ps[i]
    ];

/// Parses SVG text. Throws [FormatException] for text that is not SVG.
SvgDesign readSvg(String text) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(text);
  } catch (e) {
    throw FormatException('SVG: $e');
  }
  final root = doc.rootElement;
  if (root.localName != 'svg') throw const FormatException('No es un archivo SVG');
  final warnings = <String>[];

  // Units: mm per user unit.
  final vb = (root.getAttribute('viewBox') ?? '').trim().split(RegExp(r'[\s,]+')).map(double.tryParse).toList();
  final wAttr = root.getAttribute('width') ?? '';
  var mmPerUnit = 25.4 / 72; // Illustrator: 1 px = 1 pt
  var note = 'px (72 dpi)';
  final m = RegExp(r'^\s*([\d.]+)\s*(mm|cm|in|pt|px)?\s*$').firstMatch(wAttr);
  if (m != null) {
    final w = double.parse(m.group(1)!);
    final unit = m.group(2) ?? 'px';
    final mmW = switch (unit) {
      'mm' => w,
      'cm' => w * 10,
      'in' => w * 25.4,
      'pt' => w * 25.4 / 72,
      _ => w * 25.4 / 72,
    };
    final vbW = vb.length == 4 && vb[2] != null && vb[2]! > 0 ? vb[2]! : w;
    mmPerUnit = mmW / vbW;
    note = unit == 'px' ? 'px (72 dpi)' : unit;
  }

  // Unwrap single wrapper groups (layers).
  var top = root.childElements.where(_drawable).toList();
  while (top.length == 1 && top.first.localName == 'g') {
    final inner = top.first.childElements.where(_drawable).toList();
    if (inner.isEmpty) break;
    top = inner;
  }

  final css = _cssClasses(root);
  final rootT = _Affine.scale(mmPerUnit);
  final parts = <SvgPart>[];
  var n = 0;
  for (final el in top) {
    // Transforms of the unwrapped wrappers.
    var t = rootT;
    final chain = <XmlElement>[];
    for (var p = el.parentElement; p != null && p != root; p = p.parentElement) {
      chain.insert(0, p);
    }
    for (final p in chain) {
      t = t.times(_Affine.parse(p.getAttribute('transform')));
    }
    final lines = <List<math.Point<double>>>[];
    final colors = <String>[];
    var inherited = const <String, String>{};
    for (final p in chain) {
      inherited = _paint(p, css, inherited);
    }
    _collect(el, t, lines, colors, warnings, css, inherited);
    for (var i = lines.length - 1; i >= 0; i--) {
      if (SvgPart('', [lines[i]]).lengthMm < 0.5) {
        lines.removeAt(i);
        colors.removeAt(i);
      }
    }
    if (lines.isEmpty) continue;
    n++;
    final id = el.getAttribute('id') ?? el.getAttribute('inkscape:label') ?? '';
    parts.add(SvgPart(id.isNotEmpty && !RegExp(r'^(path|g|_?x?\d)').hasMatch(id) ? id : 'Parte $n', lines, colors));
  }
  if (parts.isEmpty) warnings.add('No encontré formas. Convierte los textos a contornos antes de exportar.');
  return SvgDesign(parts, warnings.toSet().toList(), note).sortedLeftToRight();
}

bool _drawable(XmlElement e) =>
    const {'g', 'path', 'rect', 'circle', 'ellipse', 'line', 'polyline', 'polygon', 'text', 'use'}.contains(e.localName);

void _collect(XmlElement e, _Affine parent, List<List<math.Point<double>>> out, List<String> colors,
    List<String> warnings, Map<String, Map<String, String>> css, Map<String, String> inherited) {
  final t = parent.times(_Affine.parse(e.getAttribute('transform')));
  final paint = _paint(e, css, inherited);
  switch (e.localName) {
    case 'g':
      for (final c in e.childElements.where(_drawable)) {
        _collect(c, t, out, colors, warnings, css, paint);
      }
    case 'text':
      warnings.add('Hay textos sin convertir: en Illustrator usa "Crear contornos" y exporta de nuevo.');
    case 'use':
      warnings.add('Hay símbolos/clones (<use>): expándelos antes de exportar.');
    default:
      final c = _lineColor(paint);
      for (final poly in _shape(e)) {
        out.add([for (final p in poly) t.apply(p)]);
        colors.add(c);
      }
  }
}

/// `.st6{fill:none;stroke:#C94231}` rules from the `<style>` blocks
/// (Illustrator's way of colouring), by class name.
Map<String, Map<String, String>> _cssClasses(XmlElement root) {
  final out = <String, Map<String, String>>{};
  for (final st in root.findAllElements('style')) {
    final text = st.innerText.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
    for (final m in RegExp(r'([^{}]+)\{([^}]*)\}').allMatches(text)) {
      final props = _decl(m.group(2)!);
      for (final sel in m.group(1)!.split(',')) {
        final c = RegExp(r'^\s*\.([\w-]+)\s*$').firstMatch(sel);
        if (c != null) out.putIfAbsent(c.group(1)!, () => {}).addAll(props);
      }
    }
  }
  return out;
}

Map<String, String> _decl(String s) => {
      for (final d in s.split(';'))
        if (d.contains(':'))
          d.substring(0, d.indexOf(':')).trim().toLowerCase(): d.substring(d.indexOf(':') + 1).replaceAll('!important', '').trim()
    };

/// Fill and stroke of [e]: inherited, then its attributes, CSS classes and
/// inline style (the later wins, as in a browser). `inherit` keeps the
/// parent's value.
Map<String, String> _paint(XmlElement e, Map<String, Map<String, String>> css, Map<String, String> inherited) {
  final out = {...inherited};
  void put(String k, String? v) {
    if (v == null || v.trim().toLowerCase() == 'inherit') return;
    out[k] = v;
  }

  for (final k in const ['fill', 'stroke']) {
    put(k, e.getAttribute(k));
  }
  for (final c in (e.getAttribute('class') ?? '').split(RegExp(r'\s+'))) {
    final p = css[c];
    if (p == null) continue;
    for (final k in const ['fill', 'stroke']) {
      put(k, p[k]);
    }
  }
  final st = _decl(e.getAttribute('style') ?? '');
  for (final k in const ['fill', 'stroke']) {
    put(k, st[k]);
  }
  return out;
}

/// The colour a line is drawn in: its stroke, or its fill when it has no
/// stroke, as lowercase `#rrggbb` ('' when none).
String _lineColor(Map<String, String> paint) {
  final s = _normColor(paint['stroke']);
  return s.isNotEmpty ? s : _normColor(paint['fill']);
}

const _named = {
  'black': '#000000', 'white': '#ffffff', 'red': '#ff0000', 'green': '#008000', 'blue': '#0000ff', 'lime': '#00ff00',
  'yellow': '#ffff00', 'cyan': '#00ffff', 'aqua': '#00ffff', 'magenta': '#ff00ff', 'fuchsia': '#ff00ff',
  'orange': '#ffa500', 'purple': '#800080', 'gray': '#808080', 'grey': '#808080', 'silver': '#c0c0c0',
  'maroon': '#800000', 'olive': '#808000', 'navy': '#000080', 'teal': '#008080', 'brown': '#a52a2a', 'pink': '#ffc0cb',
};

/// Any SVG colour as lowercase `#rrggbb`; '' for none, gradients,
/// currentColor or anything not understood.
String _normColor(String? v) {
  final c = (v ?? '').trim().toLowerCase();
  if (c.isEmpty || c == 'none' || c == 'transparent' || c == 'currentcolor' || c.startsWith('url(')) return '';
  String hex2(int x) => x.clamp(0, 255).toRadixString(16).padLeft(2, '0');
  final h3 = RegExp(r'^#([0-9a-f]{3})[0-9a-f]?$').firstMatch(c);
  if (h3 != null) return '#${h3.group(1)!.split('').map((x) => '$x$x').join()}';
  final h6 = RegExp(r'^#([0-9a-f]{6})(?:[0-9a-f]{2})?$').firstMatch(c);
  if (h6 != null) return '#${h6.group(1)}';
  final rgb = RegExp(r'^rgba?\(([^)]*)\)$').firstMatch(c);
  if (rgb != null) {
    final parts = rgb.group(1)!.split(RegExp(r'[\s,/]+')).where((x) => x.isNotEmpty).take(3).toList();
    if (parts.length < 3) return '';
    final ch = [
      for (final x in parts)
        x.endsWith('%') ? ((double.tryParse(x.substring(0, x.length - 1)) ?? 0) * 2.55).round() : (double.tryParse(x) ?? 0).round()
    ];
    return '#${ch.map(hex2).join()}';
  }
  return _named[c] ?? '';
}

double _a(XmlElement e, String name) => double.tryParse((e.getAttribute(name) ?? '0').replaceAll(RegExp(r'[a-z%]+$'), '')) ?? 0;

List<List<math.Point<double>>> _shape(XmlElement e) {
  switch (e.localName) {
    case 'rect':
      final x = _a(e, 'x'), y = _a(e, 'y'), w = _a(e, 'width'), h = _a(e, 'height');
      if (w <= 0 || h <= 0) return const [];
      return [
        [math.Point(x, y), math.Point(x + w, y), math.Point(x + w, y + h), math.Point(x, y + h), math.Point(x, y)]
      ];
    case 'circle':
      return [_ellipse(_a(e, 'cx'), _a(e, 'cy'), _a(e, 'r'), _a(e, 'r'))];
    case 'ellipse':
      return [_ellipse(_a(e, 'cx'), _a(e, 'cy'), _a(e, 'rx'), _a(e, 'ry'))];
    case 'line':
      return [
        [math.Point(_a(e, 'x1'), _a(e, 'y1')), math.Point(_a(e, 'x2'), _a(e, 'y2'))]
      ];
    case 'polyline':
    case 'polygon':
      final nums = _numbers(e.getAttribute('points') ?? '');
      final pts = [for (var i = 0; i + 1 < nums.length; i += 2) math.Point(nums[i], nums[i + 1])];
      if (e.localName == 'polygon' && pts.isNotEmpty) pts.add(pts.first);
      return pts.length >= 2 ? [pts] : const [];
    case 'path':
      return parsePathData(e.getAttribute('d') ?? '');
  }
  return const [];
}

List<math.Point<double>> _ellipse(double cx, double cy, double rx, double ry) {
  if (rx <= 0 || ry <= 0) return const [];
  const n = 72;
  return [for (var i = 0; i <= n; i++) math.Point(cx + rx * math.cos(2 * math.pi * i / n), cy + ry * math.sin(2 * math.pi * i / n))];
}

List<double> _numbers(String s) =>
    [for (final m in RegExp(r'[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?').allMatches(s)) double.parse(m.group(0)!)];

/// SVG path data to polylines (curves and arcs flattened).
List<List<math.Point<double>>> parsePathData(String d) {
  final tokens = RegExp(r'[MmLlHhVvCcSsQqTtAaZz]|[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?').allMatches(d).map((m) => m.group(0)!).toList();
  final out = <List<math.Point<double>>>[];
  var cur = <math.Point<double>>[];
  var p = const math.Point<double>(0, 0);
  var start = p;
  math.Point<double>? lastCtrl;
  var lastCmd = '';
  var i = 0;
  String? cmd;
  bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
  double next() => double.parse(tokens[i++]);
  // Arc flags can be written without separators ("a10 10 0 0110 10").
  double flag() {
    final t = tokens[i];
    if (t.length > 1 && (t[0] == '0' || t[0] == '1')) {
      tokens[i] = t.substring(1);
      return t[0] == '1' ? 1 : 0;
    }
    i++;
    return double.parse(t);
  }

  void lineTo(math.Point<double> q) {
    if (cur.isEmpty) cur.add(p);
    cur.add(q);
    p = q;
  }

  void flush() {
    if (cur.length >= 2) out.add(cur);
    cur = [];
  }

  while (i < tokens.length) {
    final before = i;
    if (isCmd(tokens[i])) {
      cmd = tokens[i++];
    } else if (cmd == null) {
      i++;
      continue;
    }
    final c = cmd;
    final rel = c == c.toLowerCase();
    math.Point<double> pt(double x, double y) => rel ? math.Point(p.x + x, p.y + y) : math.Point(x, y);
    try {
      switch (c.toUpperCase()) {
        case 'M':
          flush();
          p = pt(next(), next());
          start = p;
          cur = [p];
          cmd = rel ? 'l' : 'L'; // following pairs are lines
        case 'L':
          lineTo(pt(next(), next()));
        case 'H':
          final x = next();
          lineTo(math.Point(rel ? p.x + x : x, p.y));
        case 'V':
          final y = next();
          lineTo(math.Point(p.x, rel ? p.y + y : y));
        case 'C':
          final c1 = pt(next(), next()), c2 = pt(next(), next()), e = pt(next(), next());
          _cubic(p, c1, c2, e, lineTo);
          lastCtrl = c2;
        case 'S':
          final c1 = (lastCmd == 'C' || lastCmd == 'S') && lastCtrl != null
              ? math.Point(2 * p.x - lastCtrl.x, 2 * p.y - lastCtrl.y)
              : p;
          final c2 = pt(next(), next()), e = pt(next(), next());
          _cubic(p, c1, c2, e, lineTo);
          lastCtrl = c2;
        case 'Q':
          final c1 = pt(next(), next()), e = pt(next(), next());
          _quad(p, c1, e, lineTo);
          lastCtrl = c1;
        case 'T':
          final c1 = (lastCmd == 'Q' || lastCmd == 'T') && lastCtrl != null
              ? math.Point(2 * p.x - lastCtrl.x, 2 * p.y - lastCtrl.y)
              : p;
          final e = pt(next(), next());
          _quad(p, c1, e, lineTo);
          lastCtrl = c1;
        case 'A':
          final rx = next(), ry = next(), rot = next();
          final large = flag(), sweep = flag();
          final e = pt(next(), next());
          _arc(p, rx, ry, rot, large != 0, sweep != 0, e, lineTo);
        case 'Z':
          if (cur.isNotEmpty && cur.last != start) cur.add(start);
          p = start;
          flush();
          cur = [];
          // Numbers right after Z are invalid: skip them.
          if (i < tokens.length && !isCmd(tokens[i])) cmd = null;
      }
    } on RangeError {
      break;
    } on FormatException {
      break;
    }
    lastCmd = c.toUpperCase();
    if (i == before) i++; // never loop on a token that reads nothing
  }
  flush();
  return out;
}

void _cubic(math.Point<double> a, math.Point<double> b, math.Point<double> c, math.Point<double> d,
    void Function(math.Point<double>) line) {
  final len = a.distanceTo(b) + b.distanceTo(c) + c.distanceTo(d);
  final n = (len / 2).clamp(4, 64).round();
  for (var k = 1; k <= n; k++) {
    final t = k / n, u = 1 - t;
    line(math.Point(u * u * u * a.x + 3 * u * u * t * b.x + 3 * u * t * t * c.x + t * t * t * d.x,
        u * u * u * a.y + 3 * u * u * t * b.y + 3 * u * t * t * c.y + t * t * t * d.y));
  }
}

void _quad(math.Point<double> a, math.Point<double> b, math.Point<double> c, void Function(math.Point<double>) line) {
  final len = a.distanceTo(b) + b.distanceTo(c);
  final n = (len / 2).clamp(4, 64).round();
  for (var k = 1; k <= n; k++) {
    final t = k / n, u = 1 - t;
    line(math.Point(u * u * a.x + 2 * u * t * b.x + t * t * c.x, u * u * a.y + 2 * u * t * b.y + t * t * c.y));
  }
}

/// Endpoint arc (SVG spec F.6.5) flattened.
void _arc(math.Point<double> p1, double rx, double ry, double rotDeg, bool large, bool sweep, math.Point<double> p2,
    void Function(math.Point<double>) line) {
  if (rx == 0 || ry == 0 || p1 == p2) {
    line(p2);
    return;
  }
  rx = rx.abs();
  ry = ry.abs();
  final phi = rotDeg * math.pi / 180;
  final cosP = math.cos(phi), sinP = math.sin(phi);
  final dx = (p1.x - p2.x) / 2, dy = (p1.y - p2.y) / 2;
  final x1 = cosP * dx + sinP * dy, y1 = -sinP * dx + cosP * dy;
  final lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry);
  if (lambda > 1) {
    rx *= math.sqrt(lambda);
    ry *= math.sqrt(lambda);
  }
  final num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1;
  final den = rx * rx * y1 * y1 + ry * ry * x1 * x1;
  var coef = den == 0 ? 0.0 : math.sqrt(math.max(0, num / den));
  if (large == sweep) coef = -coef;
  final cx1 = coef * rx * y1 / ry, cy1 = -coef * ry * x1 / rx;
  final cx = cosP * cx1 - sinP * cy1 + (p1.x + p2.x) / 2;
  final cy = sinP * cx1 + cosP * cy1 + (p1.y + p2.y) / 2;
  double ang(double ux, double uy, double vx, double vy) {
    final a = math.atan2(ux * vy - uy * vx, ux * vx + uy * vy);
    return a;
  }

  final t1 = ang(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry);
  var dt = ang((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry);
  if (!sweep && dt > 0) dt -= 2 * math.pi;
  if (sweep && dt < 0) dt += 2 * math.pi;
  final n = (dt.abs() / (math.pi / 36)).ceil().clamp(2, 144);
  for (var k = 1; k <= n; k++) {
    final t = t1 + dt * k / n;
    final x = rx * math.cos(t), y = ry * math.sin(t);
    line(math.Point(cosP * x - sinP * y + cx, sinP * x + cosP * y + cy));
  }
}

/// 2D affine transform [a c e; b d f].
class _Affine {
  final double a, b, c, d, e, f;
  const _Affine(this.a, this.b, this.c, this.d, this.e, this.f);
  static const identity = _Affine(1, 0, 0, 1, 0, 0);
  factory _Affine.scale(double s, [double? sy]) => _Affine(s, 0, 0, sy ?? s, 0, 0);

  _Affine times(_Affine o) => _Affine(
        a * o.a + c * o.b,
        b * o.a + d * o.b,
        a * o.c + c * o.d,
        b * o.c + d * o.d,
        a * o.e + c * o.f + e,
        b * o.e + d * o.f + f,
      );

  math.Point<double> apply(math.Point<double> p) => math.Point(a * p.x + c * p.y + e, b * p.x + d * p.y + f);

  static _Affine parse(String? s) {
    if (s == null || s.trim().isEmpty) return identity;
    var t = identity;
    for (final m in RegExp(r'(matrix|translate|scale|rotate|skewX|skewY)\s*\(([^)]*)\)').allMatches(s)) {
      final v = _numbers(m.group(2)!);
      double at(int i, [double d = 0]) => i < v.length ? v[i] : d;
      final next = switch (m.group(1)) {
        'matrix' => _Affine(at(0, 1), at(1), at(2), at(3, 1), at(4), at(5)),
        'translate' => _Affine(1, 0, 0, 1, at(0), at(1)),
        'scale' => _Affine(at(0, 1), 0, 0, v.length > 1 ? v[1] : at(0, 1), 0, 0),
        'rotate' => () {
            final r = at(0) * math.pi / 180;
            final rot = _Affine(math.cos(r), math.sin(r), -math.sin(r), math.cos(r), 0, 0);
            if (v.length >= 3) {
              return _Affine(1, 0, 0, 1, v[1], v[2]).times(rot).times(_Affine(1, 0, 0, 1, -v[1], -v[2]));
            }
            return rot;
          }(),
        'skewX' => _Affine(1, 0, math.tan(at(0) * math.pi / 180), 1, 0, 0),
        'skewY' => _Affine(1, math.tan(at(0) * math.pi / 180), 0, 1, 0, 0),
        _ => identity,
      };
      t = t.times(next);
    }
    return t;
  }
}

/// Douglas-Peucker: drops points closer than [tol] to the line between
/// their neighbours. Keeps the first and last point.
List<math.Point<double>> simplifyLine(List<math.Point<double>> l, double tol) {
  if (l.length < 3 || tol <= 0) return l;
  final keep = List<bool>.filled(l.length, false);
  keep[0] = keep[l.length - 1] = true;
  final stack = <(int, int)>[(0, l.length - 1)];
  while (stack.isNotEmpty) {
    final (a, b) = stack.removeLast();
    var best = -1.0, at = -1;
    for (var i = a + 1; i < b; i++) {
      final d = _segDist(l[i], l[a], l[b]);
      if (d > best) {
        best = d;
        at = i;
      }
    }
    if (at >= 0 && best > tol) {
      keep[at] = true;
      stack
        ..add((a, at))
        ..add((at, b));
    }
  }
  return [for (var i = 0; i < l.length; i++) if (keep[i]) l[i]];
}

double _segDist(math.Point<double> p, math.Point<double> a, math.Point<double> b) {
  final dx = b.x - a.x, dy = b.y - a.y;
  final len2 = dx * dx + dy * dy;
  if (len2 == 0) return p.distanceTo(a);
  final t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / len2).clamp(0.0, 1.0);
  return p.distanceTo(math.Point(a.x + dx * t, a.y + dy * t));
}

double _area(List<math.Point<double>> p) {
  var s = 0.0;
  for (var i = 0; i < p.length; i++) {
    final a = p[i], b = p[(i + 1) % p.length];
    s += a.x * b.y - b.x * a.y;
  }
  return s / 2;
}

bool _inside(math.Point<double> q, List<math.Point<double>> poly) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i], b = poly[j];
    if ((a.y > q.y) != (b.y > q.y) && q.x < (b.x - a.x) * (q.y - a.y) / (b.y - a.y) + a.x) inside = !inside;
  }
  return inside;
}

math.Rectangle<double> _bounds(List<List<math.Point<double>>> lines) {
  var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
  for (final l in lines) {
    for (final p in l) {
      minX = math.min(minX, p.x);
      minY = math.min(minY, p.y);
      maxX = math.max(maxX, p.x);
      maxY = math.max(maxY, p.y);
    }
  }
  if (minX == double.infinity) return const math.Rectangle(0, 0, 0, 0);
  return math.Rectangle(minX, minY, maxX - minX, maxY - minY);
}
