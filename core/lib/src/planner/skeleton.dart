import 'dart:math' as math;

typedef _Pt = math.Point<double>;
typedef _Line = List<_Pt>;

/// Raster size across the piece: fine enough for letter strokes, small
/// enough to run on the UI thread (200 x 200 cells at most).
const double _maxCells = 200;

/// Centre lines of one closed piece (an outline plus its holes, mm): where
/// a single strip goes down the middle of a letter stroke or a narrow
/// shape. Short side branches (the corners of a triangle, the ends of a
/// stroke) are pruned, so a stroke gives one line and an O gives a ring.
///
/// Also returns the widest inscribed radius (mm), to tell a narrow piece
/// (one strip down the middle) from a wide one (several parallel strips).
({List<_Line> lines, double maxRadius}) centreLines(List<_Line> piece, {double? cellMm, double? pruneMm}) {
  var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
  for (final l in piece) {
    for (final p in l) {
      minX = math.min(minX, p.x);
      minY = math.min(minY, p.y);
      maxX = math.max(maxX, p.x);
      maxY = math.max(maxY, p.y);
    }
  }
  final size = math.max(maxX - minX, maxY - minY);
  if (!size.isFinite || size <= 0) return (lines: const [], maxRadius: 0);
  // At most ~_maxCells across, whatever the size: a 5 m piece stays fast.
  final cell = cellMm ?? math.max(0.5, size / _maxCells);
  final w = ((maxX - minX) / cell).ceil() + 3, h = ((maxY - minY) / cell).ceil() + 3;
  final ox = minX - cell, oy = minY - cell;
  // Inside cells (even-odd scanlines through the cell centres).
  final on = List<bool>.filled(w * h, false);
  for (var y = 0; y < h; y++) {
    final py = oy + (y + 0.5) * cell;
    final xs = <double>[];
    for (final l in piece) {
      for (var i = 0; i < l.length; i++) {
        final a = l[i], b = l[(i + 1) % l.length];
        if ((a.y > py) != (b.y > py)) xs.add(a.x + (py - a.y) * (b.x - a.x) / (b.y - a.y));
      }
    }
    xs.sort();
    for (var k = 0; k + 1 < xs.length; k += 2) {
      final x0 = ((xs[k] - ox) / cell - 0.5).ceil(), x1 = ((xs[k + 1] - ox) / cell - 0.5).floor();
      for (var x = math.max(0, x0); x <= math.min(w - 1, x1); x++) {
        on[y * w + x] = true;
      }
    }
  }
  final dist = _distance(on, w, h);
  var maxR = 0.0;
  for (final d in dist) {
    if (d.isFinite) maxR = math.max(maxR, d);
  }
  maxR *= cell;
  _thin(on, w, h);
  _dropCorners(on, w, h);
  final prune = pruneMm ?? math.max(2.5 * maxR, 20.0);
  var branches = _branches(on, w, h);
  // Prune short twigs (a free end off a junction), then trace again. At a
  // junction with only short arms (a small T or Y) the two longest stay,
  // so a small piece never loses its whole line.
  for (var pass = 0; pass < 4; pass++) {
    final cut = _twigsToCut(branches, prune / cell);
    if (cut.isEmpty) break;
    for (final b in cut) {
      for (final c in b.cells.skip(1)) {
        on[c] = false;
      }
    }
    _thin(on, w, h);
    _dropCorners(on, w, h);
    branches = _branches(on, w, h);
  }
  _Pt at(int c) => math.Point(ox + (c % w + 0.5) * cell, oy + (c ~/ w + 0.5) * cell);
  final lines = <_Line>[
    for (final b in branches)
      if (b.cells.length >= 2) _simplify([for (final c in b.cells) at(c)], cell * 1.5)
  ];
  return (lines: lines, maxRadius: maxR);
}

