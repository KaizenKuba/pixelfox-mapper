import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  const led = LedOutput(type: 22, order: 0, pins: [2], count: 0);
  final tree = BoardLayout([
    BoardOutput(led, [SignPiece.matrix('M', const MatrixLayout(23, 34, vertical: true))]),
  ]);
  final wantMap = tree.toLedMap().toWledJson();

  Map<String, dynamic> cfg({int pin = 2, int len = 782, int? w = 23, int? h = 34}) => {
    'hw': {
      'led': {
        'ins': [
          {'start': 0, 'len': len, 'pin': [pin], 'type': 22, 'order': 0},
        ],
        if (w != null) 'matrix': {
          'mpc': 1,
          'panels': [
            {'w': w, 'h': h, 'x': 0, 'y': 0},
          ],
        },
      },
    },
  };

  group('boardMismatches', () {
    test('is empty when the board kept exactly what was saved', () {
      expect(boardMismatches(tree, cfg(), wantMap, wantMap: wantMap), isEmpty);
    });

    test('names the pin, the LED count and the grid the board really has', () {
      // What a board erased and set up again by the USB install looks like.
      final got = boardMismatches(tree, cfg(pin: 16, len: 782, w: null), null, wantMap: wantMap);
      expect(got.join('\n'), contains('pin 16, no el 2'));
      expect(got.join('\n'), contains('no tiene matriz; se guardó una de 23×34'));
      expect(got.join('\n'), contains('no tiene el mapa'));
    });

    test('sees another map with the same size (rows instead of columns)', () {
      final rows = BoardLayout([
        BoardOutput(led, [SignPiece.matrix('M', const MatrixLayout(23, 34))]),
      ]).toLedMap().toWledJson();
      final got = boardMismatches(tree, cfg(), rows, wantMap: wantMap);
      expect(got, hasLength(1));
      expect(got.single, contains('no es el que se guardó'));
    });

    test('a broken map file counts as a different map', () {
      final got = boardMismatches(tree, cfg(), '{"map":', wantMap: wantMap);
      expect(got.single, contains('no es el que se guardó'));
    });
  });

  group('orderTestFrame', () {
    test('columns matrix: top row red, left column green, LED 1 white', () {
      final f = orderTestFrame(tree);
      int c(int led) => (f[led * 3] << 16) | (f[led * 3 + 1] << 8) | f[led * 3 + 2];
      expect(f.length, 782 * 3);
      expect(c(0), orderTestFirst);
      // By columns: LEDs 1..33 go down the first column (green).
      expect(c(1), orderTestLeft);
      expect(c(33), orderTestLeft);
      // LED 34 starts column 2 at the bottom (zigzag): dim, LED 67 is its top (red).
      expect(c(34), orderTestRest);
      expect(c(67), orderTestTop);
    });

    test('rows matrix: the first 23 LEDs are the red top row', () {
      final rows = BoardLayout([
        BoardOutput(led, [SignPiece.matrix('M', const MatrixLayout(23, 34))]),
      ]);
      final f = orderTestFrame(rows);
      expect([for (var i = 1; i < 23; i++) f[i * 3]], everyElement(255));
      expect(f[23 * 3 + 1], isNot(255), reason: 'LED 24 is row 2, right end: not green');
    });
  });
}
