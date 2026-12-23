import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pixelfox_core/engine.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

/// Short loops of every gallery effect on the real sign, rendered once by
/// the same C++ engine the board runs, then played by the tiles.
class EffectFrames {
  static const frameCount = 24;
  static const loopMs = 4000;

  final PfEngine engine;
  final List<math.Point<double>?> leds;

  /// fx number -> frames (RGB bytes per LED).
  final Map<int, List<Uint8List>> frames = {};

  EffectFrames(this.engine, this.leds) {
    engine.layout(leds);
  }

  /// Effect number per gallery name (names the firmware doesn't have are
  /// left out).
  Map<String, int> get numbers {
    final names = engine.effectNames;
    return {for (var i = 0; i < names.length; i++) names[i]: i};
  }

  List<int> get zoneLeds => engine.zoneCounts();

  /// Renders the effects one by one, giving the screen a turn after each.
  Stream<int> renderAll(Iterable<int> fxs) async* {
    final counts = zoneLeds;
    for (final fx in fxs) {
      if (frames.containsKey(fx)) continue;
      engine.loadShow(effectPreview(fx, '').encode(zoneLeds: counts));
      frames[fx] = [for (var f = 0; f < frameCount; f++) engine.render(f * loopMs ~/ frameCount)];
      yield fx;
      await Future<void>.delayed(Duration.zero);
    }
  }
}

/// A small stand-in sign (a rounded block of dots) when the board has no
/// map yet, so the gallery still shows the effects.
List<math.Point<double>?> demoSign({int w = 24, int h = 10}) => [
  for (var y = 0; y < h; y++)
    for (var x = 0; x < w; x++)
      if (!((x < 2 || x >= w - 2) && (y < 2 || y >= h - 2))) math.Point(x.toDouble(), y.toDouble()),
];
