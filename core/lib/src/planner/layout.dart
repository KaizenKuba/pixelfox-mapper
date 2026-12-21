import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../decoder.dart';
import '../led_map.dart';
import 'calc.dart';
import 'components.dart';
import 'fill.dart';
import 'strip_draw.dart';
import 'plan.dart';

/// Where every LED of the sign sits, worked out from the drawing (SVG
/// import) instead of a camera scan.
///
/// Numbering follows the plan exactly (same as `planSign`): groups in data
/// order, addressable ones only, so pixel N here is pixel N on the strip.
/// - Outline groups: the group's pixels spread evenly along its lines, in
///   the order and direction they are drawn.
/// - Fill groups: columns every `spacingCm` inside each piece, zig-zag
///   (the way strip is laid behind a cut face), pixels evenly along.
/// - Modules / pixel strings: like fill (a grid inside the shape), or
///   along the outline when the group is in outline mode.
/// Copies (identical faces) get the same spots as the first face.
class LayoutGroup {
  final String name;

  /// First pixel and how many (all copies).
  final int first;
  final int count;

  /// The drawing (mm) and the LED path inside it.
  final List<List<math.Point<double>>> shape;

  /// Lines the strip follows (mm), in order: for fill, the rows.
  final List<List<math.Point<double>>> path;

  /// true for pixel modules (holes in the face for each pixel).
  final bool modules;

  /// Identical faces: copy c uses pixels first + c * count / copies.
  final int copies;

  const LayoutGroup(this.name, this.first, this.count, this.shape, this.path, {this.modules = false, this.copies = 1});

  int get last => first + count - 1;
}

class SignLayout {
  final int pixelCount;

  /// Position (mm, y down) of every pixel; null = not placed (group
  /// without a drawing).
  final List<math.Point<double>?> spots;
  final List<LayoutGroup> groups;

  /// Groups with LEDs but no drawing (typed by hand): not on the map.
  final List<String> missing;

  /// Every drawn line of the sign, including lights that are not
  /// addressable (single-colour neon), for the preview and cut files.
  final List<({String name, List<List<math.Point<double>>> shape, bool addressable})> drawings;

  const SignLayout(this.pixelCount, this.spots, this.groups, this.missing, this.drawings);

  int get placed => spots.where((p) => p != null).length;

  bool get isComplete => pixelCount > 0 && placed == pixelCount;

  math.Rectangle<double> get bounds {
    var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
    void add(math.Point<double> p) {
      minX = math.min(minX, p.x);
      minY = math.min(minY, p.y);
      maxX = math.max(maxX, p.x);
      maxY = math.max(maxY, p.y);
    }

    for (final d in drawings) {
      for (final l in d.shape) {
        l.forEach(add);
      }
    }
    for (final p in spots) {
      if (p != null) add(p);
    }
    if (minX == double.infinity) return const math.Rectangle(0, 0, 0, 0);
    return math.Rectangle(minX, minY, maxX - minX, maxY - minY);
  }

