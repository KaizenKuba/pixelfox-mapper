import 'dart:math' as math;
import 'dart:typed_data';

/// LED positions plus the parts of the sign (each letter, each fox
/// polygon). Effects use this to move over the real shape.
class ShapeLayout {
  final int ledCount;

  /// Normalised position per LED: x in 0..1, y in 0..aspect (same scale).
  /// null = LED not on the map (stays dark).
  final List<math.Point<double>?> pos;

  /// Shape number per LED (-1 when not on the map).
  final Int32List shapeOf;

  /// LED numbers of each shape, in strip order.
  final List<List<int>> shapes;

  /// Height / width of the sign.
  final double aspect;

  ShapeLayout._(this.ledCount, this.pos, this.shapeOf, this.shapes, this.aspect);

  /// [points] maps LED number -> position in any units (photo pixels,
  /// grid cells). A new shape starts where the strip jumps further than
  /// [jumpFactor] x the usual LED spacing (a wire between two letters).
  factory ShapeLayout.fromPoints(int ledCount, Map<int, math.Point<double>> points,
      {double jumpFactor = 2.5}) {
    if (points.isEmpty) throw ArgumentError('no points');
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    points.forEach((_, p) {
      minX = math.min(minX, p.x);
      minY = math.min(minY, p.y);
      maxX = math.max(maxX, p.x);
      maxY = math.max(maxY, p.y);
    });
    final span = math.max(1e-9, math.max(maxX - minX, maxY - minY));
    final w = math.max(1e-9, maxX - minX);
    final pos = List<math.Point<double>?>.filled(ledCount, null);
    points.forEach((i, p) {
      if (i >= 0 && i < ledCount) {
        pos[i] = math.Point((p.x - minX) / w, (p.y - minY) / w);
      }
    });
    final aspect = (maxY - minY) / w;

    // Typical step between neighbours on the strip.
    final steps = <double>[];
    math.Point<double>? prev;
    for (final p in pos) {
      if (p == null) continue;
      if (prev != null) steps.add(prev.distanceTo(p));
      prev = p;
    }
    steps.sort();
    final typical = steps.isEmpty ? 1.0 : math.max(1e-6, steps[steps.length ~/ 2]);

    final shapeOf = Int32List(ledCount)..fillRange(0, ledCount, -1);
    final shapes = <List<int>>[];
    prev = null;
    for (var i = 0; i < ledCount; i++) {
      final p = pos[i];
      if (p == null) continue;
      if (prev == null || prev.distanceTo(p) > typical * jumpFactor) shapes.add(<int>[]);
      shapes.last.add(i);
      shapeOf[i] = shapes.length - 1;
      prev = p;
    }
    // Tiny pieces (1-2 LEDs) join a neighbouring shape.
    for (var s = shapes.length - 1; s >= 0 && shapes.length > 1; s--) {
      if (shapes[s].length >= 3) continue;
      final into = s > 0 ? s - 1 : 1;
      if (into < s) {
        shapes[into].addAll(shapes[s]);
      } else {
        shapes[into].insertAll(0, shapes[s]);
      }
      shapes.removeAt(s);
    }
    for (var k = 0; k < shapes.length; k++) {
      for (final i in shapes[k]) {
        shapeOf[i] = k;
      }
    }
    if (span <= 0) throw StateError('bad layout');
    return ShapeLayout._(ledCount, pos, shapeOf, shapes, aspect);
  }

  int get shapeCount => shapes.length;

  /// Top and bottom (y) of each shape.
  late final List<(double, double)> shapeSpan = [
    for (final sh in shapes)
      sh.fold<(double, double)>((double.infinity, -double.infinity),
          (a, i) => (math.min(a.$1, pos[i]!.y), math.max(a.$2, pos[i]!.y)))
  ];

  /// Shape centre, for ordering and ripples.
  math.Point<double> centre(int shape) {
    var x = 0.0, y = 0.0;
    for (final i in shapes[shape]) {
      x += pos[i]!.x;
      y += pos[i]!.y;
    }
    return math.Point(x / shapes[shape].length, y / shapes[shape].length);
  }
}

/// A Pixel Fox effect. [render] writes 0..1 RGB for every LED.
abstract class ShapeEffect {
  String get id;
  void render(ShapeLayout l, double t, Float32List rgb);
}

// ---------- colour helpers ----------

