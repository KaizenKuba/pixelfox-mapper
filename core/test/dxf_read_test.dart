import 'dart:math' as math;

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

/// Minimal DXF text from group code / value pairs.
String _dxf(List<Object> entities, {int? units}) => [
      if (units != null) ...['0', 'SECTION', '2', 'HEADER', '9', r'$INSUNITS', '70', '$units', '0', 'ENDSEC'],
      '0', 'SECTION', '2', 'ENTITIES',
      ...entities.map((e) => '$e'),
      '0', 'ENDSEC', '0', 'EOF',
    ].join('\n');

List<Object> _square(double x, double y, double s) => [
      '0', 'LWPOLYLINE', '8', 'CORTE', '90', '4', '70', '1',
      '10', x, '20', y, '10', x + s, '20', y, '10', x + s, '20', y + s, '10', x, '20', y + s,
    ];

void main() {
  test('closed polyline in mm keeps its size', () {
    final d = readDxf(_dxf(_square(0, 0, 100), units: 4));
    expect(d.parts, hasLength(1));
    expect(d.parts.first.lengthMm, closeTo(400, 0.01));
    expect(d.widthMm, closeTo(100, 0.01));
    expect(d.unitNote, 'mm');
  });

  test('inches become millimetres', () {
    final d = readDxf(_dxf(_square(0, 0, 10), units: 1));
    expect(d.widthMm, closeTo(254, 0.01));
  });

  test('circles and arcs are measured along the curve', () {
    final d = readDxf(_dxf([
      '0', 'CIRCLE', '10', '50', '20', '50', '40', '20',
      '0', 'ARC', '10', '300', '20', '50', '40', '10', '50', '0', '51', '180',
    ]));
    final lengths = d.parts.map((p) => p.lengthMm).toList()..sort();
    expect(lengths.first, closeTo(math.pi * 10, 0.2));
    expect(lengths.last, closeTo(2 * math.pi * 20, 0.3));
  });

  test('loose lines that touch are chained into one outline', () {
    final d = readDxf(_dxf([
      '0', 'LINE', '10', '0', '20', '0', '11', '50', '21', '0',
      '0', 'LINE', '10', '50', '20', '50', '11', '50', '21', '0',
      '0', 'LINE', '10', '50', '20', '50', '11', '0', '21', '0',
    ]));
    expect(d.parts, hasLength(1));
    expect(d.parts.first.lines, hasLength(1));
    expect(d.parts.first.lengthMm, closeTo(100 + 50 * math.sqrt2, 0.01));
  });

  test('a bulge draws a half circle', () {
    final d = readDxf(_dxf([
      '0', 'LWPOLYLINE', '90', '2', '70', '0', '10', '0', '20', '0', '42', '1', '10', '20', '20', '0',
    ]));
    expect(d.parts.first.lengthMm, closeTo(math.pi * 10, 0.2));
  });

  test('old POLYLINE with VERTEX entities is read', () {
    final d = readDxf(_dxf([
      '0', 'POLYLINE', '66', '1', '70', '1',
      '0', 'VERTEX', '10', '0', '20', '0',
      '0', 'VERTEX', '10', '30', '20', '0',
      '0', 'VERTEX', '10', '30', '20', '40',
      '0', 'SEQEND',
    ]));
    expect(d.parts.first.lengthMm, closeTo(30 + 40 + 50, 0.01));
  });

  test('y goes down like in the SVG import and the drawing starts at 0,0', () {
    final d = readDxf(_dxf([
      '0', 'LINE', '10', '100', '20', '200', '11', '100', '21', '300',
    ]));
    final pts = d.parts.first.lines.first;
    expect(d.bounds.left, closeTo(0, 1e-9));
    expect(d.bounds.top, closeTo(0, 1e-9));
    // The higher point in the DXF (y=300) is at the top (y=0).
    expect(pts.map((p) => p.y).reduce(math.min), 0);
  });

  test('spline with fit points follows them', () {
    final d = readDxf(_dxf([
      '0', 'SPLINE', '70', '8', '71', '3', '74', '3',
      '11', '0', '21', '0', '11', '50', '21', '0', '11', '100', '21', '0',
    ]));
    expect(d.parts.first.lengthMm, closeTo(100, 1));
  });

  test('not a DXF gives a clear error, an empty one a warning', () {
    expect(() => readDxf('hello'), throwsFormatException);
    final d = readDxf(_dxf([]));
    expect(d.parts, isEmpty);
    expect(d.warnings, isNotEmpty);
  });

  test('layers that are off or frozen are left out', () {
    final text = [
      '0', 'SECTION', '2', 'TABLES', '0', 'TABLE', '2', 'LAYER',
      '0', 'LAYER', '2', 'GUIAS', '70', '0', '62', '-7',
      '0', 'LAYER', '2', 'VIEJO', '70', '1', '62', '7',
      '0', 'LAYER', '2', 'LOGO', '70', '0', '62', '1',
      '0', 'ENDTAB', '0', 'ENDSEC',
      '0', 'SECTION', '2', 'ENTITIES',
      ...[
        ..._square(0, 0, 100).map((e) => e == 'CORTE' ? 'LOGO' : e),
        ..._square(200, 0, 50).map((e) => e == 'CORTE' ? 'GUIAS' : e),
        ..._square(400, 0, 50).map((e) => e == 'CORTE' ? 'VIEJO' : e),
      ].map((e) => '$e'),
      '0', 'ENDSEC', '0', 'EOF',
    ].join('\n');
    final d = readDxf(text);
    expect(d.parts, hasLength(1));
    expect(d.widthMm, closeTo(100, 0.01));
  });

  test('the helper layers of our own cut files are left out', () {
    final d = readDxf(_dxf([
      ..._square(0, 0, 100),
      '0', 'CIRCLE', '8', 'AGUJEROS', '10', '50', '20', '50', '40', '6',
      '0', 'LINE', '8', 'RUTA', '10', '0', '20', '0', '11', '900', '21', '0',
    ]));
    expect(d.parts, hasLength(1));
    expect(d.widthMm, closeTo(100, 0.01));
  });

  test('two outlines drawn with lines that share a corner stay two parts', () {
    List<Object> line(double x1, double y1, double x2, double y2) =>
        ['0', 'LINE', '10', x1, '20', y1, '11', x2, '21', y2];
    final d = readDxf(_dxf([
      ...line(0, 0, 10, 0), ...line(10, 0, 10, 10), ...line(10, 10, 0, 10), ...line(0, 10, 0, 0),
      ...line(10, 10, 20, 10), ...line(20, 10, 20, 20), ...line(20, 20, 10, 20), ...line(10, 20, 10, 10),
    ]));
    expect(d.parts, hasLength(2));
    for (final p in d.parts) {
      expect(p.lengthMm, closeTo(40, 0.01));
    }
  });

  test('the join gap is in millimetres whatever the drawing unit', () {
    // Metres: 0.03 = 30 mm apart, must not be joined.
    final d = readDxf(_dxf([
      '0', 'LINE', '10', '0', '20', '0', '11', '1', '21', '0',
      '0', 'LINE', '10', '1.03', '20', '0', '11', '2', '21', '0',
    ], units: 6));
    expect(d.parts, hasLength(2));
  });

  test('broken angles and numbers never hang the import', () {
    final d = readDxf(_dxf([
      '0', 'ARC', '10', '0', '20', '0', '40', '10', '50', '0', '51', '-1e300',
      '0', 'ARC', '10', '50', '20', '0', '40', '10', '50', '0', '51', '1e12',
      '0', 'ELLIPSE', '10', '0', '20', '0', '11', '10', '21', '0', '40', '0.5', '41', '0', '42', '1e15',
      '0', 'CIRCLE', '10', 'NaN', '20', '0', '40', '5',
      '0', 'SPLINE', '71', '9', '10', '0', '20', '0', '10', '5', '20', '5',
    ]));
    for (final p in d.parts) {
      expect(p.lengthMm.isFinite, isTrue);
    }
  });

  test('old Mac line breaks and lower case layer names work', () {
    final text = _dxf([..._square(0, 0, 100), ..._square(200, 0, 50).map((e) => e == 'CORTE' ? 'ruta' : e)])
        .replaceAll('\n', '\r');
    final d = readDxf(text);
    expect(d.parts, hasLength(1));
  });

  test('a piece of an ellipse joins the lines that touch it', () {
    // Half ellipse from (10,0) over the top to (-10,0), closed by a line.
    final d = readDxf(_dxf([
      '0', 'ELLIPSE', '10', '0', '20', '0', '11', '10', '21', '0', '40', '0.5', '41', '0', '42', '${math.pi}',
      '0', 'LINE', '10', '-10', '20', '0', '11', '10', '21', '0',
    ]));
    expect(d.parts, hasLength(1));
  });
}