  /// The LEDs of [g] in strip order, cut into runs where the strip jumps
  /// (a wire from one shape to the next, longer than 2.5 x the usual step).
  List<List<math.Point<double>>> runsOf(LayoutGroup g) {
    final pts = <math.Point<double>>[];
    for (var i = g.first; i <= g.last && i < spots.length; i++) {
      final p = spots[i];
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

  /// Placed pixels for the effects preview and the map builder.
  Map<int, math.Point<double>> get points => {
        for (var i = 0; i < spots.length; i++)
          if (spots[i] != null) i: spots[i]!
      };

  /// WLED 2D map, same builder as the camera scan. A map cell holds one
  /// LED, so copies (identical faces sharing spots) are put side by side
  /// on the map, one sign width apart.
  LedMap ledMap(String name, {LedMapBuilder builder = const LedMapBuilder()}) {
    final shift = bounds.width + 50;
    final out = <int, LedPoint>{};
    points.forEach((i, p) => out[i] = LedPoint(i, p.x, p.y, pixels: 1, confidence: 1));
    for (final g in groups) {
      if (g.copies <= 1) continue;
      final per = g.count ~/ g.copies;
      for (var i = g.first + per; i <= g.last; i++) {
        final p = out[i];
        if (p == null) continue;
        final c = (i - g.first) ~/ per;
        out[i] = LedPoint(i, p.x + c * shift, p.y, pixels: 1, confidence: 1);
      }
    }
    return builder.build(name, out);
  }

  /// LED groups for the studio (`/pfgroups.json`).
  String groupsJson() => jsonEncode({
        'groups': [
          for (final g in groups)
            if (g.count > 0) {'name': g.name, 'leds': '${g.first}-${g.last}'}
        ]
      });

  static SignLayout fromResult(PlanResult r) {
    final total = r.pixels;
    final spots = List<math.Point<double>?>.filled(total, null);
    final groups = <LayoutGroup>[];
    final missing = <String>[];
    final drawings = <({String name, List<List<math.Point<double>>> shape, bool addressable})>[];
    for (final g in r.groups) {
      final pg = g.group;
      if (pg.hasShape && g.light != null) {
        drawings.add((name: pg.name, shape: pg.shape, addressable: g.addressable && g.pixels > 0));
      }
      if (!g.addressable || g.pixels <= 0 || g.firstPixel < 0) continue;
      if (!pg.hasShape && !pg.hasStrip) {
        missing.add(pg.name);
        groups.add(LayoutGroup(pg.name, g.firstPixel, g.pixels, const [], const []));
        continue;
      }
      final copies = math.max(1, pg.copies);
      final perCopy = g.pixels ~/ copies;
      final modules = g.light!.cat == CompCat.module;
      final filled = switch (pg.mode) {
        GroupMode.outline => const <List<math.Point<double>>>[],
        // Strip: columns inside each piece, as it is installed.
        GroupMode.fill when !modules => fillColumns(pg.shape, _rowStepMm(pg, perCopy)),
        GroupMode.fill => fillRows(pg.shape, _rowStepMm(pg, perCopy)),
        // Modules counted by units: a grid inside the shape.
        GroupMode.units when modules => fillRows(pg.shape, _rowStepMm(pg, perCopy)),
        GroupMode.units => const <List<math.Point<double>>>[],
      };
      final drawn = !modules && pg.hasStrip ? StripDrawing.of(pg.strip, 1000 / g.light!.spec('pixelsPerM'), endGapMm: pg.stripGapMm) : null;
      // No closed shape to fill: follow the lines instead.
      final path = drawn != null
          ? drawn.pieces
          : filled.isNotEmpty
              ? filled
              : [for (final l in pg.shape) if (l.isNotEmpty) l];
      final pts = drawn != null && drawn.leds.length == perCopy ? drawn.leds : spread(path, perCopy);
      for (var c = 0; c < copies; c++) {
        for (var i = 0; i < pts.length; i++) {
          final n = g.firstPixel + c * perCopy + i;
          if (n < total) spots[n] = pts[i];
        }
      }
      groups.add(LayoutGroup(pg.name, g.firstPixel, g.pixels, pg.shape, path, modules: modules, copies: copies));
    }
    return SignLayout(total, spots, groups, missing, drawings);
  }

  static double _rowStepMm(PlanGroup g, int pixels) {
    if (g.spacingCm > 0) return g.spacingCm * 10;
    // No row spacing given: square grid for the number of modules.
    final area = _areaOf(g.shape);
    return pixels > 0 && area > 0 ? math.sqrt(area / pixels) : 100;
  }

  /// [n] points evenly along [lines] (each spot in the middle of its
  /// share), jumping from one line to the next without counting the gap.
  static List<math.Point<double>> spread(List<List<math.Point<double>>> lines, int n) {
    lines = [for (final l in lines) if (l.isNotEmpty) l];
    if (n <= 0 || lines.isEmpty) return const [];
    var total = 0.0;
    for (final l in lines) {
      for (var i = 1; i < l.length; i++) {
        total += l[i].distanceTo(l[i - 1]);
      }
    }
    if (total <= 0) {
      final first = lines.isNotEmpty && lines.first.isNotEmpty ? lines.first.first : const math.Point(0.0, 0.0);
      return List.filled(n, first);
    }
    final step = total / n;
    final out = <math.Point<double>>[];
    var want = step / 2, done = 0.0;
    for (final l in lines) {
      for (var i = 1; i < l.length && out.length < n; i++) {
        final a = l[i - 1], b = l[i];
        final seg = a.distanceTo(b);
        while (out.length < n && want <= done + seg + 1e-9) {
          final t = seg == 0 ? 0.0 : (want - done) / seg;
          out.add(math.Point(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t));
          want += step;
        }
        done += seg;
      }
    }
    while (out.length < n) {
      out.add(lines.last.last);
    }
    return out;
  }

  /// Horizontal rows every [stepMm] inside the closed lines (even-odd, so
  /// holes like the inside of an O stay empty), zig-zag from the top.
  static List<List<math.Point<double>>> fillRows(List<List<math.Point<double>>> shape, double stepMm) {
    final polys = [for (final l in shape) if (l.length >= 3) l];
    if (polys.isEmpty || stepMm <= 0) return const [];
    var minY = double.infinity, maxY = -double.infinity;
    for (final l in polys) {
      for (final p in l) {
        minY = math.min(minY, p.y);
        maxY = math.max(maxY, p.y);
      }
    }
    final h = maxY - minY;
    if (h <= 0) return const [];
    // At most this many rows (a tiny spacing on a big sign).
    stepMm = math.max(stepMm, h / _maxRows);
    final rowsN = math.max(1, (h / stepMm).floor());
    // Centre the rows in the height.
    final start = minY + (h - (rowsN - 1) * stepMm) / 2;
    final out = <List<math.Point<double>>>[];
    for (var r = 0; r < rowsN; r++) {
      final y = start + r * stepMm;
      final xs = <double>[];
      for (final l in polys) {
        for (var i = 0; i < l.length; i++) {
          final a = l[i], b = l[(i + 1) % l.length];
          if ((a.y > y) != (b.y > y)) xs.add(a.x + (y - a.y) * (b.x - a.x) / (b.y - a.y));
        }
      }
      xs.sort();
      final segs = <List<math.Point<double>>>[];
      for (var i = 0; i + 1 < xs.length; i += 2) {
        if (xs[i + 1] - xs[i] > 1e-6) segs.add([math.Point(xs[i], y), math.Point(xs[i + 1], y)]);
      }
      if (r.isOdd) {
        out.addAll([
          for (final s in segs.reversed) [s[1], s[0]]
        ]);
      } else {
        out.addAll(segs);
      }
    }
    return out;
  }

  static const _maxRows = 2000;

  static double _areaOf(List<List<math.Point<double>>> shape) {
    var a = 0.0;
    for (final l in shape) {
      if (l.length < 3) continue;
      var s = 0.0;
      for (var i = 0; i < l.length; i++) {
        final p = l[i], q = l[(i + 1) % l.length];
        s += p.x * q.y - q.x * p.y;
      }
      a += s.abs() / 2;
    }
    return a;
  }

  /// A dark "photo" of the sign (outlines in grey) with the LED spots, for
  /// the PC studio preview (`/pfphoto.jpg` + `/pfphoto.json`), as the
  /// camera scan makes. Returns the grey image and the spots in its pixels.
  ({int width, int height, Uint8List gray, Map<int, math.Point<double>> spots}) previewImage({int maxSide = 900}) {
    final b = bounds;
    final pad = math.max(b.width, b.height) * 0.04 + 1;
    final k = (maxSide - 1) / math.max(1e-6, math.max(b.width, b.height) + 2 * pad);
    final w = math.max(8, ((b.width + 2 * pad) * k).ceil()), h = math.max(8, ((b.height + 2 * pad) * k).ceil());
    final gray = Uint8List(w * h)..fillRange(0, w * h, 18);
    math.Point<double> px(math.Point<double> p) => math.Point((p.x - b.left + pad) * k, (p.y - b.top + pad) * k);
    void dot(double x, double y, int v) {
      final xi = x.round(), yi = y.round();
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final xx = xi + dx, yy = yi + dy;
          if (xx >= 0 && yy >= 0 && xx < w && yy < h && gray[yy * w + xx] < v) gray[yy * w + xx] = v;
        }
      }
    }

    for (final d in drawings) {
      for (final l in d.shape) {
        for (var i = 1; i < l.length; i++) {
          final a = px(l[i - 1]), c = px(l[i]);
          final n = math.max(1, a.distanceTo(c).ceil());
          for (var s = 0; s <= n; s++) {
            dot(a.x + (c.x - a.x) * s / n, a.y + (c.y - a.y) * s / n, 90);
          }
        }
      }
    }
    final out = <int, math.Point<double>>{};
    points.forEach((i, p) => out[i] = px(p));
    return (width: w, height: h, gray: gray, spots: out);
  }
}
