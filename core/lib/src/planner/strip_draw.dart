import 'dart:math' as math;

/// A strip run drawn by hand ("Dibujar la cinta"): the sign maker clicks
/// where the strip goes and the app shows every LED, the cuts and the
/// wires between pieces.
///
/// Strip lies flat on the back board with the LEDs facing forward, so it
/// can't turn sideways: a corner sharper than [StripDrawing.bendDeg] is a
/// cut, and the next piece is joined with a short wire (two solder points).
/// Strip is cut only between LEDs, so each piece holds whole LEDs.
class StripDrawing {
  /// Corners up to this angle (degrees) are a gentle bend, not a cut.
  static const double bendDeg = 35;

  /// Distance between LEDs (one cut unit), mm.
  final double pitchMm;

  /// Straight-ish pieces of strip, in data order.
  final List<List<math.Point<double>>> pieces;

  /// LED centres in data order.
  final List<math.Point<double>> leds;

  /// LEDs per piece, same order as [pieces].
  final List<int> ledsPerPiece;

  /// Wire hops between pieces: from the end of one to the start of the next.
  final List<(math.Point<double>, math.Point<double>)> wires;

  /// Pieces too short to hold one LED (left out).
  final int tooShort;

  /// LEDs outside the cut-outs of the drawing (their light is hidden).
  final int outside;

  /// Pieces that come closer than one strip width to another piece.
  final int tooClose;

  const StripDrawing._(this.pitchMm, this.pieces, this.leds, this.ledsPerPiece, this.wires, this.tooShort,
      [this.outside = 0, this.tooClose = 0]);

  /// Anything the sign maker should look at before cutting strip.
  bool get hasWarnings => tooShort > 0 || outside > 0 || tooClose > 0;

  /// Joints between pieces (each one a wire).
  int get joints => wires.length;

  /// Two solder points per joint.
  int get solderPoints => joints * 2;

  /// Total wire for the joints, mm (straight line, add some for slack).
  double get wireMm => wires.fold(0.0, (a, w) => a + w.$1.distanceTo(w.$2));

  /// Strip to buy, metres (whole LEDs).
  double get stripM => leds.length * pitchMm / 1000;

  /// [runs] are the drawn centre lines in data order. At a sharp corner
  /// the strip is cut and [endGapMm] is left free on each side for the
  /// solder pad and wire. With [shape] and [widthMm] the drawing is also
  /// checked: LEDs outside the cut-outs, pieces closer than a strip width.
  factory StripDrawing.of(List<List<math.Point<double>>> runs, double pitchMm,
      {double endGapMm = 0,
      double widthMm = 0,
      double outsideTolMm = defaultOutsideTolMm,
      List<List<math.Point<double>>> shape = const []}) {
    final pieces = <List<math.Point<double>>>[];
    var trimmedAway = 0;
    for (final r in runs) {
      final split = _splitAtCorners(_dedupe(r));
      for (var i = 0; i < split.length; i++) {
        final t = _trim(split[i], i > 0 ? endGapMm : 0, i < split.length - 1 ? endGapMm : 0);
        if (t != null) {
          pieces.add(t);
        } else {
          trimmedAway++;
        }
      }
    }
    final leds = <math.Point<double>>[];
    final per = <int>[];
    final kept = <List<math.Point<double>>>[];
    var short = trimmedAway;
    if (pitchMm > 0 && pitchMm.isFinite) {
      for (final p in pieces) {
        final n = (_length(p) / pitchMm + 1e-9).floor();
        if (n <= 0) {
          short++;
          continue;
        }
        final at = _along(p, n, pitchMm);
        leds.addAll(at);
        per.add(n);
        kept.add(p);
      }
    }
    final wires = [for (var i = 1; i < kept.length; i++) (kept[i - 1].last, kept[i].first)];
    final closed = [for (final l in shape) if (l.length >= 4 && l.first.distanceTo(l.last) <= 0.5) l];
    final outside = closed.isEmpty
        ? 0
        : leds.where((p) => !_insideAny(p, closed) && _edgeDistance(p, closed) > outsideTolMm).length;
    // Two pieces nearer than a strip width overlap on the board: compare
    // the strips themselves (segment to segment), not only the LEDs.
    var close = 0;
    if (widthMm > 0 && kept.length > 1) {
      final bad = <int>{};
      final boxes = [for (final p in kept) _box(p, widthMm)];
      for (var i = 0; i < kept.length; i++) {
        for (var j = i + 1; j < kept.length; j++) {
          if (!boxes[i].overlaps(boxes[j])) continue;
          // Two pieces cut at one corner touch at the cut: that is the joint.
          if (j == i + 1 && kept[i].last.distanceTo(kept[j].first) < widthMm) continue;
          if (_pieceDistance(kept[i], kept[j]) < widthMm - 1e-6) {
            bad
              ..add(i)
              ..add(j);
          }
        }
      }
      close = bad.length;
    }
    return StripDrawing._(pitchMm, kept, leds, per, wires, short, outside, close);
  }
}

