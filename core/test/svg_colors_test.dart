import 'dart:math' as math;

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

String _rect(double x, double y, double w, double h, String style) =>
    '<rect x="$x" y="$y" width="$w" height="$h" $style/>';

void main() {
  const head = '<svg xmlns="http://www.w3.org/2000/svg" width="400mm" height="200mm" viewBox="0 0 400 200">';

  test('line colours are read from attributes, style and CSS classes', () {
    final d = readSvg('$head<style>.st0{fill:none;stroke:#409A47;}</style>'
        '${_rect(0, 0, 50, 50, 'class="st0"')}'
        '${_rect(100, 0, 50, 50, 'stroke="#409a47" fill="none"')}'
        '${_rect(200, 0, 50, 50, 'style="stroke:#C94231;fill:none"')}</svg>');
    expect(d.colors, [('#409a47', 2), ('#c94231', 1)]);
  });

  test('onlyColors keeps the LED shapes and drops the cut lines', () {
    final d = readSvg('$head${_rect(0, 0, 50, 50, 'stroke="#409a47" fill="none"')}'
        '${_rect(0, 0, 400, 200, 'stroke="#c94231" fill="none"')}</svg>');
    final g = d.onlyColors({'#409a47'});
    expect(g.parts.expand((p) => p.lines), hasLength(1));
    expect(g.widthMm, closeTo(50, 0.5));
  });

  test('groupNear joins shapes closer than the gap, keeps far ones apart', () {
    final d = readSvg('$head'
        '${_rect(0, 0, 40, 40, 'stroke="#000" fill="none"')}'
        '${_rect(45, 0, 40, 40, 'stroke="#000" fill="none"')}'
        '${_rect(300, 0, 40, 40, 'stroke="#000" fill="none"')}</svg>');
    expect(d.parts, hasLength(3));
    final g = d.groupNear(10);
    expect(g.parts, hasLength(2));
    expect(g.parts.first.lines, hasLength(2));
  });

  test('centreLines of a long bar is one line down its middle', () {
    final bar = [const math.Point(0.0, 0.0), const math.Point(200.0, 0.0), const math.Point(200.0, 20.0), const math.Point(0.0, 20.0), const math.Point(0.0, 0.0)];
    final c = centreLines([bar]);
    expect(c.lines, hasLength(1));
    expect(c.maxRadius, closeTo(10, 2));
    for (final p in c.lines.first) {
      expect(p.y, closeTo(10, 2));
    }
  });
  test('a small T (15 mm) keeps a centre line, not nothing', () {
    const t = [
      math.Point(0.0, 0.0), math.Point(15.0, 0.0), math.Point(15.0, 4.0), math.Point(9.5, 4.0),
      math.Point(9.5, 15.0), math.Point(5.5, 15.0), math.Point(5.5, 4.0), math.Point(0.0, 4.0), math.Point(0.0, 0.0),
    ];
    expect(centreLines([t]).lines, isNotEmpty);
  });

  test('a 5 m piece is traced quickly', () {
    final big = [const math.Point(0.0, 0.0), const math.Point(5000.0, 0.0), const math.Point(5000.0, 300.0), const math.Point(0.0, 300.0), const math.Point(0.0, 0.0)];
    final sw = Stopwatch()..start();
    final c = centreLines([big]);
    expect(sw.elapsedMilliseconds, lessThan(2000));
    expect(c.lines, hasLength(1));
  });
  test('rgb(), short hex, names and CSS comments give the same #rrggbb', () {
    final d = readSvg('$head<style>/* Illustrator */ .st0,.st1{stroke:#409A47 !important;fill:none}</style>'
        '${_rect(0, 0, 10, 10, 'class="st1"')}'
        '${_rect(20, 0, 10, 10, 'style="stroke:rgb(64, 154, 71);fill:none"')}'
        '${_rect(40, 0, 10, 10, 'stroke="#fff" fill="none"')}'
        '${_rect(60, 0, 10, 10, 'stroke="white" fill="none"')}'
        '${_rect(80, 0, 10, 10, 'stroke="url(#g)" fill="none"')}</svg>');
    expect(d.colors, [('#409a47', 2), ('#ffffff', 2), ('', 1)]);
  });

  test('a CSS class wins over the stroke attribute, as in a browser', () {
    final d = readSvg('$head<style>.st0{stroke:#409a47}</style>${_rect(0, 0, 10, 10, 'class="st0" stroke="#000" fill="none"')}</svg>');
    expect(d.colors.single.$1, '#409a47');
  });
}
