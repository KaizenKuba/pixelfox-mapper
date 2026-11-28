import 'package:flutter_test/flutter_test.dart';
import 'package:pixelfox_mapper/wled/effects.dart';

void main() {
  test('parses WLED effect list with 2D and audio flags', () {
    final fx = WledEffect.fromLists(
      ['Solid', 'Blink', 'RSVD', 'Black Hole', 'GEQ'],
      ['', '@!,Duty cycle;!,!;!;01', '', '@Fade rate,Outer Y freq.,Outer X freq.,Inner X freq.,Inner Y freq.,Solid;;!;2;pal=11', '@Fade speed,Ripple decay,# of columns;!,,Peaks;!;2f;ix=255'],
    );
    expect(fx.map((e) => e.name), ['Solid', 'Blink', 'Black Hole', 'GEQ']);
    expect(fx[0].is2D, isFalse);
    expect(fx[2].is2D, isTrue);
    expect(fx[2].id, 3);
    expect(fx[2].speedLabel, 'Fade rate');
    expect(fx[3].audio, isTrue);
    expect(fx[1].speedLabel, '!');
    expect(fx[1].intensityLabel, 'Duty cycle');
  });
}
