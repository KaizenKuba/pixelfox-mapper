import 'dart:convert';
import 'dart:math' as math;

import 'decoder.dart';

/// A WLED 2D ledmap: a width x height grid where each cell holds the LED
/// number shown there, or -1 for an empty cell.
class LedMap {
  final String name;
  final int width;
  final int height;
  final List<int> cells;

  /// LEDs that were found but had to move to a neighbouring cell.
  final int moved;

  /// LEDs that could not be placed at all (grid too coarse).
  final List<int> dropped;

  LedMap(this.name, this.width, this.height, this.cells,
      {this.moved = 0, this.dropped = const []});

  /// WLED `ledmap.json` (upload to the ESP32 file system). WLED 0.14+
  /// reads `width`/`height` and sets up the 2D matrix from them.
  String toWledJson() {
    final rows = <String>[];
    for (var y = 0; y < height; y++) {
      rows.add(cells.sublist(y * width, (y + 1) * width).join(','));
    }
    return '{"n":${jsonEncode(name)},"width":$width,"height":$height,'
        '"map":[\n${rows.join(',\n')}\n]}';
  }

  int ledAt(int x, int y) => cells[y * width + x];

  /// Read a WLED `ledmap.json` back (e.g. downloaded from the board).
  factory LedMap.fromWledJson(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final map = [for (final v in j['map'] as List) (v as num).toInt()];
    var w = (j['width'] as num?)?.toInt() ?? 0;
    var h = (j['height'] as num?)?.toInt() ?? 0;
    if (w <= 0 || h <= 0 || w * h != map.length) {
      w = map.length;
      h = 1;
    }
    return LedMap('${j['n'] ?? 'ledmap'}', w, h, map);
  }

  /// Grid position of each LED (null when not on the map).
  Map<int, math.Point<int>> positions() {
    final out = <int, math.Point<int>>{};
    for (var i = 0; i < cells.length; i++) {
      if (cells[i] >= 0) out[cells[i]] = math.Point(i % width, i ~/ width);
    }
    return out;
  }
}

class LedMapBuilder {
  /// Biggest grid allowed. Stock WLED reads ledmap.json into a 32 KB
  /// JSON buffer (about 16 bytes per number), so a map with more than
  /// ~2000 cells silently fails to load. Keep a safety margin.
  final int maxCells;

  /// WLED caps the matrix width and height at 128.
  final int maxSide;

  /// Grid step as a share of the typical LED-to-LED distance. Below 1
  /// keeps neighbours in separate cells.
  final double stepFactor;

  /// How far (in cells) an LED may move when its cell is taken.
  final int searchRadius;

  const LedMapBuilder(
      {this.maxCells = 1800,
      this.maxSide = 128,
      this.stepFactor = 0.75,
      this.searchRadius = 6});

  LedMap build(String name, Map<int, LedPoint> points, {double? step}) {
    if (points.isEmpty) throw ArgumentError('no LEDs found');
    final pts = points.values.toList()..sort((a, b) => a.index - b.index);
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    for (final p in pts) {
      minX = math.min(minX, p.x);
      minY = math.min(minY, p.y);
      maxX = math.max(maxX, p.x);
      maxY = math.max(maxY, p.y);
    }
    var s = step ?? _typicalSpacing(pts) * stepFactor;
    if (s <= 0) s = 1;
    int gw(double s) => ((maxX - minX) / s).round() + 1;
    int gh(double s) => ((maxY - minY) / s).round() + 1;
    while (gw(s) * gh(s) > maxCells || gw(s) > maxSide || gh(s) > maxSide) {
      s *= 1.1;
    }
    final w = gw(s), h = gh(s);
    final cells = List<int>.filled(w * h, -1);
    var moved = 0;
    final dropped = <int>[];
    for (final p in pts) {
      final cx = ((p.x - minX) / s).round(), cy = ((p.y - minY) / s).round();
      final spot = _nearestFree(cells, w, h, cx, cy);
      if (spot == null) {
        dropped.add(p.index);
        continue;
      }
      if (spot != cy * w + cx) moved++;
      cells[spot] = p.index;
    }
    return LedMap(name, w, h, cells, moved: moved, dropped: dropped);
  }

  int? _nearestFree(List<int> cells, int w, int h, int cx, int cy) {
    if (cells[cy * w + cx] < 0) return cy * w + cx;
    int? best;
    var bestD = 1 << 30;
    for (var dy = -searchRadius; dy <= searchRadius; dy++) {
      for (var dx = -searchRadius; dx <= searchRadius; dx++) {
        final x = cx + dx, y = cy + dy;
        if (x < 0 || y < 0 || x >= w || y >= h) continue;
        final d = dx * dx + dy * dy;
        if (cells[y * w + x] < 0 && d < bestD) {
          bestD = d;
          best = y * w + x;
        }
      }
    }
    return best;
  }

  /// Median distance to the nearest other LED.
  static double _typicalSpacing(List<LedPoint> pts) {
    if (pts.length < 2) return 1;
    // Bucket grid keeps this fast for thousands of LEDs.
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    for (final p in pts) {
      minX = math.min(minX, p.x);
      minY = math.min(minY, p.y);
      maxX = math.max(maxX, p.x);
      maxY = math.max(maxY, p.y);
    }
    final area = math.max(1.0, (maxX - minX) * (maxY - minY));
    final cell = math.max(1.0, math.sqrt(area / pts.length) * 2);
    final buckets = <int, List<LedPoint>>{};
    int key(int bx, int by) => bx * 100003 + by;
    for (final p in pts) {
      final k = key(((p.x - minX) / cell).floor(), ((p.y - minY) / cell).floor());
      (buckets[k] ??= []).add(p);
    }
    final d = <double>[];
    for (final p in pts) {
      final bx = ((p.x - minX) / cell).floor(), by = ((p.y - minY) / cell).floor();
      var best = double.infinity;
      for (var r = 1; r <= 4 && best == double.infinity; r++) {
        for (var dy = -r; dy <= r; dy++) {
          for (var dx = -r; dx <= r; dx++) {
            for (final q in buckets[key(bx + dx, by + dy)] ?? const <LedPoint>[]) {
              if (identical(q, p)) continue;
              final dd = math.sqrt(
                  (q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y));
              if (dd < best) best = dd;
            }
          }
        }
      }
      if (best.isFinite) d.add(best);
    }
    if (d.isEmpty) return 1;
    d.sort();
    return d[d.length ~/ 2];
  }
}

/// Turns found points by quarter turns (when the phone was held sideways)
/// and optionally mirrors them. [width]/[height] are the photo size.
Map<int, LedPoint> turnPoints(Map<int, LedPoint> pts, int width, int height,
    {int quarterTurns = 0, bool mirror = false}) {
  final q = quarterTurns % 4;
  final out = <int, LedPoint>{};
  pts.forEach((i, p) {
    var x = mirror ? width - 1 - p.x : p.x, y = p.y;
    final (nx, ny) = switch (q) {
      1 => (height - 1 - y, x),
      2 => (width - 1 - x, height - 1 - y),
      3 => (y, width - 1 - x),
      _ => (x, y),
    };
    out[i] = LedPoint(i, nx, ny,
        pixels: p.pixels, confidence: p.confidence, spots: p.spots, guessed: p.guessed);
  });
  return out;
}
