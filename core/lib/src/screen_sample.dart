import 'dart:math' as math;
import 'dart:typed_data';

/// Live screen to sign (like a video wall): a part of the PC screen is laid
/// over the sign and every LED takes the colour under it. Pure maths here;
/// the app grabs the screen and sends the colours.

/// Where each LED reads the screen part, in pixels of a [w] x [h] picture.
/// The sign is fitted inside the picture keeping its shape (centred), so
/// nothing is stretched. LEDs without a position read nothing (null).
List<math.Point<int>?> ledSamplePoints(List<math.Point<double>?> leds, int w, int h) {
  final pts = leds.whereType<math.Point<double>>().toList();
  if (pts.isEmpty || w <= 0 || h <= 0) return List.filled(leds.length, null);
  var minX = pts.first.x, maxX = pts.first.x, minY = pts.first.y, maxY = pts.first.y;
  for (final p in pts) {
    minX = math.min(minX, p.x);
    maxX = math.max(maxX, p.x);
    minY = math.min(minY, p.y);
    maxY = math.max(maxY, p.y);
  }
  final sw = math.max(maxX - minX, 1e-9), sh = math.max(maxY - minY, 1e-9);
  final scale = math.min((w - 1) / sw, (h - 1) / sh);
  final ox = (w - 1 - sw * scale) / 2, oy = (h - 1 - sh * scale) / 2;
  return [
    for (final p in leds)
      p == null
          ? null
          : math.Point(((p.x - minX) * scale + ox).round().clamp(0, w - 1),
              ((p.y - minY) * scale + oy).round().clamp(0, h - 1)),
  ];
}

/// Colours for the strip (RGB, 3 bytes per LED) from a 32-bit picture
/// [pixels] (BGRA as Windows gives it, or RGBA with [bgra] false) of
/// [w] x [h] with [stride] bytes per row. Each LED averages a small square
/// ([radius] pixels around its point) so thin lines and noise don't blink.
Uint8List sampleLeds(Uint8List pixels, int w, int h, int stride, List<math.Point<int>?> points,
    {int radius = 1, bool bgra = true}) {
  final out = Uint8List(points.length * 3);
  final ri = bgra ? 2 : 0, bi = bgra ? 0 : 2;
  for (var i = 0; i < points.length; i++) {
    final p = points[i];
    if (p == null) continue;
    var r = 0, g = 0, b = 0, n = 0;
    for (var y = math.max(0, p.y - radius); y <= math.min(h - 1, p.y + radius); y++) {
      for (var x = math.max(0, p.x - radius); x <= math.min(w - 1, p.x + radius); x++) {
        final o = y * stride + x * 4;
        if (o + 3 >= pixels.length) continue;
        r += pixels[o + ri];
        g += pixels[o + 1];
        b += pixels[o + bi];
        n++;
      }
    }
    if (n == 0) continue;
    out[i * 3] = r ~/ n;
    out[i * 3 + 1] = g ~/ n;
    out[i * 3 + 2] = b ~/ n;
  }
  return out;
}