void _hsv(Float32List out, int i, double h, double s, double v) {
  h = h - h.floorToDouble();
  final k = h * 6, f = k - k.floor();
  final p = v * (1 - s), q = v * (1 - s * f), u = v * (1 - s * (1 - f));
  double r, g, b;
  switch (k.floor() % 6) {
    case 0:
      (r, g, b) = (v, u, p);
    case 1:
      (r, g, b) = (q, v, p);
    case 2:
      (r, g, b) = (p, v, u);
    case 3:
      (r, g, b) = (p, q, v);
    case 4:
      (r, g, b) = (u, p, v);
    default:
      (r, g, b) = (v, p, q);
  }
  out[i * 3] = r;
  out[i * 3 + 1] = g;
  out[i * 3 + 2] = b;
}

double _hash(int x, int y) {
  var h = x * 374761393 + y * 668265263;
  h = (h ^ (h >> 13)) * 1274126177;
  h = h ^ (h >> 16);
  return (h & 0xFFFF) / 0xFFFF;
}

/// Smooth 2D value noise, 0..1.
double noise2(double x, double y) {
  final xi = x.floor(), yi = y.floor();
  final xf = x - xi, yf = y - yi;
  final u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf);
  final a = _hash(xi, yi), b = _hash(xi + 1, yi);
  final c = _hash(xi, yi + 1), d = _hash(xi + 1, yi + 1);
  return (a + (b - a) * u) + ((c + (d - c) * u) - (a + (b - a) * u)) * v;
}

// ---------- effects ----------

/// A soft band of light sweeps across the sign; its angle turns slowly
/// and colour shifts along the way.
class SweepEffect implements ShapeEffect {
  @override
  String get id => 'sweep';
  final double speed;
  SweepEffect({this.speed = 0.35});

  @override
  void render(ShapeLayout l, double t, Float32List rgb) {
    final ang = t * 0.15;
    final ca = math.cos(ang), sa = math.sin(ang);
    final reach = 1 + l.aspect;
    final p = ((t * speed) % 1.6 - 0.3) * reach;
    for (var i = 0; i < l.ledCount; i++) {
      final q = l.pos[i];
      if (q == null) continue;
      final proj = (q.x - 0.5) * ca + (q.y - l.aspect / 2) * sa + reach / 2;
      final d = proj - p;
      // Bright head, long warm tail behind it.
      final head = math.exp(-(d * d) / 0.004);
      final tail = d < 0 ? math.exp(d / 0.35) * 0.6 : 0.0;
      final v = math.min(1.0, head + tail + 0.16);
      // Slow rainbow over the whole sign, white-hot where the band is.
      _hsv(rgb, i, q.x * 0.5 + q.y * 0.3 + t * 0.05, 1 - head * 0.8, v);
    }
  }
}

/// Flames rise from the bottom of the sign and flicker.
class FireEffect implements ShapeEffect {
  @override
  String get id => 'fire';

  @override
  void render(ShapeLayout l, double t, Float32List rgb) {
    for (var i = 0; i < l.ledCount; i++) {
      final q = l.pos[i];
      if (q == null) continue;
      final (top, bottom) = l.shapeSpan[l.shapeOf[i]];
      final local = (q.y - top) / math.max(1e-6, bottom - top);
      // Each letter / part burns on its own, plus a bit of the whole sign.
      final up = local * 0.7 + q.y / math.max(1e-6, l.aspect) * 0.3; // 1 at the bottom
      final n = noise2(q.x * 6, q.y * 5 + t * 2.2) * 0.65 + noise2(q.x * 13, q.y * 11 + t * 4.1) * 0.35;
      final heat = (up * 1.15 + n * 0.9 - 0.55).clamp(0.0, 1.0);
      // black -> red -> orange -> yellow-white
      rgb[i * 3] = math.min(1.0, heat * 2.2);
      rgb[i * 3 + 1] = math.max(0.0, math.min(1.0, (heat - 0.35) * 1.6));
      rgb[i * 3 + 2] = math.max(0.0, (heat - 0.8) * 2.5);
    }
  }
}

/// Shapes (letters, fox polygons) light up one after another, left to
/// right, each in its own colour, then fade.
class ShapeChaseEffect implements ShapeEffect {
  @override
  String get id => 'chase';
  final double step;
  ShapeChaseEffect({this.step = 0.18});

  List<int>? _order;
  ShapeLayout? _for;

