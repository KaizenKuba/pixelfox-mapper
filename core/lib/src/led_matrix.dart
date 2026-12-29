import 'dart:math' as math;

import 'led_map.dart';
import 'led_types.dart';

/// Where LED 1 of an LED matrix (screen) sits.
enum MatrixStart { topLeft, topRight, bottomLeft, bottomRight }

/// A rectangular LED matrix ("pantalla"): [width] x [height] LEDs wired
/// row by row (or column by column when [vertical]), starting at [start],
/// in zig-zag when [serpentine]. Same rules as WLED's 2D panel set-up
/// (Config > 2D), so the board and the app agree on every LED.
class MatrixLayout {
  final int width;
  final int height;
  final MatrixStart start;
  final bool vertical;
  final bool serpentine;

  /// WLED's biggest matrix side.
  static const maxSide = 128;

  const MatrixLayout(this.width, this.height,
      {this.start = MatrixStart.topLeft, this.vertical = false, this.serpentine = true});

  int get count => width * height;

  bool get isValid => width >= 2 && height >= 2 && width <= maxSide && height <= maxSide;

  bool get _bottom => start == MatrixStart.bottomLeft || start == MatrixStart.bottomRight;
  bool get _right => start == MatrixStart.topRight || start == MatrixStart.bottomRight;

  /// Grid cell (x right, y down) of every LED, in strip order. Copy of
  /// WS2812FX::setUpMatrix (WLED 16) for one panel.
  List<math.Point<int>> cells() {
    final h = vertical ? height : width; // LEDs along one line
    final v = vertical ? width : height; // number of lines
    final out = <math.Point<int>>[];
    for (var j = 0; j < v; j++) {
      for (var i = 0; i < h; i++) {
        final y = (vertical ? _right : _bottom) ? v - j - 1 : j;
        var x = (vertical ? _bottom : _right) ? h - i - 1 : i;
        if (serpentine && j.isOdd) x = h - x - 1;
        out.add(vertical ? math.Point(y, x) : math.Point(x, y));
      }
    }
    return out;
  }

  /// The matrix as a ledmap, its LEDs numbered from [firstLed].
  LedMap toLedMap(String name, {int firstLed = 0}) {
    final grid = List<int>.filled(count, -1);
    final c = cells();
    for (var k = 0; k < c.length; k++) {
      grid[c[k].y * width + c[k].x] = firstLed + k;
    }
    return LedMap(name, width, height, grid);
  }

  /// WLED's 2D panel set-up (Config > 2D) for this matrix, so WLED's own
  /// page shows the same corner, direction and zig-zag as Pixel Fox
  /// (Mamfred 29.12: "Pixel Fox builds the matrix the other way round").
  Map<String, dynamic> wledPanel() =>
      {'b': _bottom, 'r': _right, 'v': vertical, 's': serpentine, 'x': 0, 'y': 0, 'w': width, 'h': height};

  Map<String, dynamic> toJson() => {
        'w': width,
        'h': height,
        'start': start.name,
        'vertical': vertical,
        'serpentine': serpentine,
      };

  factory MatrixLayout.fromJson(Map<String, dynamic> j) => MatrixLayout(
        (j['w'] as num?)?.toInt() ?? 16,
        (j['h'] as num?)?.toInt() ?? 16,
        start: MatrixStart.values.firstWhere((s) => s.name == j['start'], orElse: () => MatrixStart.topLeft),
        vertical: j['vertical'] == true,
        serpentine: j['serpentine'] != false,
      );
}

/// Empty grid cells between the sign and a screen added next to it.
const matrixGap = 2;

/// One ledmap for a sign plus a screen on its own output: the screen's
/// LEDs come after the sign's [signLeds] LEDs and sit [matrixGap] cells
/// to the right of the sign, tops aligned. Without a sign map the result
/// is the screen alone.
LedMap signWithMatrix(LedMap? sign, int signLeds, MatrixLayout m, {String name = 'Pixel Fox'}) {
  if (sign == null || signLeds <= 0) return m.toLedMap(name);
  final screen = m.toLedMap(name, firstLed: signLeds);
  final left = sign.width + matrixGap;
  final w = left + m.width;
  final h = math.max(sign.height, m.height);
  final grid = List<int>.filled(w * h, -1);
  for (var y = 0; y < sign.height; y++) {
    for (var x = 0; x < sign.width; x++) {
      grid[y * w + x] = sign.ledAt(x, y);
    }
  }
  for (var y = 0; y < m.height; y++) {
    for (var x = 0; x < m.width; x++) {
      grid[y * w + left + x] = screen.ledAt(x, y);
    }
  }
  return LedMap(name, w, h, grid);
}

