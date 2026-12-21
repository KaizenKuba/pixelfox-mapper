import 'dart:math' as math;

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

typedef P = math.Point<double>;

void main() {
  test('LEDs every pitch along a drawn line, whole LEDs only', () {
    // 100 mm at 33.3 mm pitch: 3 LEDs, centred in each cut unit.
    final s = StripDrawing.of([
      [const P(0, 0), const P(100, 0)]
    ], 1000 / 30);
    expect(s.leds, hasLength(3));
    expect(s.leds.first.x, closeTo(1000 / 30 / 2, 1e-9));
    expect(s.pieces, hasLength(1));
    expect(s.joints, 0);
  });

  test('a sharp corner is a cut: two pieces and one joint', () {
    final s = StripDrawing.of([
      [const P(0, 0), const P(0, 100), const P(30, 100), const P(30, 0)]
    ], 10);
    // Two U-turn corners of 90 degrees: three pieces.
    expect(s.pieces, hasLength(3));
    expect(s.joints, 2);
    expect(s.solderPoints, 4);
    expect(s.leds, hasLength(10 + 3 + 10));
  });

  test('a gentle bend is not a cut', () {
    final s = StripDrawing.of([
      [const P(0, 0), const P(100, 0), const P(200, 20)]
    ], 10);
    expect(s.pieces, hasLength(1));
  });

  test('separate lines are joined by wire; ordering cuts the wire length', () {
    final runs = [
      [const P(0, 0), const P(0, 100)],
      [const P(200, 0), const P(200, 100)],
      [const P(20, 0), const P(20, 100)],
    ];
    final s = StripDrawing.of(runs, 10);
    expect(s.joints, 2);
    final better = StripDrawing.of(orderRuns(runs), 10);
    expect(better.wireMm, lessThan(s.wireMm));
    // Second line reversed: the strip goes down, then up (short wire).
    expect(better.wireMm, closeTo(20 + 180, 1e-9));
  });

  test('a line shorter than one LED is reported', () {
    final s = StripDrawing.of([
      [const P(0, 0), const P(5, 0)]
    ], 33);
    expect(s.leds, isEmpty);
    expect(s.tooShort, 1);
  });

  test('a drawn strip decides the metres of the group', () {
    final g = PlanGroup(
        name: 'Zorro',
        componentId: 'led-ws2812b-5v-30',
        lengthM: 9,
        strip: [
          [const P(0, 0), const P(0, 1000)]
        ]);
    final r = measureGroup(g, defaultLibrary());
    expect(r.pixels, 30);
    expect(PlanGroup.fromJson(g.toJson()).strip.single, hasLength(2));
  });

  test('the LED map puts the LEDs on the drawn strip', () {
    final g = PlanGroup(
        name: 'A',
        componentId: 'led-ws2812b-5v-30',
        shape: [
          [const P(0, 0), const P(100, 0), const P(100, 1000), const P(0, 1000), const P(0, 0)]
        ],
        strip: [
          [const P(50, 0), const P(50, 1000)]
        ]);
    final l = SignLayout.fromResult(planSign(SignPlan(title: 't', groups: [g]), defaultLibrary()));
    expect(l.pixelCount, 30);
    expect(l.points.values.every((p) => p.x == 50), isTrue);
  });

  List<P> box(double w, double h) => [const P(0, 0), P(w, 0), P(w, h), P(0, h), const P(0, 0)];

  test('Proponer: strips spaced centre to centre, ends just inside the edge', () {
    final r = autoStrips([box(90, 200)], spacingMm: 30, widthMm: 10, edgeMm: 5, endGapMm: 15, direction: StripDirection.vertical);
    expect(r.map((l) => l.first.x), [15, 45, 75]);
    // Against the cut-out only the 5 mm edge: the wire runs behind.
    expect(r.first.first.y, 5);
    expect(r.first.last.y, 195);
    expect(r[1].first.y, 195); // zig-zag
  });

  test('Proponer: a narrow piece gets one strip down its middle, end to end', () {
    final r = autoStrips([box(300, 40)], spacingMm: 30, widthMm: 10, edgeMm: 5, endGapMm: 15);
    expect(r, hasLength(1));
    final xs = [r.single.first.x, r.single.last.x]..sort();
    expect(r.single.first.y, closeTo(20, 1));
    expect(xs.first, closeTo(5, 1.5));
    expect(xs.last, closeTo(295, 1.5));
  });

  test('Proponer: a ring (the O) gets one strip around, opened to solder', () {
    List<P> circle(double r) => [for (var i = 0; i <= 72; i++) P(200 + r * math.cos(i * math.pi / 36), 200 + r * math.sin(i * math.pi / 36))];
    final r = autoStrips([circle(100), circle(60)], spacingMm: 30, widthMm: 10, edgeMm: 5, endGapMm: 15);
    expect(r, hasLength(1));
    final s = StripDrawing.of(r, 1000 / 30);
    // About the middle circle (r = 80, 503 mm) minus the opening.
    expect(s.stripM, inInclusiveRange(0.40, 0.50));
    expect(s.pieces, hasLength(1));
  });

  test('Proponer: wide pieces get parallel strips along their long side, at any angle', () {
    // A 60 x 300 bar turned 45 degrees: strips run along it, not across.
    final c = math.cos(math.pi / 4), sn = math.sin(math.pi / 4);
    P t(double x, double y) => P(x * c - y * sn, x * sn + y * c);
    final bar = [t(0, 0), t(300, 0), t(300, 70), t(0, 70), t(0, 0)];
    final r = autoStrips([bar], spacingMm: 30, widthMm: 10, edgeMm: 5, endGapMm: 15, direction: StripDirection.along);
    expect(r, hasLength(2));
    for (final l in r) {
      expect(l.first.distanceTo(l.last), closeTo(290, 1));
    }
  });

  test('at a corner the strip is cut with room to solder on each side', () {
    final s = StripDrawing.of([
      [const P(0, 0), const P(0, 100), const P(100, 100)]
    ], 10, endGapMm: 15);
    expect(s.pieces, hasLength(2));
    expect(s.leds, hasLength(8 + 8));
    expect(s.wireMm, closeTo(math.sqrt(2) * 15, 1e-9));
  });

  test('warns about LEDs outside the cut-out and strips too close', () {
    final s = StripDrawing.of([
      [const P(10, 10), const P(10, 190)],
      [const P(15, 10), const P(15, 190)],
      [const P(200, 10), const P(200, 190)],
    ], 10, widthMm: 10, shape: [box(90, 200)]);
    expect(s.tooClose, 2);
    expect(s.outside, 18);
    expect(s.hasWarnings, isTrue);
  });

  test('a strip a little over the cut-out edge is not a warning (glued by hand)', () {
    final s = StripDrawing.of([
      [const P(93, 10), const P(93, 190)],
      [const P(100, 10), const P(100, 190)],
    ], 10, shape: [box(90, 200)]);
    expect(s.outside, 18, reason: '3 mm over is fine, 10 mm over is reported');
    final strict = StripDrawing.of([
      [const P(93, 10), const P(93, 190)],
    ], 10, outsideTolMm: 0, shape: [box(90, 200)]);
    expect(strict.outside, 18);
  });

  test('counts shapes left without strip (too small)', () {
    final small = [const P(500, 0), const P(520, 0), const P(520, 30), const P(500, 30), const P(500, 0)];
    final shape = [box(90, 200), small];
    final r = autoStrips(shape, spacingMm: 30, widthMm: 10, edgeMm: 5, endGapMm: 15);
    expect(piecesWithoutStrip(shape, r), 1);
  });

  test('parallel strips closer than a strip width are flagged even with LEDs out of phase', () {
    final s = StripDrawing.of([
      [const P(0, 0), const P(0, 1000)],
      [const P(4, 50), const P(4, 1000)],
    ], 100, widthMm: 10);
    expect(s.tooClose, 2);
  });

  test('a piece eaten by the room to solder counts as too short', () {
    final s = StripDrawing.of([
      [const P(0, 0), const P(0, 100), const P(20, 100), const P(20, 0)]
    ], 10, endGapMm: 15);
    expect(s.tooShort, 1);
  });
}
