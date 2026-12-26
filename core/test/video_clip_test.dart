import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  test('frames keep the shape of the sign', () {
    final wide = [const math.Point(0.0, 0.0), const math.Point(200.0, 50.0), null];
    expect(videoFrameSize(wide), (96, 24));
    final tall = [const math.Point(0.0, 0.0), const math.Point(30.0, 90.0)];
    expect(videoFrameSize(tall), (32, 96));
    expect(videoFrameSize(const []), (96, 96));
  });

  test('duration is read from the ffmpeg report', () {
    const report = '  Duration: 00:08:15.64, start: 0.000000, bitrate: 703 kb/s';
    expect(parseFfmpegDuration(report), const Duration(minutes: 8, seconds: 15, milliseconds: 640));
    expect(parseFfmpegDuration('Duration: N/A, bitrate: N/A'), isNull);
  });

  test('raw output is cut into whole frames', () {
    final raw = Uint8List(2 * 2 * 4 * 3 + 5);
    expect(splitRawFrames(raw, 2, 2).length, 3);
    expect(splitRawFrames(raw, 2, 2).first.length, 16);
  });

  test('cover crops and contain pads', () {
    final c = videoDecodeArgs('a.mp4', 1.5, 4, 96, 24, 20);
    expect(c, containsAllInOrder(['-ss', '1.50', '-t', '4.00', '-i', 'a.mp4']));
    expect(c.join(' '), contains('crop=96:24'));
    final p = videoDecodeArgs('a.mp4', 0, 4, 96, 24, 20, fit: VideoFit.contain);
    expect(p.join(' '), contains('pad=96:24'));
  });

  final ffmpeg = Process.runSync('which', ['ffmpeg']).exitCode == 0;
  test('a real video becomes LED colours (ffmpeg)', () async {
    final dir = Directory.systemTemp.createTempSync('pfvid');
    final file = '${dir.path}/red.mp4';
    // Two seconds: red on the left half, blue on the right.
    final made = await Process.run('ffmpeg', [
      '-loglevel', 'error', '-f', 'lavfi', '-i', 'color=red:s=64x32:d=2', '-f', 'lavfi', '-i',
      'color=blue:s=64x32:d=2', '-filter_complex', '[0][1]hstack', '-pix_fmt', 'yuv420p', file,
    ]);
    expect(made.exitCode, 0, reason: '${made.stderr}');
    final leds = [const math.Point(0.0, 0.0), const math.Point(10.0, 2.0), const math.Point(20.0, 5.0)];
    final (w, h) = videoFrameSize(leds);
    final run = await Process.run('ffmpeg', videoDecodeArgs(file, 0, 1, w, h, 10), stdoutEncoding: null);
    expect(run.exitCode, 0, reason: '${run.stderr}');
    final frames = splitRawFrames(Uint8List.fromList(run.stdout as List<int>), w, h);
    expect(frames.length, inInclusiveRange(9, 11));
    final pts = ledSamplePoints(leds, w, h);
    final rgb = sampleLeds(frames.first, w, h, w * 4, pts, bgra: false);
    expect(rgb[0], greaterThan(200)); // left LED red
    expect(rgb[2], lessThan(60));
    expect(rgb[8], greaterThan(200)); // right LED blue
    expect(rgb[6], lessThan(60));
    dir.deleteSync(recursive: true);
  }, skip: ffmpeg ? false : 'ffmpeg not installed');
}
