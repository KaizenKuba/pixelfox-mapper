import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  group('MatrixLayout', () {
    test('rows from the top left in zig-zag', () {
      final m = const MatrixLayout(3, 2).toLedMap('m');
      // Row 0: 0 1 2, row 1 comes back: 5 4 3.
      expect(m.cells, [0, 1, 2, 5, 4, 3]);
    });

    test('rows without zig-zag start every row on the left', () {
      final m = const MatrixLayout(3, 2, serpentine: false).toLedMap('m');
      expect(m.cells, [0, 1, 2, 3, 4, 5]);
    });

    test('bottom right start runs right to left, bottom row first', () {
      final m = const MatrixLayout(3, 2, start: MatrixStart.bottomRight, serpentine: false).toLedMap('m');
      expect(m.cells, [5, 4, 3, 2, 1, 0]);
    });

    test('columns from the top left in zig-zag', () {
      final m = const MatrixLayout(2, 3, vertical: true).toLedMap('m');
      // Column 0 down: 0 1 2, column 1 up: 3 at the bottom.
      expect(m.cells, [0, 5, 1, 4, 2, 3]);
    });

    test('every LED has exactly one cell for all 16 wirings', () {
      for (final s in MatrixStart.values) {
        for (final v in [false, true]) {
          for (final z in [false, true]) {
            final m = MatrixLayout(5, 4, start: s, vertical: v, serpentine: z).toLedMap('m');
            expect(m.cells.toSet().length, 20, reason: '$s $v $z');
            expect(m.cells.where((c) => c < 0), isEmpty);
            expect(m.cells.reduce((a, b) => a > b ? a : b), 19);
          }
        }
      }
    });

    test('LED 1 sits in the chosen corner', () {
      const corners = {
        MatrixStart.topLeft: (0, 0),
        MatrixStart.topRight: (4, 0),
        MatrixStart.bottomLeft: (0, 3),
        MatrixStart.bottomRight: (4, 3),
      };
      for (final e in corners.entries) {
        for (final v in [false, true]) {
          final p = MatrixLayout(5, 4, start: e.key, vertical: v).cells().first;
          expect((p.x, p.y), e.value, reason: '${e.key} vertical $v');
        }
      }
    });

    test('limits follow WLED', () {
      expect(const MatrixLayout(25, 30).isValid, isTrue);
      expect(const MatrixLayout(1, 30).isValid, isFalse);
      expect(const MatrixLayout(129, 2).isValid, isFalse);
    });

    test('settings survive a save', () {
      const m = MatrixLayout(25, 30, start: MatrixStart.bottomLeft, vertical: true, serpentine: false);
      final back = MatrixLayout.fromJson(m.toJson());
      expect(back.toJson(), m.toJson());
    });

    test('ledmap goes back and forth through WLED json', () {
      final m = const MatrixLayout(4, 3).toLedMap('screen');
      final back = LedMap.fromWledJson(m.toWledJson());
      expect(back.width, 4);
      expect(back.height, 3);
      expect(back.cells, m.cells);
    });
  });

  group('signWithMatrix', () {
    test('screen LEDs come after the sign and sit to its right', () {
      final sign = LedMap('sign', 2, 2, [0, 1, -1, 2]);
      final both = signWithMatrix(sign, 3, const MatrixLayout(2, 3, serpentine: false));
      expect(both.width, 2 + matrixGap + 2);
      expect(both.height, 3);
      final pos = both.positions();
      expect(pos[0]!.x, 0);
      expect(pos[2]!.y, 1);
      // First screen LED = LED 3 at the screen's top left.
      expect((pos[3]!.x, pos[3]!.y), (2 + matrixGap, 0));
      expect((pos[8]!.x, pos[8]!.y), (2 + matrixGap + 1, 2));
      expect(pos.length, 3 + 6);
    });

    test('without a sign map it is the screen alone', () {
      final m = signWithMatrix(null, 0, const MatrixLayout(3, 2));
      expect(m.cells, [0, 1, 2, 5, 4, 3]);
    });
  });

  group('matrixSetup', () {
    const sign = [LedOutput(type: 22, order: 0, pins: [2], count: 190)];

    test('screen alone takes the whole board on its pin', () {
      final s = matrixSetup(const MatrixLayout(25, 30), 16, sign);
      expect(s.outputs.length, 1);
      expect(s.outputs.first.count, 750);
      expect(s.outputs.first.pins, [16]);
      expect(s.outputs.first.type, 22);
      expect(s.map.width, 25);
      expect(s.firstLed, 0);
      expect(s.groupsJson(), '{"groups":[{"name":"Pantalla","leds":"0-749"}]}');
    });

    test('screen next to a sign is one more output after it', () {
      final map = LedMap('sign', 2, 1, [0, 1]);
      final s = matrixSetup(const MatrixLayout(4, 4), 16, sign, sign: map);
      expect(s.outputs.length, 2);
      expect(s.outputs[0].count, 190);
      expect(s.outputs[1].pins, [16]);
      expect(s.firstLed, 190);
      final out = ledOutputsCfg(s.outputs)['hw']['led']['ins'] as List;
      expect(out[1]['start'], 190);
      expect(s.groups.last, (name: 'Pantalla', first: 190, last: 205));
      expect(s.map.positions()[190], isNotNull);
    });

    test('problems are named', () {
      expect(checkMatrix(const MatrixLayout(1, 5), 16, sign, besideSign: false), contains('2'));
      expect(checkMatrix(const MatrixLayout(25, 30), 2, sign, besideSign: true), contains('pin 2'));
      expect(checkMatrix(const MatrixLayout(64, 64), 16, sign, besideSign: true), contains('4096'));
      expect(checkMatrix(const MatrixLayout(25, 30), 16, sign, besideSign: true), isNull);
    });
  });

  test('signPart takes the screen back out of a sign + screen map', () {
    final sign = LedMap('s', 3, 2, [0, 1, 2, -1, 3, 4]);
    const m = MatrixLayout(4, 3);
    final both = signWithMatrix(sign, 5, m);
    final back = signPart(both, 5);
    expect(back.width, 3);
    expect(back.height, 2);
    expect(back.cells, sign.cells);
    // Sending the same screen again gives the same map, not a second screen.
    expect(signWithMatrix(back, 5, m).cells, both.cells);
  });

  test('a screen next to a clock-wire sign gets a one-wire LED type', () {
    const apa = LedOutput(type: 51, order: 0, pins: [2, 18], count: 50);
    final setup = matrixSetup(const MatrixLayout(8, 8), 16, [apa], sign: LedMap('s', 2, 1, [0, 1]));
    expect(setup.outputs.last.type, 22);
    expect(setup.outputs.last.pins, [16]);
  });
}
