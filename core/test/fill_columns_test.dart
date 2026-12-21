import 'dart:math' as math;

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

List<math.Point<double>> rect(double x, double y, double w, double h) => [
      math.Point(x, y),
      math.Point(x + w, y),
      math.Point(x + w, y + h),
      math.Point(x, y + h),
      math.Point(x, y),
    ];

void main() {
  test('columns every 30 mm inside a shape, centred, up and down', () {
    final cols = fillColumns([rect(0, 0, 90, 200)], 30);
    expect(cols, hasLength(3));
    expect(cols.map((c) => c.first.x), [15, 45, 75]);
    // First goes down, the next one up (zig-zag, one strip).
    expect(cols[0].first.y, 0);
    expect(cols[1].first.y, 200);
    expect(fillLengthM([rect(0, 0, 90, 200)], 3), closeTo(0.6, 1e-9));
  });

  test('a narrow piece still gets one column in the middle', () {
    final cols = fillColumns([rect(0, 0, 12, 100)], 30);
    expect(cols, hasLength(1));
    expect(cols.single.first.x, 6);
  });

  test('every piece of a group is filled on its own, left to right', () {
    // Two small triangles far apart: a 30 mm grid over the whole group
    // would miss them.
    final a = [const math.Point(100.0, 0.0), const math.Point(120.0, 0.0), const math.Point(110.0, 40.0), const math.Point(100.0, 0.0)];
    final b = [const math.Point(0.0, 0.0), const math.Point(20.0, 0.0), const math.Point(10.0, 40.0), const math.Point(0.0, 0.0)];
    final cols = fillColumns([a, b], 30);
    expect(cols, hasLength(2));
    expect(cols[0].first.x, closeTo(10, 1e-9));
    expect(cols[1].first.x, closeTo(110, 1e-9));
  });

  test('holes stay dark (the inside of an O)', () {
    final outer = rect(0, 0, 90, 90), hole = rect(30, 30, 30, 30);
    final cols = fillColumns([outer, hole], 30);
    // The middle column is split around the hole.
    final middle = cols.where((c) => (c.first.x - 45).abs() < 1e-6).toList();
    expect(middle, hasLength(2));
    expect(fillLengthM([outer, hole], 3), closeTo((90 + 90 + 60) / 1000, 1e-9));
  });

  test('fill groups with a drawing count the real columns, not area / spacing', () {
    final g = PlanGroup(
        name: 'Zorro', componentId: 'led-ws2812b-5v-30', mode: GroupMode.fill, spacingCm: 3, shape: [rect(0, 0, 12, 100)]);
    final r = measureGroup(g, defaultLibrary());
    // One 10 cm column (area / spacing would give 4 cm).
    expect(r.metres, closeTo(0.1, 1e-9));
    expect(r.pixels, 3);
  });

  test('the LED map puts fill LEDs on the columns', () {
    final plan = SignPlan.example().copyWith(groups: [
      PlanGroup(
          name: 'Caja', componentId: 'led-ws2812b-5v-30', mode: GroupMode.fill, spacingCm: 3, shape: [rect(0, 0, 90, 1000)]),
    ]);
    final l = SignLayout.fromResult(planSign(plan, defaultLibrary()));
    final xs = l.spots.whereType<math.Point<double>>().map((p) => p.x.round()).toSet();
    expect(xs, {15, 45, 75});
  });

  test('open strokes are not filled, and the quote falls back to area / spacing', () {
    final open = [math.Point(0.0, 0.0), math.Point(90.0, 0.0), math.Point(90.0, 200.0), math.Point(0.0, 200.0)];
    expect(fillColumns([open], 30), isEmpty);
    final g = PlanGroup(
        name: 'A', componentId: 'led-ws2812b-5v-30', mode: GroupMode.fill, areaM2: 0.03, spacingCm: 3, shape: [open]);
    expect(measureGroup(g, defaultLibrary()).metres, closeTo(1, 1e-9));
  });
}