/// Short twigs to remove: arms that leave a junction and end free, shorter
/// than [maxCells]. Where every arm of a junction is such a twig, the two
/// longest are kept (they make the line through it).
List<_Branch> _twigsToCut(List<_Branch> branches, double maxCells) {
  final byJunction = <int, List<_Branch>>{};
  for (final b in branches) {
    if (!b.fromJunction || b.cells.isEmpty) continue;
    byJunction.putIfAbsent(b.cells.first, () => []).add(b);
    // A branch between two junctions is an arm of both.
    if (!b.freeEnd && b.cells.last != b.cells.first) byJunction.putIfAbsent(b.cells.last, () => []).add(b);
  }
  final cut = <_Branch>[];
  for (final arms in byJunction.values) {
    final twigs = [for (final b in arms) if (b.freeEnd && b.cells.length < maxCells) b];
    if (twigs.isEmpty) continue;
    if (twigs.length == arms.length) {
      twigs.sort((a, b) => b.cells.length.compareTo(a.cells.length));
      cut.addAll(twigs.skip(2));
    } else {
      cut.addAll(twigs);
    }
  }
  return cut;
}

/// Chamfer distance (cells) from each inside cell to the outside.
List<double> _distance(List<bool> on, int w, int h) {
  const big = 1e9;
  final d = [for (final v in on) v ? big : 0.0];
  const s2 = 1.41421356;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      if (d[i] == 0) continue;
      var v = d[i];
      if (x > 0) v = math.min(v, d[i - 1] + 1);
      if (y > 0) v = math.min(v, d[i - w] + 1);
      if (x > 0 && y > 0) v = math.min(v, d[i - w - 1] + s2);
      if (x < w - 1 && y > 0) v = math.min(v, d[i - w + 1] + s2);
      d[i] = v;
    }
  }
  for (var y = h - 1; y >= 0; y--) {
    for (var x = w - 1; x >= 0; x--) {
      final i = y * w + x;
      if (d[i] == 0) continue;
      var v = d[i];
      if (x < w - 1) v = math.min(v, d[i + 1] + 1);
      if (y < h - 1) v = math.min(v, d[i + w] + 1);
      if (x < w - 1 && y < h - 1) v = math.min(v, d[i + w + 1] + s2);
      if (x > 0 && y < h - 1) v = math.min(v, d[i + w - 1] + s2);
      d[i] = v;
    }
  }
  return d;
}

/// Zhang-Suen thinning, in place: one cell wide lines.
void _thin(List<bool> on, int w, int h) {
  bool g(int x, int y) => x >= 0 && y >= 0 && x < w && y < h && on[y * w + x];
  var changed = true;
  while (changed) {
    changed = false;
    for (var step = 0; step < 2; step++) {
      final del = <int>[];
      for (var y = 1; y < h - 1; y++) {
        for (var x = 1; x < w - 1; x++) {
          if (!on[y * w + x]) continue;
          final p = [g(x, y - 1), g(x + 1, y - 1), g(x + 1, y), g(x + 1, y + 1), g(x, y + 1), g(x - 1, y + 1), g(x - 1, y), g(x - 1, y - 1)];
          final b = p.where((v) => v).length;
          if (b < 2 || b > 6) continue;
          var a = 0;
          for (var k = 0; k < 8; k++) {
            if (!p[k] && p[(k + 1) % 8]) a++;
          }
          if (a != 1) continue;
          if (step == 0 ? (p[0] && p[2] && p[4]) || (p[2] && p[4] && p[6]) : (p[0] && p[2] && p[6]) || (p[0] && p[4] && p[6])) {
            continue;
          }
          del.add(y * w + x);
        }
      }
      for (final i in del) {
        on[i] = false;
      }
      if (del.isNotEmpty) changed = true;
    }
  }
}

/// Removes staircase cells left by thinning: a cell whose neighbours are
/// all touching each other (one 8-connected group of 2+) is not needed to
/// keep the line connected. Without this every diagonal step looks like a
/// junction.
void _dropCorners(List<bool> on, int w, int h) {
  const dx = [0, 1, 1, 1, 0, -1, -1, -1];
  const dy = [-1, -1, 0, 1, 1, 1, 0, -1];
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      if (!on[y * w + x]) continue;
      final n = [for (var k = 0; k < 8; k++) if (on[(y + dy[k]) * w + x + dx[k]]) k];
      if (n.length < 2 || n.length > 4) continue;
      // Group the neighbours by 8-adjacency to each other.
      final group = [for (var i = 0; i < n.length; i++) i];
      int root(int i) => group[i] == i ? i : group[i] = root(group[i]);
      for (var i = 0; i < n.length; i++) {
        for (var j = i + 1; j < n.length; j++) {
          final ax = dx[n[i]] - dx[n[j]], ay = dy[n[i]] - dy[n[j]];
          if (ax.abs() <= 1 && ay.abs() <= 1) group[root(i)] = root(j);
        }
      }
      final roots = {for (var i = 0; i < n.length; i++) root(i)};
      if (roots.length == 1) on[y * w + x] = false;
    }
  }
}

