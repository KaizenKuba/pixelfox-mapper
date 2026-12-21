import 'dart:math' as math;

import 'skeleton.dart';
import 'strip_draw.dart';

/// How strip is laid in a backlit sign (Mamfred's way): the outline of
/// each cut-out is marked on the back board and strip goes INSIDE it in
/// vertical columns about 3 cm apart, LEDs facing the front, so the light
/// comes out through the cut in the face. A piece too narrow for two
/// columns still gets one, through its middle. The installer may change
/// the spacing; the app only estimates.

typedef _Pt = math.Point<double>;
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
enum StripDirection {
  vertical,
  horizontal,

  /// Per piece: one strip down the middle of a narrow piece (a letter
  /// stroke, a thin triangle), parallel strips along a wide one.
  best,

  /// Parallel strips along the long side of each piece, at any angle.
  along,

  /// One strip down the middle of each piece (follows letter strokes).
  centre,
}

/// Strips proposed inside each closed piece of [shape] (mm), the way a
/// backlit sign is built: straight pieces [spacingMm] apart (centre to
/// centre), the whole strip width at least [edgeMm] inside the cut-out.
/// [endGapMm] is the room to solder where one strip is cut inside a shape
/// (the opening of a ring, two branches meeting); a strip end against
/// the cut-out (or against a hole, in the vertical and horizontal modes)
/// only keeps [edgeMm]: the wire runs behind it. Pieces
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

    if (direction == StripDirection.best || direction == StripDirection.along || direction == StripDirection.centre) {
      out.addAll(_shaped(piece, direction, spacingMm, widthMm, edgeMm, endGapMm, minLenMm));
      continue;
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
  // Strips that follow the shapes: chain them for the least wire.
  return direction == StripDirection.vertical || direction == StripDirection.horizontal ? out : orderRuns(out);
}

/// Strips for one piece that follow its shape: down the middle when only
/// one strip fits across, else parallel along its long side.
List<_Line> _shaped(List<_Line> piece, StripDirection dir, double step, double w, double edge, double endGap, double minLen) {
  final c = centreLines(piece);
  final narrow = 2 * c.maxRadius <= step + w + 2 * edge;
  final useCentre = dir == StripDirection.centre || (dir == StripDirection.best && narrow);
  // A stroke thinner than the raster gives no centre line: use strips.
  if (useCentre && c.lines.isNotEmpty) {
    final out = <_Line>[];
    final ends = [for (final l in c.lines) ...[l.first, l.last]];
    for (final l in c.lines) {
      final loop = l.length > 3 && l.first.distanceTo(l.last) < 3 * w;
      var line = l;
      if (loop) {
        // A ring (the O): open it, leaving room to solder the two ends.
        line = _cut(line, 2 * endGap + w, 0) ?? const [];
      } else {
        bool free(_Pt p) => ends.where((q) => q.distanceTo(p) < w).length <= 1;
        final f0 = free(l.first), f1 = free(l.last);
        line = _reach(line, piece, f0 ? edge : edge + endGap, atEnd: false, free: f0);
        line = _reach(line, piece, f1 ? edge : edge + endGap, atEnd: true, free: f1);
      }
      if (line.length >= 2 && _len(line) >= math.max(minLen, 1e-6)) out.add(line);
    }
    return out;
  }
  // Wide piece: turn it so its long side is vertical, lay columns, turn back.
  final a = _longAxisAngle(piece[0]);
  final rot = [for (final l in piece) _rotate(l, math.pi / 2 - a)];
  final cols = _strips(rot, step, w, edge, endGap, minLen);
  return [for (var i = 0; i < cols.length; i++) _rotate(i.isEven ? cols[i] : cols[i].reversed.toList(), a - math.pi / 2)];
}

/// Angle (radians) of the long side of the smallest box around [poly].
double _longAxisAngle(_Line outline) {
  // Only the convex hull's edges can carry the smallest box.
  final poly = _hull(outline);
  var best = double.infinity, angle = 0.0;
  for (var i = 0; i + 1 < poly.length; i++) {
    final e = math.atan2(poly[i + 1].y - poly[i].y, poly[i + 1].x - poly[i].x);
    final r = _rotate(poly, -e);
    var x0 = double.infinity, x1 = -double.infinity, y0 = double.infinity, y1 = -double.infinity;
    for (final p in r) {
      x0 = math.min(x0, p.x);
      x1 = math.max(x1, p.x);
      y0 = math.min(y0, p.y);
      y1 = math.max(y1, p.y);
    }
    final area = (x1 - x0) * (y1 - y0);
    if (area < best - 1e-9) {
      best = area;
      angle = (x1 - x0) >= (y1 - y0) ? e : e + math.pi / 2;
    }
  }
  return angle;
}

