import 'dart:math' as math;

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  test('rect, circle and a letter with a hole, in mm', () {
    final d = readSvg('''<svg xmlns="http://www.w3.org/2000/svg" width="300mm" height="100mm" viewBox="0 0 300 100">
      <rect id="caja" x="0" y="0" width="100" height="50"/>
      <circle cx="200" cy="50" r="10"/>
      <path id="O" d="M250 10 H290 V90 H250 Z M260 20 V80 H280 V20 Z"/>
    </svg>''');
    expect(d.parts.length, 3);
    expect(d.unitNote, 'mm');
    final caja = d.parts.firstWhere((p) => p.name == 'caja');
    expect(caja.lengthMm, closeTo(300, 1e-6));
    expect(caja.areaMm2, closeTo(5000, 1e-6));
    expect(d.parts[1].lengthMm, closeTo(2 * math.pi * 10, 0.1));
    final o = d.parts.firstWhere((p) => p.name == 'O');
    expect(o.lengthMm, closeTo(240 + 160, 1e-6));
    expect(o.areaMm2, closeTo(40 * 80 - 20 * 60, 1e-6));
  });

  test('Illustrator px, groups, transforms, curves and arcs', () {
    final d = readSvg('''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 72 72">
      <g id="Capa_1"><g id="logo" transform="translate(10,0) scale(2)">
        <path d="M0 0 C 10 0 10 10 0 10"/>
        <path d="M20 0 a5 5 0 1 0 0.0001 0"/>
      </g><polygon points="60,0 70,0 70,10 60,10"/></g>
    </svg>''');
    expect(d.parts.length, 2);
    expect(d.unitNote, 'px (72 dpi)');
    // 72 px = 1 inch = 25.4 mm. Square 10x10 px -> perimeter 40 px.
    final sq = d.parts.firstWhere((p) => p.name != 'logo');
    expect(sq.lengthMm, closeTo(40 * 25.4 / 72, 1e-6));
    final logo = d.parts.firstWhere((p) => p.name == 'logo');
    // Circle r=5 scaled x2 -> 2*pi*10 px.
    expect(logo.lengthMm, greaterThan(2 * math.pi * 10 * 25.4 / 72));
  });

  test('withWidth rescales, sorting goes left to right, points along outline', () {
    final d = readSvg('''<svg xmlns="http://www.w3.org/2000/svg" width="100mm" viewBox="0 0 100 20">
      <rect id="B" x="60" y="0" width="40" height="20"/><rect id="A" x="0" y="0" width="40" height="20"/></svg>''');
    expect(d.parts.map((p) => p.name), ['A', 'B']);
    final big = d.withWidth(1000);
    expect(big.widthMm, closeTo(1000, 1e-6));
    expect(big.parts.first.lengthMm, closeTo(1200, 1e-6));
    expect(big.parts.first.pointsEvery(100).length, 12);
  });

  test('text is reported, garbage throws', () {
    final d = readSvg('<svg xmlns="http://www.w3.org/2000/svg"><text>HOLA</text></svg>');
    expect(d.parts, isEmpty);
    expect(d.warnings.join(), contains('contornos'));
    expect(() => readSvg('hola'), throwsFormatException);
  });
}
