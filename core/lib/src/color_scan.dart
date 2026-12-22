import 'dart:typed_data';

import 'gray_image.dart';

/// Colour scan: scanning with the room lights on.
///
/// White LEDs bloom on a phone photo, and a lit workshop washes out the
/// difference between "on" and "off". In a colour scan the sign shows
/// its scan frames in green, and the app reads how green each spot is
/// (the camera's colour signal) instead of how bright it is. Lamps,
/// daylight and warm bulbs are almost free of green, so the room light
/// drops out and only the LEDs are left.

/// How strongly the green signal is stretched to 0..255.
const colorScanGain = 2;

/// Turns a scan frame (3 bytes per LED) into its green version: every lit
/// LED shows green at 3/4 of its brightest channel, so white 160 becomes
/// green 120. Green alone is bright on the camera and blooms less.
Uint8List toGreenScan(Uint8List rgb) {
  final out = Uint8List(rgb.length);
  for (var i = 0; i + 2 < rgb.length; i += 3) {
    var m = rgb[i];
    if (rgb[i + 1] > m) m = rgb[i + 1];
    if (rgb[i + 2] > m) m = rgb[i + 2];
    out[i + 1] = (m * 3) ~/ 4;
  }
  return out;
}

int _clamp(int v) => v < 0 ? 0 : (v > 255 ? 255 : v);

/// How green each spot of a YUV 4:2:0 camera frame is ([width] x [height]
/// = size of the brightness plane). The image comes out at the colour
/// planes' size, half of [width] and [height]: the scan downscales by 2
/// anyway.
///
/// Green has both colour values (U and V) below 128; white, grey and warm
/// light keep them near or above 128.
GrayImage greenFromYuv420({
  required int width,
  required int height,
  required Uint8List u,
  required Uint8List v,
  required int uRowStride,
  required int vRowStride,
  int uPixelStride = 1,
  int vPixelStride = 1,
}) {
  final w = width ~/ 2, h = height ~/ 2;
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    final ur = y * uRowStride, vr = y * vRowStride;
    for (var x = 0; x < w; x++) {
      final cu = u[ur + x * uPixelStride], cv = v[vr + x * vPixelStride];
      out[y * w + x] = _clamp(((128 - cu) + (128 - cv)) * colorScanGain);
    }
  }
  return GrayImage(w, h, out);
}

/// How green each pixel of an RGB (or RGBA, [channels] = 4) frame is:
/// green minus the stronger of red and blue.
GrayImage greenFromRgb(int width, int height, Uint8List bytes, {int channels = 3}) {
  final out = Uint8List(width * height);
  for (var i = 0, j = 0; i < out.length; i++, j += channels) {
    final r = bytes[j], g = bytes[j + 1], b = bytes[j + 2];
    out[i] = _clamp((g - (r > b ? r : b)) * colorScanGain);
  }
  return GrayImage(width, height, out);
}