/// Runs reordered (and turned around where it helps) so each run starts
/// near where the last one ended: less wire, same strip. The first run
/// stays first, since that is where the data cable comes in.
List<List<math.Point<double>>> orderRuns(List<List<math.Point<double>>> runs) {
  final left = [for (final r in runs) if (r.length >= 2) r];
  if (left.length < 2) return left;
  final out = [left.removeAt(0)];
  while (left.isNotEmpty) {
    final end = out.last.last;
    var best = 0, flip = false, d = double.infinity;
    for (var i = 0; i < left.length; i++) {
      final a = end.distanceTo(left[i].first), b = end.distanceTo(left[i].last);
      if (a < d) (best, flip, d) = (i, false, a);
      if (b < d) (best, flip, d) = (i, true, b);
    }
    final r = left.removeAt(best);
    out.add(flip ? r.reversed.toList() : r);
  }
  return out;
}

List<math.Point<double>> _dedupe(List<math.Point<double>> r) {
  final out = <math.Point<double>>[];
  for (final p in r) {
    if (out.isEmpty || out.last.distanceTo(p) > 1e-6) out.add(p);
  }
  return out;
}

List<List<math.Point<double>>> _splitAtCorners(List<math.Point<double>> r) {
  if (r.length < 2) return const [];
  final out = <List<math.Point<double>>>[
    [r.first]
  ];
  for (var i = 1; i < r.length; i++) {
    out.last.add(r[i]);
    if (i < r.length - 1 && _turnDeg(r[i - 1], r[i], r[i + 1]) > StripDrawing.bendDeg) out.add([r[i]]);
  }
  return out;
}

double _turnDeg(math.Point<double> a, math.Point<double> b, math.Point<double> c) {
  final a1 = math.atan2(b.y - a.y, b.x - a.x), a2 = math.atan2(c.y - b.y, c.x - b.x);
  var d = (a2 - a1).abs();
  if (d > math.pi) d = 2 * math.pi - d;
  return d * 180 / math.pi;
}

double _length(List<math.Point<double>> p) {
  var s = 0.0;
  for (var i = 1; i < p.length; i++) {
    s += p[i].distanceTo(p[i - 1]);
  }
  return s;
}

/// [n] LED centres along [p], one every [pitch] starting half a pitch in.
List<math.Point<double>> _along(List<math.Point<double>> p, int n, double pitch) {
  final out = <math.Point<double>>[];
  var want = pitch / 2, done = 0.0;
  for (var i = 1; i < p.length && out.length < n; i++) {
    final a = p[i - 1], b = p[i];
    final seg = a.distanceTo(b);
    while (out.length < n && want <= done + seg + 1e-9) {
      final t = seg == 0 ? 0.0 : (want - done) / seg;
      out.add(math.Point(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t));
      want += pitch;
    }
    done += seg;
  }
  while (out.length < n) {
    out.add(p.last);
  }
  return out;
}