  @override
  void render(ShapeLayout l, double t, Float32List rgb) {
    if (!identical(_for, l)) {
      _for = l;
      final idx = List<int>.generate(l.shapeCount, (s) => s);
      final c = [for (var s = 0; s < l.shapeCount; s++) l.centre(s)];
      idx.sort((a, b) => (c[a].x + c[a].y * 0.3).compareTo(c[b].x + c[b].y * 0.3));
      _order = List<int>.filled(l.shapeCount, 0);
      for (var k = 0; k < idx.length; k++) {
        _order![idx[k]] = k;
      }
    }
    final n = l.shapeCount;
    final cycle = n * step + 1.5;
    final tc = t % cycle;
    final round = (t / cycle).floor();
    for (var i = 0; i < l.ledCount; i++) {
      final s = l.shapeOf[i];
      if (s < 0) continue;
      final k = _order![s];
      final on = tc - k * step; // seconds since this shape lit
      double v;
      if (on < 0) {
        v = 0.08;
      } else if (on < 0.12) {
        v = on / 0.12;
      } else {
        v = math.max(0.35, math.exp(-(on - 0.12) * 0.9));
      }
      if (tc > cycle - 1.0) v *= (cycle - tc).clamp(0.0, 1.0);
      _hsv(rgb, i, round * 0.21 + k / n * 0.6, on < 0.2 && on >= 0 ? 0.3 : 0.85, v);
    }
  }
}

/// Rings of colour spread from the centre of each part in turn.
class RippleEffect implements ShapeEffect {
  @override
  String get id => 'ripple';

  @override
  void render(ShapeLayout l, double t, Float32List rgb) {
    final n = l.shapeCount;
    final period = 1.6;
    final k = (t / period).floor();
    final local = t % period;
    // Two ripples alive at once: current and previous.
    final srcA = l.centre((k * 7) % n), srcB = l.centre(((k - 1) * 7) % n);
    for (var i = 0; i < l.ledCount; i++) {
      final q = l.pos[i];
      if (q == null) continue;
      double ring(math.Point<double> c, double age) {
        final r = age * 0.55;
        final d = q.distanceTo(c) - r;
        return math.exp(-(d * d) / 0.010) * math.max(0.0, 1 - age / 3.2);
      }

      final a = ring(srcA, local), b = ring(srcB, local + period);
      final v = math.min(1.0, a + b * 0.8 + 0.14);
      _hsv(rgb, i, (a >= b ? k : k - 1) * 0.13 + q.x * 0.1, 0.8, v);
    }
  }
}

/// Plays effects one after another with a soft cross-fade.
class AutoShowEffect implements ShapeEffect {
  @override
  String get id => 'show';
  final List<ShapeEffect> effects;
  final double hold;
  final double fade;

  AutoShowEffect({List<ShapeEffect>? effects, this.hold = 9, this.fade = 1.5})
      : effects = effects ?? [SweepEffect(), ShapeChaseEffect(), FireEffect(), RippleEffect()];

  Float32List _bufA = Float32List(0), _bufB = Float32List(0);

  @override
  void render(ShapeLayout l, double t, Float32List rgb) {
    if (_bufA.length != rgb.length) {
      _bufA = Float32List(rgb.length);
      _bufB = Float32List(rgb.length);
    }
    final slot = hold + fade;
    final k = (t / slot).floor();
    final inSlot = t - k * slot;
    final cur = effects[k % effects.length];
    _bufA.fillRange(0, _bufA.length, 0);
    cur.render(l, t, _bufA);
    if (inSlot < hold) {
      rgb.setAll(0, _bufA);
      return;
    }
    final next = effects[(k + 1) % effects.length];
    _bufB.fillRange(0, _bufB.length, 0);
    next.render(l, t, _bufB);
    final m = (inSlot - hold) / fade;
    final e = m * m * (3 - 2 * m);
    for (var j = 0; j < rgb.length; j++) {
      rgb[j] = _bufA[j] * (1 - e) + _bufB[j] * e;
    }
  }
}

/// All built-in Pixel Fox effects, by id.
List<ShapeEffect> pixelFoxEffects() =>
    [AutoShowEffect(), SweepEffect(), FireEffect(), ShapeChaseEffect(), RippleEffect()];

/// 0..1 floats -> RGB bytes with brightness and gamma (LEDs look more
/// natural with gamma 2.2).
Uint8List toRgbBytes(Float32List rgb, {double brightness = 1, double gamma = 2.2}) {
  final out = Uint8List(rgb.length);
  for (var j = 0; j < rgb.length; j++) {
    final v = rgb[j].clamp(0.0, 1.0);
    out[j] = (math.pow(v, gamma) * brightness * 255).round();
  }
  return out;
}