/// Convex hull (monotone chain), closed.
_Line _hull(_Line pts) {
  final p = [...pts]..sort((a, b) => a.x != b.x ? a.x.compareTo(b.x) : a.y.compareTo(b.y));
  if (p.length < 3) return p;
  double cross(_Pt o, _Pt a, _Pt b) => (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
  final lower = <_Pt>[], upper = <_Pt>[];
  for (final q in p) {
    while (lower.length >= 2 && cross(lower[lower.length - 2], lower.last, q) <= 0) {
      lower.removeLast();
    }
    lower.add(q);
  }
  for (final q in p.reversed) {
    while (upper.length >= 2 && cross(upper[upper.length - 2], upper.last, q) <= 0) {
      upper.removeLast();
    }
    upper.add(q);
  }
  return [...lower, ...upper.skip(1)];
}

_Line _rotate(_Line l, double a) {
  final c = math.cos(a), s = math.sin(a);
  return [for (final p in l) math.Point(p.x * c - p.y * s, p.x * s + p.y * c)];
}

double _len(_Line l) {
  var s = 0.0;
  for (var i = 1; i < l.length; i++) {
    s += l[i].distanceTo(l[i - 1]);
  }
  return s;
}

/// [l] with [a] mm cut off the start and [b] mm off the end (null when
/// nothing is left).
_Line? _cut(_Line l, double a, double b) {
  final len = _len(l);
  if (len - a - b <= 1e-6) return null;
  final out = <_Pt>[];
  var done = 0.0;
  for (var i = 1; i < l.length; i++) {
    final s0 = l[i - 1], s1 = l[i];
    final seg = s0.distanceTo(s1);
    _Pt at(double d) {
      final t = seg == 0 ? 0.0 : (d - done) / seg;
      return math.Point(s0.x + (s1.x - s0.x) * t, s0.y + (s1.y - s0.y) * t);
    }

    final lo = math.max(a, done), hi = math.min(len - b, done + seg);
    if (hi >= lo) {
      if (out.isEmpty) out.add(at(lo));
      out.add(at(hi));
    }
    done += seg;
  }
  return out.length >= 2 ? out : null;
}

/// Moves one end of a centre line so it stops [keep] mm before the
/// outline: a free end is pushed out towards the tip of the shape, an end
/// at a junction is pulled back to leave room to solder.
_Line _reach(_Line l, List<_Line> piece, double keep, {required bool atEnd, required bool free}) {
  if (l.length < 2) return l;
  final line = atEnd ? l : l.reversed.toList();
  final end = line.last, before = line[line.length - 2];
  final d = end.distanceTo(before);
  if (d <= 0) return l;
  final dir = math.Point((end.x - before.x) / d, (end.y - before.y) / d);
  var room = keep;
  if (free) {
    final hit = _rayHit(end, dir, piece);
    room = hit.isFinite ? keep - hit : keep;
  }
  _Line out;
  if (room < 0) {
    out = [...line.sublist(0, line.length - 1), math.Point(end.x - dir.x * room, end.y - dir.y * room)];
  } else {
    out = _cut(line, 0, room) ?? const [];
  }
  return atEnd ? out : out.reversed.toList();
}

/// Distance from [p] along [dir] to the first outline crossing.
double _rayHit(_Pt p, _Pt dir, List<_Line> piece) {
  var best = double.infinity;
  for (final l in piece) {
    for (var i = 0; i + 1 < l.length; i++) {
      final a = l[i], b = l[i + 1];
      final ex = b.x - a.x, ey = b.y - a.y;
      final den = dir.x * ey - dir.y * ex;
      if (den.abs() < 1e-12) continue;
      final t = ((a.x - p.x) * ey - (a.y - p.y) * ex) / den;
      final u = ((a.x - p.x) * dir.y - (a.y - p.y) * dir.x) / den;
      if (t > 0 && u >= 0 && u <= 1) best = math.min(best, t);
    }
  }
  return best;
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
      final a = s.$1 + edge, b = s.$2 - edge;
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