/// [p] with [a] mm cut off the start and [b] mm off the end, or null when
/// nothing is left.
List<math.Point<double>>? _trim(List<math.Point<double>> p, double a, double b) {
  final len = _length(p);
  if (len - a - b <= 1e-6) return null;
  if (a <= 0 && b <= 0) return p;
  final out = <math.Point<double>>[];
  var done = 0.0;
  for (var i = 1; i < p.length; i++) {
    final s0 = p[i - 1], s1 = p[i];
    final seg = s0.distanceTo(s1);
    math.Point<double> at(double d) {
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

/// How far a LED may sit past the cut-out edge before it is reported:
/// the strip is glued by hand and may go a little over (Mamfred).
const defaultOutsideTolMm = 5.0;

/// Shortest distance from [p] to any edge of [polys].
double _edgeDistance(math.Point<double> p, List<List<math.Point<double>>> polys) {
  var best = double.infinity;
  for (final poly in polys) {
    for (var i = 1; i < poly.length; i++) {
      best = math.min(best, _segDist(p, poly[i - 1], poly[i]));
    }
  }
  return best;
}

double _segDist(math.Point<double> p, math.Point<double> a, math.Point<double> b) {
  final dx = b.x - a.x, dy = b.y - a.y;
  final len2 = dx * dx + dy * dy;
  final t = len2 == 0 ? 0.0 : (((p.x - a.x) * dx + (p.y - a.y) * dy) / len2).clamp(0.0, 1.0);
  return p.distanceTo(math.Point(a.x + t * dx, a.y + t * dy));
}

bool _insideAny(math.Point<double> p, List<List<math.Point<double>>> polys) {
  var inside = false;
  for (final poly in polys) {
    for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final a = poly[i], b = poly[j];
      if ((a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) inside = !inside;
    }
  }
  return inside;
}

typedef _Box = ({double l, double t, double r, double b});

extension on _Box {
  bool overlaps(_Box o) => l <= o.r && o.l <= r && t <= o.b && o.t <= b;
}

/// Bounds of [p] grown by [m] on each side.
_Box _box(List<math.Point<double>> p, double m) {
  var l = double.infinity, t = double.infinity, r = -double.infinity, b = -double.infinity;
  for (final q in p) {
    l = math.min(l, q.x);
    t = math.min(t, q.y);
    r = math.max(r, q.x);
    b = math.max(b, q.y);
  }
  return (l: l - m, t: t - m, r: r + m, b: b + m);
}

double _pieceDistance(List<math.Point<double>> a, List<math.Point<double>> b) {
  var d = double.infinity;
  for (var i = 1; i < a.length; i++) {
    for (var j = 1; j < b.length; j++) {
      d = math.min(d, _segDistance(a[i - 1], a[i], b[j - 1], b[j]));
    }
  }
  return d;
}

double _segDistance(math.Point<double> p1, math.Point<double> p2, math.Point<double> q1, math.Point<double> q2) {
  if (_cross(p1, p2, q1, q2)) return 0;
  return [
    _pointSeg(p1, q1, q2),
    _pointSeg(p2, q1, q2),
    _pointSeg(q1, p1, p2),
    _pointSeg(q2, p1, p2),
  ].reduce(math.min);
}

double _pointSeg(math.Point<double> p, math.Point<double> a, math.Point<double> b) {
  final dx = b.x - a.x, dy = b.y - a.y;
  final len2 = dx * dx + dy * dy;
  final t = len2 == 0 ? 0.0 : (((p.x - a.x) * dx + (p.y - a.y) * dy) / len2).clamp(0.0, 1.0);
  return p.distanceTo(math.Point(a.x + dx * t, a.y + dy * t));
}

bool _cross(math.Point<double> a, math.Point<double> b, math.Point<double> c, math.Point<double> d) {
  double o(math.Point<double> p, math.Point<double> q, math.Point<double> r) =>
      (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x);
  final o1 = o(a, b, c), o2 = o(a, b, d), o3 = o(c, d, a), o4 = o(c, d, b);
  return (o1 > 0) != (o2 > 0) && (o3 > 0) != (o4 > 0) && o1 != 0 && o2 != 0 && o3 != 0 && o4 != 0;
}