class _Branch {
  final List<int> cells;
  final bool freeEnd;
  final bool fromJunction;
  _Branch(this.cells, this.freeEnd, this.fromJunction);
}

/// Skeleton cut at its junctions into branches. A closed loop with no
/// junction is one branch that starts and ends on the same cell.
List<_Branch> _branches(List<bool> on, int w, int h) {
  List<int> nb(int c) {
    final x = c % w, y = c ~/ w;
    return [
      for (var dy = -1; dy <= 1; dy++)
        for (var dx = -1; dx <= 1; dx++)
          if ((dx != 0 || dy != 0) && x + dx >= 0 && y + dy >= 0 && x + dx < w && y + dy < h && on[(y + dy) * w + x + dx])
            (y + dy) * w + x + dx
    ];
  }

  final cells = [for (var i = 0; i < on.length; i++) if (on[i]) i];
  final deg = {for (final c in cells) c: nb(c).length};
  bool node(int c) => deg[c] != 2;
  final usedEdge = <int>{};
  int key(int a, int b) => a < b ? a * on.length + b : b * on.length + a;
  final out = <_Branch>[];
  for (final start in cells.where(node)) {
    for (final n in nb(start)) {
      if (usedEdge.contains(key(start, n))) continue;
      final path = [start, n];
      usedEdge.add(key(start, n));
      var prev = start, cur = n;
      while (!node(cur)) {
        final next = nb(cur).where((x) => x != prev && !usedEdge.contains(key(cur, x))).toList();
        if (next.isEmpty) break;
        usedEdge.add(key(cur, next.first));
        prev = cur;
        cur = next.first;
        path.add(cur);
      }
      final free = deg[start] == 1 || deg[cur] == 1;
      out.add(_Branch(deg[start] == 1 ? path.reversed.toList() : path, free, deg[start]! >= 3 || deg[cur]! >= 3));
    }
  }
  // Loops without any node (an O): walk them once.
  final seen = <int>{for (final b in out) ...b.cells};
  for (final c in cells) {
    if (seen.contains(c)) continue;
    final path = [c];
    seen.add(c);
    var prev = -1, cur = c;
    while (true) {
      final next = nb(cur).where((x) => x != prev && !seen.contains(x)).toList();
      if (next.isEmpty) break;
      prev = cur;
      cur = next.first;
      seen.add(cur);
      path.add(cur);
    }
    if (path.length > 2) out.add(_Branch(path, false, false));
  }
  return out;
}

_Line _simplify(_Line p, double tol) {
  if (p.length < 3) return p;
  final keep = List.filled(p.length, false)
    ..[0] = true
    ..[p.length - 1] = true;
  void dp(int a, int b) {
    if (b <= a + 1) return;
    var best = -1.0, at = -1;
    for (var i = a + 1; i < b; i++) {
      final d = _segDist(p[i], p[a], p[b]);
      if (d > best) (best, at) = (d, i);
    }
    if (best > tol) {
      keep[at] = true;
      dp(a, at);
      dp(at, b);
    }
  }

  dp(0, p.length - 1);
  return [for (var i = 0; i < p.length; i++) if (keep[i]) p[i]];
}

double _segDist(_Pt p, _Pt a, _Pt b) {
  final dx = b.x - a.x, dy = b.y - a.y;
  final l2 = dx * dx + dy * dy;
  final t = l2 == 0 ? 0.0 : (((p.x - a.x) * dx + (p.y - a.y) * dy) / l2).clamp(0.0, 1.0);
  return p.distanceTo(math.Point(a.x + dx * t, a.y + dy * t));
}
