import 'dart:math' as math;

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

typedef P = math.Point<double>;

List<P> rect(double x, double y, double w, double h) =>
    [P(x, y), P(x + w, y), P(x + w, y + h), P(x, y + h), P(x, y)];

void main() {
  test('board = biggest closed cut line, spacer = guide length, film = front', () {
    // A 1000 x 500 mm board (red), a hole (red), the spacer guide (blue),
    // and a green LED area that must not count.
    final d = SvgDesign([
      SvgPart('tablero', [rect(0, 0, 1000, 500), rect(100, 100, 200, 100), rect(15, 15, 970, 470), rect(100, 100, 200, 100)],
          ['#c94231', '#c94231', '#334491', '#409a47']),
    ], const [], '');
    final m = SandwichMaterials.of(d, cutColor: '#c94231', spacerColor: '#334491');
    expect(m.boardM2, closeTo(0.5, 1e-9));
    expect(m.spacerM, closeTo(2.88, 1e-9));
    final e = {for (final x in m.extras()) x.componentId: x.qty};
    expect(e[sandwichBoardId], 1.0, reason: 'base + front');
    expect(e[sandwichSpacerId], 2.88);
    expect(e[sandwichFilmId], 0.5);
  });

  test('no cut colour lines gives nothing', () {
    final d = SvgDesign([SvgPart('a', [rect(0, 0, 10, 10)], ['#409a47'])], const [], '');
    final m = SandwichMaterials.of(d, cutColor: '#c94231');
    expect(m.isEmpty, isTrue);
    expect(m.extras(), isEmpty);
  });

  test('only the guide colour still gives the strip metres', () {
    final d = SvgDesign([SvgPart('a', [rect(0, 0, 100, 50)], ['#334491'])], const [], '');
    final m = SandwichMaterials.of(d, spacerColor: '#334491');
    expect(m.spacerM, closeTo(0.3, 1e-9));
    expect(m.boardM2, 0);
  });

  test('the spacer strip is a library item with a stable id', () {
    expect(defaultComponents.any((c) => c.id == sandwichSpacerId && c.unit == 'm'), isTrue);
    expect(defaultComponents.any((c) => c.id == sandwichBoardId), isTrue);
    expect(defaultComponents.any((c) => c.id == sandwichFilmId), isTrue);
  });
}
