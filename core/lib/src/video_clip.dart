import 'dart:math' as math;
import 'dart:typed_data';

/// "Abrir video" (v0.37): a part of a video file on the PC becomes a
/// recording clip (one row per LED, one column per frame), like "Grabar
/// pantalla" but without playing the video on the screen. ffmpeg decodes
/// the video into small RGBA frames the shape of the sign; the app then
/// reads the colour under every LED (see sampleLeds).

/// How the video fills the sign.
enum VideoFit {
  /// The video covers the whole sign; what sticks out is cut off.
  cover,

  /// The whole video is on the sign, with black bars where it is narrower.
  contain,
}

/// Longest side of the decoded frames: plenty for a sign of a few hundred
/// LEDs and quick to decode.
const videoFrameSide = 96;

/// Size of the decoded frames for LEDs at [leds]: the sign's own shape,
/// longest side [side] (even numbers, as video filters like them).
(int, int) videoFrameSize(List<math.Point<double>?> leds, {int side = videoFrameSide}) {
  final pts = leds.whereType<math.Point<double>>().toList();
  if (pts.isEmpty) return (side, side);
  var minX = pts.first.x, maxX = pts.first.x, minY = pts.first.y, maxY = pts.first.y;
  for (final p in pts) {
    minX = math.min(minX, p.x);
    maxX = math.max(maxX, p.x);
    minY = math.min(minY, p.y);
    maxY = math.max(maxY, p.y);
  }
  final w = math.max(maxX - minX, 1e-9), h = math.max(maxY - minY, 1e-9);
  int even(double v) => math.max(2, (v / 2).round() * 2);
  return w >= h ? (even(side.toDouble()), even(side * h / w)) : (even(side * w / h), even(side.toDouble()));
}

/// ffmpeg arguments that write [seconds] seconds of [file] from [start]
/// as raw RGBA frames of [w] x [h] at [fps] to stdout.
List<String> videoDecodeArgs(String file, double start, double seconds, int w, int h, int fps,
    {VideoFit fit = VideoFit.cover}) {
  final scale = switch (fit) {
    VideoFit.cover => 'scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h',
    VideoFit.contain => 'scale=$w:$h:force_original_aspect_ratio=decrease,pad=$w:$h:(ow-iw)/2:(oh-ih)/2',
  };
  return [
    '-hide_banner',
    '-loglevel',
    'error',
    '-ss',
    start.toStringAsFixed(2),
    '-t',
    seconds.toStringAsFixed(2),
    '-i',
    file,
    '-an',
    '-vf',
    'fps=$fps,$scale',
    '-pix_fmt',
    'rgba',
    '-f',
    'rawvideo',
    '-',
  ];
}

/// ffmpeg arguments for one PNG picture of [file] at [at] seconds, [w]
/// pixels wide (for the dialog's thumbnail).
List<String> videoThumbArgs(String file, double at, {int w = 320}) => [
      '-hide_banner',
      '-loglevel',
      'error',
      '-ss',
      at.toStringAsFixed(2),
      '-i',
      file,
      '-frames:v',
      '1',
      '-vf',
      'scale=$w:-2',
      '-f',
      'image2pipe',
      '-vcodec',
      'png',
      '-',
    ];

/// Length of the video from ffmpeg's "-i" report ("Duration: 00:01:23.45"),
/// or null when ffmpeg did not find one (not a video, or a live stream).
Duration? parseFfmpegDuration(String report) {
  final m = RegExp(r'Duration:\s*(\d+):(\d\d):(\d\d)(?:\.(\d+))?').firstMatch(report);
  if (m == null) return null;
  final frac = m.group(4) ?? '0';
  final ms = (int.parse(frac.padRight(3, '0').substring(0, 3)));
  return Duration(
      hours: int.parse(m.group(1)!), minutes: int.parse(m.group(2)!), seconds: int.parse(m.group(3)!), milliseconds: ms);
}

/// Splits ffmpeg's raw RGBA output into frames of [w] x [h]; a cut-off
/// last frame is dropped.
List<Uint8List> splitRawFrames(Uint8List raw, int w, int h) {
  final size = w * h * 4;
  if (size <= 0) return const [];
  return [for (var o = 0; o + size <= raw.length; o += size) Uint8List.sublistView(raw, o, o + size)];
}