/// The sign's own part of a map made by [signWithMatrix]: LEDs from
/// [signLeds] on (the screen) are taken out and the empty right side cut
/// off, so sending the screen again does not add it twice.
LedMap signPart(LedMap map, int signLeds) {
  var w = 0, h = 0;
  for (var y = 0; y < map.height; y++) {
    for (var x = 0; x < map.width; x++) {
      final led = map.ledAt(x, y);
      if (led >= 0 && led < signLeds) {
        w = math.max(w, x + 1);
        h = math.max(h, y + 1);
      }
    }
  }
  final grid = List<int>.filled(w * h, -1);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final led = map.ledAt(x, y);
      if (led >= 0 && led < signLeds) grid[y * w + x] = led;
    }
  }
  return LedMap(map.name, w, h, grid);
}

/// GPIO pins offered for a screen's data line on an ESP32. 14, 15 and 32
/// are left out: the Pixel Fox microphone uses them.
const matrixPins = [16, 17, 18, 19, 21, 22, 23, 25, 26, 27, 33, 4, 5, 13, 12, 2];

/// More LEDs than this on one ESP32 output get slow (fewer frames per
/// second): the screen then needs more outputs or a smaller size.
const matrixLedsPerOutput = 1024;

/// What "Enviar al letrero" writes for a screen.
class MatrixSetup {
  /// LED outputs for cfg.json (see [ledOutputsCfg]).
  final List<LedOutput> outputs;

  /// The ledmap.json for the whole board.
  final LedMap map;

  /// /pfgroups.json: the LED groups the Studio offers as tracks.
  final List<({String name, int first, int last})> groups;

  /// First LED of the screen on the strip.
  final int firstLed;

  const MatrixSetup(this.outputs, this.map, this.groups, this.firstLed);

  String groupsJson() =>
      '{"groups":[${[for (final g in groups) '{"name":"${g.name}","leds":"${g.first}-${g.last}"}'].join(',')}]}';
}

/// Board settings for screen [m] on [pin]. Alone ([sign] null), the
/// screen gets the whole board (one output, its LED type kept). Next to a
/// sign, it becomes one more output after the sign's [current] outputs,
/// and the map holds both (the sign keeps its scanned shape).
MatrixSetup matrixSetup(MatrixLayout m, int pin, List<LedOutput> current,
    {LedMap? sign, String signName = 'Letrero', String screenName = 'Pantalla'}) {
  const ws2812b = LedOutput(type: 22, order: 0, pins: [2], count: 0);
  // A screen has one data pin: a clock-wire type (APA102…) can't be copied.
  final first = current.isNotEmpty ? current.first : ws2812b;
  final like = first.pins.length > 1 || (first.type >= 48 && first.type <= 63) ? ws2812b : first;
  if (sign == null) {
    final out = LedOutput(type: like.type, order: like.order, pins: [pin], count: m.count, rest: like.rest);
    return MatrixSetup([out], m.toLedMap('Pixel Fox'), [(name: screenName, first: 0, last: m.count - 1)], 0);
  }
  final signLeds = current.fold<int>(0, (s, o) => s + o.count);
  final screen = LedOutput(type: like.type, order: like.order, pins: [pin], count: m.count);
  return MatrixSetup(
    [...current, screen],
    signWithMatrix(sign, signLeds, m),
    [
      (name: signName, first: 0, last: signLeds - 1),
      (name: screenName, first: signLeds, last: signLeds + m.count - 1),
    ],
    signLeds,
  );
}

/// A problem with screen [m] on [pin] (Spanish, or English with [en]), or
/// null when it can be sent.
String? checkMatrix(MatrixLayout m, int pin, List<LedOutput> current, {required bool besideSign, bool en = false}) {
  String t(String es, String english) => en ? english : es;
  if (!m.isValid) {
    return t('El ancho y el alto van de 2 a ${MatrixLayout.maxSide} LED.',
        'Width and height go from 2 to ${MatrixLayout.maxSide} LEDs.');
  }
  final before = besideSign ? current.fold<int>(0, (s, o) => s + o.count) : 0;
  if (before + m.count > 4096) {
    return t('Son ${before + m.count} LED: una placa ESP32 maneja hasta 4096.',
        'That is ${before + m.count} LEDs: one ESP32 board drives up to 4096.');
  }
  if (besideSign && current.any((o) => o.pins.contains(pin))) {
    return t('El pin $pin ya lo usa el letrero: elige otro.', 'Pin $pin is already used by the sign: pick another.');
  }
  return null;
}
