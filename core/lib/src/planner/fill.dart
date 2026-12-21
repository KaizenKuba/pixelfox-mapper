import 'dart:math' as math;

/// How strip is laid in a backlit sign (Mamfred's way): the outline of
/// each cut-out is marked on the back board and strip goes INSIDE it in
/// vertical columns about 3 cm apart, LEDs facing the front, so the light
/// comes out through the cut in the face. A piece too narrow for two
/// columns still gets one, through its middle. The installer may change
/// the spacing; the app only estimates.

typedef _Line = List<math.Point<double>>;

/// Columns every [stepMm] inside the closed lines of [shape] (mm, y down).
///
/// Each piece (an outline with the holes inside it, like an O) is filled on
/// its own, so small pieces far apart are not missed. Pieces go left to
/// right; inside a piece the columns zig-zag (down, up, down...) so it is
/// one strip.
List<_Line> fillColumns(List<_Line> shape, double stepMm) {
  // Only closed outlines can be filled; open strokes are left out.
  final polys = [for (final l in shape) if (l.length >= 4 && l.first.distanceTo(l.last) <= _closeMm) l];
  if (polys.isEmpty || stepMm <= 0) return const [];
  final out = <_Line>[];
  for (final piece in _pieces(polys)) {
    out.addAll(_columns(piece, stepMm));
  }
  return out;
}

/// Metres of strip [fillColumns] needs at [spacingCm].
double fillLengthM(List<_Line> shape, double spacingCm) {
  var mm = 0.0;
  for (final c in fillColumns(shape, spacingCm * 10)) {
    for (var i = 1; i < c.length; i++) {
      mm += c[i].distanceTo(c[i - 1]);
    }
  }
  return mm / 1000;
}

/// Ends this close (mm) count as one point: the line is closed.
const double _closeMm = 0.5;

/// At most this many columns in one piece (a tiny spacing on a big sign).
const int _maxColumns = 2000;

/// Outer outlines with the lines inside them (holes, islands in holes),
/// sorted left to right.
List<List<_Line>> _pieces(List<_Line> polys) {
  final depth = [
    for (var i = 0; i < polys.length; i++)
      [for (var j = 0; j < polys.length; j++) if (j != i && _inside(polys[i].first, polys[j])) j].length
  ];
  final outers = [for (var i = 0; i < polys.length; i++) if (depth[i].isEven) i];
  final pieces = <({double left, List<_Line> lines})>[];
  for (final o in outers) {
    final lines = <_Line>[polys[o]];
    for (var j = 0; j < polys.length; j++) {
      // The holes directly inside this outline.
      if (depth[j] == depth[o] + 1 && _inside(polys[j].first, polys[o])) lines.add(polys[j]);
    }
    pieces.add((left: polys[o].map((p) => p.x).reduce(math.min), lines: lines));
  }
  pieces.sort((a, b) => a.left.compareTo(b.left));
  return [for (final p in pieces) p.lines];
}

List<_Line> _columns(List<_Line> piece, double stepMm) {
  var minX = double.infinity, maxX = -double.infinity;
  for (final p in piece.first) {
    minX = math.min(minX, p.x);
    maxX = math.max(maxX, p.x);
  }
  final w = maxX - minX;
  if (w <= 0) return const [];
  final step = math.max(stepMm, w / _maxColumns);
  final n = math.max(1, (w / step).floor());
  final start = minX + (w - (n - 1) * step) / 2;
  final out = <_Line>[];
  for (var c = 0; c < n; c++) {
    final x = start + c * step;
    final ys = <double>[];
    for (final l in piece) {
      for (var i = 0; i < l.length; i++) {
        final a = l[i], b = l[(i + 1) % l.length];
        if ((a.x > x) != (b.x > x)) ys.add(a.y + (x - a.x) * (b.y - a.y) / (b.x - a.x));
      }
    }
    ys.sort();
    final segs = <_Line>[
      for (var i = 0; i + 1 < ys.length; i += 2)
        if (ys[i + 1] - ys[i] > 1e-6) [math.Point(x, ys[i]), math.Point(x, ys[i + 1])]
    ];
    out.addAll(c.isEven ? segs : [for (final s in segs.reversed) [s[1], s[0]]]);
  }
  return out;
}

/// Even-odd point in polygon.
bool _inside(math.Point<double> p, _Line poly) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i], b = poly[j];
    if ((a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) inside = !inside;
  }
  return inside;
}


/// Which way "Proponer" lays the strips in a piece.
enum StripDirection { vertical, horizontal, best }

