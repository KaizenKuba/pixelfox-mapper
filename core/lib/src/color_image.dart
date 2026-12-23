import 'dart:typed_data';

import 'gray_image.dart';

/// A colour photo kept as brightness (Y) and the two colour signals
/// (U = blue minus brightness, V = red minus brightness), all planes at
/// the same size. Phone cameras deliver YUV, so nothing is converted to
/// RGB on the phone.
class ColorImage {
  final int width;
  final int height;
  final Uint8List y;
  final Uint8List u;
  final Uint8List v;

  ColorImage(this.width, this.height, this.y, this.u, this.v) {
    final n = width * height;
    if (y.length != n || u.length != n || v.length != n) {
      throw ArgumentError('plane size != $width*$height');
    }
  }

  /// The brightness plane alone.
  GrayImage get gray => GrayImage(width, height, y);

  int _clamp(double x) => x < 0 ? 0 : (x > 255 ? 255 : x.round());

  /// From interleaved RGB or RGBA bytes (BT.601, full range).
  factory ColorImage.fromRgb(int width, int height, Uint8List bytes, {int channels = 3}) {
    final n = width * height;
    final y = Uint8List(n), u = Uint8List(n), v = Uint8List(n);
    for (var i = 0, j = 0; i < n; i++, j += channels) {
      final r = bytes[j], g = bytes[j + 1], b = bytes[j + 2];
      y[i] = (r * 77 + g * 150 + b * 29) >> 8;
      u[i] = _c8(128 + ((-43 * r - 85 * g + 128 * b) >> 8));
      v[i] = _c8(128 + ((128 * r - 107 * g - 21 * b) >> 8));
    }
    return ColorImage(width, height, y, u, v);
  }

  static int _c8(int x) => x < 0 ? 0 : (x > 255 ? 255 : x);

  /// From a YUV 4:2:0 camera frame ([width] x [height] = brightness
  /// plane). The result has the colour planes' size (half of each side);
  /// the brightness plane is averaged down to match.
  factory ColorImage.fromYuv420({
    required int width,
    required int height,
    required Uint8List yPlane,
    required int yRowStride,
    required Uint8List u,
    required Uint8List v,
    required int uRowStride,
    required int vRowStride,
    int uPixelStride = 1,
    int vPixelStride = 1,
    bool videoRange = false,
  }) {
    final w = width ~/ 2, h = height ~/ 2;
    final oy = Uint8List(w * h), ou = Uint8List(w * h), ov = Uint8List(w * h);
    for (var row = 0; row < h; row++) {
      final y0 = 2 * row * yRowStride, y1 = y0 + yRowStride;
      final ur = row * uRowStride, vr = row * vRowStride;
      for (var x = 0; x < w; x++) {
        final k = row * w + x;
        oy[k] = (yPlane[y0 + 2 * x] + yPlane[y0 + 2 * x + 1] + yPlane[y1 + 2 * x] +
                yPlane[y1 + 2 * x + 1]) >>
            2;
        ou[k] = u[ur + x * uPixelStride];
        ov[k] = v[vr + x * vPixelStride];
      }
    }
    if (videoRange) _toFullRange(oy, ou, ov);
    return ColorImage(w, h, oy, ou, ov);
  }

  /// iPhone frames use "video range" (brightness 16..235, colour
  /// 16..240): stretch them to the full 0..255 the scan expects.
  static void _toFullRange(Uint8List y, Uint8List u, Uint8List v) {
    for (var i = 0; i < y.length; i++) {
      y[i] = _c8(((y[i] - 16) * 255) ~/ 219);
      u[i] = _c8(128 + ((u[i] - 128) * 255) ~/ 224);
      v[i] = _c8(128 + ((v[i] - 128) * 255) ~/ 224);
    }
  }

  /// Box downscale by an integer factor.
  ColorImage downscale(int factor) {
    if (factor <= 1) return this;
    final w = width ~/ factor, h = height ~/ factor;
    Uint8List shrink(Uint8List p) {
      final out = Uint8List(w * h);
      final area = factor * factor;
      for (var yy = 0; yy < h; yy++) {
        for (var x = 0; x < w; x++) {
          var sum = 0;
          for (var dy = 0; dy < factor; dy++) {
            final row = (yy * factor + dy) * width + x * factor;
            for (var dx = 0; dx < factor; dx++) {
              sum += p[row + dx];
            }
          }
          out[yy * w + x] = sum ~/ area;
        }
      }
      return out;
    }

    return ColorImage(w, h, shrink(y), shrink(u), shrink(v));
  }

  /// Turns the image clockwise by [quarterTurns] x 90 degrees.
  ColorImage rotate(int quarterTurns) {
    if (quarterTurns % 4 == 0) return this;
    final gy = GrayImage(width, height, y).rotate(quarterTurns);
    final gu = GrayImage(width, height, u).rotate(quarterTurns);
    final gv = GrayImage(width, height, v).rotate(quarterTurns);
    return ColorImage(gy.width, gy.height, gy.data, gu.data, gv.data);
  }

  /// Interleaved RGB bytes (for saving the photo or showing it).
  Uint8List toRgb() {
    final n = width * height;
    final out = Uint8List(n * 3);
    for (var i = 0; i < n; i++) {
      final yy = y[i].toDouble(), du = u[i] - 128.0, dv = v[i] - 128.0;
      out[i * 3] = _clamp(yy + 1.402 * dv);
      out[i * 3 + 1] = _clamp(yy - 0.344 * du - 0.714 * dv);
      out[i * 3 + 2] = _clamp(yy + 1.772 * du);
    }
    return out;
  }
}
