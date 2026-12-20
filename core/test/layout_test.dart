import 'dart:convert';
import 'dart:math' as math;

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

List<math.Point<double>> rect(double x, double y, double w, double h) => [
      math.Point(x, y),
      math.Point(x + w, y),
      math.Point(x + w, y + h),
      math.Point(x, y + h),
      math.Point(x, y),
    ];

void main() {
  final lib = defaultLibrary();

  SignPlan plan() => SignPlan(groups: [
        // 400 mm of outline on 30/m = 12 pixels.
        PlanGroup(name: 'A', componentId: 'led-ws2812b-5v-30', lengthM: 0.4, shape: [rect(0, 0, 100, 100)]),
        // Single-colour neon: drawn, but no pixels.
        PlanGroup(name: 'Neon', componentId: 'neon-mono-12v', lengthM: 0.4, shape: [rect(300, 0, 100, 100)]),
        // Typed by hand, no drawing.
        const PlanGroup(name: 'B', componentId: 'led-ws2812b-5v-30', lengthM: 0.2),
        // An O: outer 100x100, hole 40x40, rows every 2 cm.
        PlanGroup(
            name: 'O',
            componentId: 'led-ws2812b-5v-60',
            mode: GroupMode.fill,
            areaM2: 0.0084,
            spacingCm: 2,
            shape: [rect(150, 0, 100, 100), rect(180, 30, 40, 40)]),
        // 20 pixel modules in a square.
        PlanGroup(
            name: 'M',
            componentId: 'mod-12mm-5v',
            mode: GroupMode.units,
            units: 20,
            spacingCm: 0,
            shape: [rect(450, 0, 100, 80)]),
      ]);

  group('layout from the drawing', () {
    test('numbering matches the plan and every drawn pixel is placed', () {
      final r = planSign(plan(), lib);
      final l = SignLayout.fromResult(r);
      expect(l.pixelCount, r.pixels);
      final byName = {for (final g in l.groups) g.name: g};
      expect(byName.keys, ['A', 'B', 'O', 'M']);
      for (final g in r.groups.where((g) => g.addressable && g.pixels > 0)) {
        expect(byName[g.group.name]!.first, g.firstPixel);
        expect(byName[g.group.name]!.count, g.pixels);
      }
      expect(l.missing, ['B']);
      final b = byName['B']!;
      expect(l.placed, l.pixelCount - b.count);
      for (var i = b.first; i <= b.last; i++) {
        expect(l.spots[i], isNull);
      }
      expect(l.isComplete, isFalse);
      expect(l.drawings.map((d) => d.name), ['A', 'Neon', 'O', 'M']);
    });

    test('outline pixels are evenly spread along the line', () {
      final pts = SignLayout.spread([rect(0, 0, 100, 100)], 8);
      expect(pts.length, 8);
      for (var i = 1; i < pts.length; i++) {
        final d = (pts[i].x - pts[i - 1].x).abs() + (pts[i].y - pts[i - 1].y).abs();
        expect(d, closeTo(50, 1e-6));
      }
      expect(pts.first, const math.Point(25.0, 0.0));
    });

    test('fill rows zig-zag and skip the hole', () {
      final rows = SignLayout.fillRows([rect(0, 0, 100, 100), rect(30, 30, 40, 40)], 20);
      // 5 rows; the 2 rows through the hole are split in two.
      expect(rows.length, 7);
      final y = {for (final r in rows) r.first.y};
      expect(y.length, 5);
      for (final r in rows) {
        final mid = math.Point((r.first.x + r.last.x) / 2, r.first.y);
        final inHole = mid.x > 30 && mid.x < 70 && mid.y > 30 && mid.y < 70;
        expect(inHole, isFalse);
      }
      // Second row runs right to left.
      final second = rows.where((r) => r.first.y == rows[1].first.y || r.first.y > rows.first.first.y).first;
      expect(second.first.x, greaterThan(second.last.x));
    });

    test('modules fill the shape on a grid', () {
      final l = SignLayout.fromResult(planSign(plan(), lib));
      final m = l.groups.firstWhere((g) => g.name == 'M');
      expect(m.modules, isTrue);
      for (var i = m.first; i <= m.last; i++) {
        final p = l.spots[i]!;
        expect(p.x, inInclusiveRange(450, 550));
        expect(p.y, inInclusiveRange(0, 80));
      }
    });

    test('copies share the spots of the first face', () {
      final p = SignPlan(groups: [
        PlanGroup(name: 'A', componentId: 'led-ws2812b-5v-30', lengthM: 0.4, copies: 2, shape: [rect(0, 0, 100, 100)]),
      ]);
      final l = SignLayout.fromResult(planSign(p, lib));
      expect(l.pixelCount, 24);
      expect(l.spots[12], l.spots[0]);
      expect(l.isComplete, isTrue);
      // On the WLED map the second face sits beside the first: no LED lost.
      final m = l.ledMap('x');
      expect(m.dropped, isEmpty);
      expect(m.cells.where((c) => c >= 0).length, 24);
    });

    test('fill without a closed shape follows the lines instead of stacking at 0,0', () {
      final p = SignPlan(groups: [
        PlanGroup(
            name: 'L',
            componentId: 'led-ws2812b-5v-30',
            mode: GroupMode.fill,
            areaM2: 0.02,
            spacingCm: 5,
            shape: [
              [const math.Point(100.0, 100.0), const math.Point(300.0, 100.0)]
            ]),
      ]);
      final l = SignLayout.fromResult(planSign(p, lib));
      expect(l.placed, l.pixelCount);
      for (final s in l.spots) {
        expect(s!.x, inInclusiveRange(100, 300));
        expect(s.y, 100);
      }
    });

    test('tiny row spacing on a big shape is capped and still covers it', () {
      final rows = SignLayout.fillRows([rect(0, 0, 100, 5000)], 0.1);
      expect(rows.length, lessThanOrEqualTo(2000));
      expect(rows.last.first.y, greaterThan(4990));
    });

    test('WLED map, groups and studio photo come out of it', () {
      final l = SignLayout.fromResult(planSign(plan(), lib));
      final map = l.ledMap('x');
      final onMap = map.cells.where((c) => c >= 0).length;
      expect(onMap + map.dropped.length, l.placed);
      final g = jsonDecode(l.groupsJson())['groups'] as List;
      expect(g.length, 4);
      final img = l.previewImage(maxSide: 300);
      expect(math.max(img.width, img.height), lessThanOrEqualTo(301));
      expect(img.spots.length, l.placed);
      expect(img.gray.any((v) => v > 50), isTrue);
    });
  });

  group('cut files', () {
    test('SVG is valid XML with the layers and one hole per module', () {
      final l = SignLayout.fromResult(planSign(plan(), lib));
      final svg = cutSvg(l, title: 'Test <1>');
      final doc = XmlDocument.parse(svg);
      final ids = doc.findAllElements('g').map((e) => e.getAttribute('id')).toList();
      expect(ids, ['CORTE', 'AGUJEROS', 'RUTA', 'TEXTO']);
      final holes = doc.findAllElements('g').firstWhere((e) => e.getAttribute('id') == 'AGUJEROS');
      expect(holes.findElements('circle').length, 20);
      expect(holes.findElements('circle').first.getAttribute('r'), '6.00');
      // Reads back 1:1 in mm (the drawing, not the page margin).
      final back = readSvg(svg);
      expect(back.widthMm, closeTo(l.bounds.width, 1));
    });

    test('DXF has layers, polylines and circles, y up', () {
      final l = SignLayout.fromResult(planSign(plan(), lib));
      final dxf = cutDxf(l, options: const CutOptions(labels: false));
      final lines = dxf.split('\n');
      int count(String s) => lines.where((x) => x == s).length;
      expect(dxf.trimRight().endsWith('EOF'), isTrue);
      expect(count('LAYER'), 5); // table + 4 layers
      expect(count('CONTINUOUS'), greaterThanOrEqualTo(5)); // linetype table + layers
      expect(dxf.contains(r'\$INSUNITS'), isFalse);
      expect(count('CIRCLE'), greaterThanOrEqualTo(20));
      expect(count('POLYLINE'), count('SEQEND'));
      // All y values are >= 0 (origin bottom left).
      for (var i = 0; i + 1 < lines.length; i++) {
        if (lines[i] == '20') expect(double.parse(lines[i + 1]), greaterThanOrEqualTo(-0.01));
      }
    });

    test('our own cut DXF reads back at the same size', () {
      final l = SignLayout.fromResult(planSign(plan(), lib));
      final back = readDxf(cutDxf(l, options: const CutOptions(labels: false)));
      expect(back.parts, isNotEmpty);
      expect(back.parts.length, greaterThanOrEqualTo(l.groups.length)); // a letter can have holes
      expect(back.widthMm, closeTo(l.bounds.width, 1));
      expect(back.warnings.single, contains('RUTA')); // only says the guide layers were left out
    });
  });

  group('plan file', () {
    test('shape and facade survive save and open', () {
      final p = plan().copyWith(facade: const FacadeView(photoPath: r'C:\foto.jpg', centerX: 0.3, width: 0.7));
      final back = SignPlan.fromJsonText(p.toJsonText());
      expect(back.groups.first.shape.first.length, 5);
      expect(back.groups.first.shape.first[1], const math.Point(100.0, 0.0));
      expect(back.groups[2].hasShape, isFalse);
      expect(back.facade.photoPath, r'C:\foto.jpg');
      expect(back.facade.centerX, 0.3);
      expect(back.facade.width, 0.7);
    });

    test('bad shape data is ignored', () {
      final g = PlanGroup.fromJson({
        'name': 'x',
        'shape': [
          [1, 2, 'a', 4, 5],
          'no',
          [1, 2]
        ]
      });
      expect(g.shape, isEmpty);
    });
  });
}