/// Strips proposed inside each closed piece of [shape] (mm), the way a
/// backlit sign is built: straight pieces [spacingMm] apart (centre to
/// centre), the whole strip width at least [edgeMm] inside the cut-out,
/// and [endGapMm] free at each end for the solder pad and wire. Pieces
/// shorter than [minLenMm] (one LED) are left out. With
/// [StripDirection.best] each piece gets vertical or horizontal strips,
/// whichever needs fewer pieces (fewer joints); a tie stays vertical.
List<List<math.Point<double>>> autoStrips(
  List<_Line> shape, {
  required double spacingMm,
  double widthMm = 10,
  double edgeMm = 5,
  double endGapMm = 15,
  double minLenMm = 0,
  StripDirection direction = StripDirection.best,
}) {
  final polys = [for (final l in shape) if (l.length >= 4 && l.first.distanceTo(l.last) <= _closeMm) l];
  if (polys.isEmpty || spacingMm <= 0) return const [];
  _Line swap(_Line l) => [for (final p in l) math.Point(p.y, p.x)];
  final out = <_Line>[];
  var down = true;
  for (final piece in _pieces(polys)) {
    List<_Line> along(bool vertical) {
      final src = vertical ? piece : [for (final l in piece) swap(l)];
      final r = _strips(src, spacingMm, widthMm, edgeMm, endGapMm, minLenMm);
      return vertical ? r : [for (final l in r) swap(l)];
    }

    final v = direction == StripDirection.horizontal ? null : along(true);
    final h = direction == StripDirection.vertical ? null : along(false);
    final List<_Line> pick;
    if (v == null || v.isEmpty) {
      pick = h ?? const [];
    } else if (h == null || h.isEmpty) {
      pick = v;
    } else {
      pick = v.length <= h.length ? v : h;
    }
    // One strip: alternate the direction of travel so it zig-zags.
    for (final l in pick) {
      out.add(down ? l : l.reversed.toList());
      down = !down;
    }
  }
  return out;
}

List<_Line> _strips(List<_Line> piece, double step, double w, double edge, double endGap, double minLen) {
  var minX = double.infinity, maxX = -double.infinity;
  for (final p in piece.first) {
    minX = math.min(minX, p.x);
    maxX = math.max(maxX, p.x);
  }
  final side = w / 2 + edge;
  final usable = (maxX - minX) - 2 * side;
  if (usable < 0) return const [];
  final n = math.min(_maxColumns, (usable / step + 1e-9).floor() + 1);
  final start = (minX + maxX) / 2 - (n - 1) * step / 2;
  final out = <_Line>[];
  for (var c = 0; c < n; c++) {
    final x = start + c * step;
    // The whole strip width must be inside: intersect the spans at both
    // sides and the middle.
    var spans = _spansAt(piece, x);
    spans = _intersect(spans, _spansAt(piece, x - side));
    spans = _intersect(spans, _spansAt(piece, x + side));
    for (final s in spans) {
      final a = s.$1 + edge + endGap, b = s.$2 - edge - endGap;
      if (b - a >= math.max(minLen, 1e-6)) out.add([math.Point(x, a), math.Point(x, b)]);
    }
  }
  return out;
}

List<(double, double)> _spansAt(List<_Line> piece, double x) {
  final ys = <double>[];
  for (final l in piece) {
    for (var i = 0; i < l.length; i++) {
      final a = l[i], b = l[(i + 1) % l.length];
      if ((a.x > x) != (b.x > x)) ys.add(a.y + (x - a.x) * (b.y - a.y) / (b.x - a.x));
    }
  }
  ys.sort();
  return [for (var i = 0; i + 1 < ys.length; i += 2) (ys[i], ys[i + 1])];
}

List<(double, double)> _intersect(List<(double, double)> a, List<(double, double)> b) {
  final out = <(double, double)>[];
  for (final p in a) {
    for (final q in b) {
      final lo = math.max(p.$1, q.$1), hi = math.min(p.$2, q.$2);
      if (hi > lo) out.add((lo, hi));
    }
  }
  return out;
}

/// Closed pieces of [shape] with no strip of [runs] inside them: too small
/// for the margin and the room to solder, or simply not drawn yet.
int piecesWithoutStrip(List<_Line> shape, List<_Line> runs) {
  final polys = [for (final l in shape) if (l.length >= 4 && l.first.distanceTo(l.last) <= _closeMm) l];
  // Every vertex and the middle of every segment: a run that crosses two
  // shapes covers both.
  final mids = [
    for (final r in runs) ...[
      ...r,
      for (var i = 1; i < r.length; i++) math.Point((r[i - 1].x + r[i].x) / 2, (r[i - 1].y + r[i].y) / 2),
    ]
  ];
  var n = 0;
  for (final piece in _pieces(polys)) {
    bool inPiece(math.Point<double> p) {
      var inside = false;
      for (final l in piece) {
        if (_inside(p, l)) inside = !inside;
      }
      return inside;
    }

    if (!mids.any(inPiece)) n++;
  }
  return n;
}
