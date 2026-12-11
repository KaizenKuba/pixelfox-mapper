import 'dart:typed_data';

/// A single-channel 8-bit image (brightness only). Camera frames are
/// turned into this before decoding.
class GrayImage {
  final int width;
  final int height;
  final Uint8List data;

  GrayImage(this.width, this.height, [Uint8List? data])
      : data = data ?? Uint8List(width * height) {
    if (this.data.length != width * height) {
      throw ArgumentError('data length ${this.data.length} != $width*$height');
    }
  }

  int at(int x, int y) => data[y * width + x];

  /// From interleaved RGB or RGBA bytes (Rec. 601 luma).
  factory GrayImage.fromRgb(int width, int height, Uint8List bytes,
      {int channels = 3}) {
    final out = Uint8List(width * height);
    for (var i = 0, j = 0; i < out.length; i++, j += channels) {
      out[i] = (bytes[j] * 77 + bytes[j + 1] * 150 + bytes[j + 2] * 29) >> 8;
    }
    return GrayImage(width, height, out);
  }

  /// Box downscale by an integer factor (phones shoot 12 MP; decoding
  /// needs far less).
  GrayImage downscale(int factor) {
    if (factor <= 1) return this;
    final w = width ~/ factor, h = height ~/ factor;
    final out = Uint8List(w * h);
    final area = factor * factor;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var sum = 0;
        for (var dy = 0; dy < factor; dy++) {
          final row = (y * factor + dy) * width + x * factor;
          for (var dx = 0; dx < factor; dx++) {
            sum += data[row + dx];
          }
        }
        out[y * w + x] = sum ~/ area;
      }
    }
    return GrayImage(w, h, out);
  }

  /// Turns the image clockwise by [quarterTurns] x 90 degrees. Phone
  /// camera streams come in the sensor's own (sideways) orientation.
  GrayImage rotate(int quarterTurns) {
    final q = quarterTurns % 4;
    if (q == 0) return this;
    final w = q.isOdd ? height : width, h = q.isOdd ? width : height;
    final out = Uint8List(w * h);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final (nx, ny) = switch (q) {
          1 => (height - 1 - y, x),
          2 => (width - 1 - x, height - 1 - y),
          _ => (y, width - 1 - x),
        };
        out[ny * w + nx] = data[y * width + x];
      }
    }
    return GrayImage(w, h, out);
  }
}
