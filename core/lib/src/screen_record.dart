import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'studio.dart';

/// "Grabar pantalla" (v0.33): a part of the PC screen is recorded for a few
/// seconds at the sign's LED positions and kept as a studio picture with
/// one row per LED (strip order) and one column per frame. On the timeline
/// it is a normal picture clip, so it loops, takes part in the show and is
/// stored on the ESP32 with it: the sign plays it without the PC.

/// Most frames a recording keeps (= picture columns the board gets).
const int recordMaxFrames = 600;

/// Longest recording, seconds.
const int recordMaxSeconds = 40;

/// Frames per second for a recording of [seconds]: smooth (20 fps) when it
/// is short, fewer when it is long so it fits in [recordMaxFrames].
int recordFps(int seconds) {
  if (seconds <= 0) return 20;
  return math.max(1, math.min(20, recordMaxFrames ~/ seconds));
}

/// Picture of a recording: [frames] are RGB colours of LED 0..n-1, one
/// frame per column. A frame shorter than [ledCount] LEDs is filled with
/// black.
StudioImage recordingImage(String id, String name, List<Uint8List> frames, int ledCount) {
  if (frames.isEmpty || frames.length > recordMaxFrames) {
    throw ArgumentError.value(frames.length, 'frames', 'must be 1..$recordMaxFrames');
  }
  if (ledCount <= 0) throw ArgumentError.value(ledCount, 'ledCount');
  final im = img.Image(width: frames.length, height: ledCount, numChannels: 3);
  for (var x = 0; x < frames.length; x++) {
    final f = frames[x];
    for (var y = 0; y < ledCount; y++) {
      final o = y * 3;
      if (o + 2 >= f.length) break;
      im.setPixelRgb(x, y, f[o], f[o + 1], f[o + 2]);
    }
  }
  return StudioImage(id, name, im);
}
