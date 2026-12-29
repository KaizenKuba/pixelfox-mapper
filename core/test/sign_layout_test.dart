import 'dart:convert';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

const ws = LedOutput(type: 22, order: 0, pins: [2], count: 0);

void main() {
  group('BoardLayout (Placa y LED)', () {
    test('Mamfred example: gpio2 strip 1-90 then matrix, gpio4 strip', () {
      final l = BoardLayout([
        BoardOutput(ws, [
          const SignPiece.strip('Cinta', 90),
          SignPiece.matrix('Matriz', const MatrixLayout(10, 11), x: 0, y: 2),
        ]),
        BoardOutput(ws.copyWith(pins: [4]), [const SignPiece.strip('Borde', 20, y: 14)]),
      ]);
      expect(l.total, 220);
      final r = l.ranges();
      expect([for (final x in r) '${x.first}-${x.last}'], ['0-89', '90-199', '200-219']);
      expect(l.outputs.first.count, 200);
      final g = jsonDecode(l.groupsJson())['groups'] as List;
      expect(g.map((e) => e['leds']), ['0-89', '90-199', '200-219']);
      expect(checkLayout(l), isNull);
    });

    test('cfg writes counts, starts and no brightness limit by default', () {
      final l = BoardLayout([
        BoardOutput(ws, [const SignPiece.strip('A', 100)]),
        BoardOutput(ws.copyWith(pins: [4]), [const SignPiece.strip('B', 300)]),
      ]);
      final led = l.cfg()['hw']['led'] as Map;
      expect(led['maxpwr'], 0);
      final ins = led['ins'] as List;
      expect([for (final i in ins) i['len']], [100, 300]);
      expect([for (final i in ins) i['start']], [0, 100]);
      expect([for (final i in ins) i['maxpwr']], [0, 0]);
      expect(powerLimitFromCfg(l.cfg()), 0);
    });

    test('a power limit is split over the outputs by their LEDs', () {
      final l = BoardLayout([
        BoardOutput(ws, [const SignPiece.strip('A', 100)]),
        BoardOutput(ws.copyWith(pins: [4]), [const SignPiece.strip('B', 300)]),
      ], powerLimitMa: 10000);
      final led = l.cfg()['hw']['led'] as Map;
      expect(led['maxpwr'], 10000);
      expect([for (final i in led['ins'] as List) i['maxpwr']], [2500, 7500]);
      expect(powerLimitFromCfg(l.cfg()), 10000);
    });

    test('WLED default (850 mA) is read as a limit', () {
      final cfg = {
        'hw': {
          'led': {
            'maxpwr': 850,
            'ins': [
              {
                'type': 22,
                'pin': [2],
                'len': 782,
                'maxpwr': 850,
              },
            ],
          },
        },
      };
      expect(powerLimitFromCfg(cfg), 850);
      // An output that doesn't say follows the global limit.
      expect(
        powerLimitFromCfg({
          'hw': {
            'led': {
              'maxpwr': 850,
              'ins': [
                {'len': 164},
              ],
            },
          },
        }),
        850,
      );
    });

    test('map: matrix cells follow the wiring, strips without scan are lines', () {
      final l = BoardLayout([
        BoardOutput(ws, [
          const SignPiece.strip('Linea', 3, x: 0, y: 0),
          SignPiece.matrix('M', const MatrixLayout(2, 2), x: 4, y: 0),
        ]),
      ]);
      final m = l.toLedMap();
      expect(m.width, 6);
      expect(m.height, 2);
      expect([m.ledAt(0, 0), m.ledAt(1, 0), m.ledAt(2, 0)], [0, 1, 2]);
      // serpentine 2x2 from top left: 3 4 / 6 5
      expect([m.ledAt(4, 0), m.ledAt(5, 0), m.ledAt(5, 1), m.ledAt(4, 1)], [3, 4, 5, 6]);
      expect(l.overlaps(), 0);
    });

    test('scanned strip keeps its scanned shape, moved to its corner', () {
      // scan: LEDs 0,1,2 in an L, offset by 3 cells
      final scan = LedMap(
        's',
        6,
        6,
        List<int>.filled(36, -1)
          ..[3 * 6 + 3] = 0
          ..[4 * 6 + 3] = 1
          ..[4 * 6 + 4] = 2,
      );
      final l = BoardLayout([
        BoardOutput(ws, [
          const SignPiece.strip('Zorro', 3),
          SignPiece.matrix('M', const MatrixLayout(2, 2), x: 3, y: 0),
        ]),
      ]).withScan(scan, place: false);
      final m = l.toLedMap();
      expect([m.ledAt(0, 0), m.ledAt(0, 1), m.ledAt(1, 1)], [0, 1, 2]);
      expect(m.ledAt(3, 0), 3);
    });

    test('two scanned outputs keep their places (review 28.12)', () {
      // Output 1 = LEDs 0-2 at x 0..2, output 2 = LEDs 3-5 at x 10..12.
      final grid = List<int>.filled(13, -1);
      for (var k = 0; k < 3; k++) {
        grid[k] = k;
        grid[10 + k] = 3 + k;
      }
      final scan = LedMap('s', 13, 1, grid);
      final outs = [
        ws.copyWith(count: 3),
        ws.copyWith(pins: [4], count: 3),
      ];
      final l = loadBoardLayout(outputs: outs, ledmapJson: scan.toWledJson());
      final m = l.toLedMap();
      expect(m.width, 13);
      expect([for (var x = 0; x < 13; x++) m.ledAt(x, 0)], grid);
    });

    test('the scanned shape stays with its piece when LEDs are renumbered', () {
      final scan = LedMap('s', 3, 2, [0, -1, -1, 1, 2, -1]); // an L
      var l = BoardLayout([
        BoardOutput(ws, [const SignPiece.strip('Zorro', 3)]),
      ]).withScan(scan, place: true);
      // A 2-LED strip goes in front: the fox is now LEDs 2-4.
      final o = l.outputs.single;
      l = l.copyWith(
        outputs: [
          o.copyWith(pieces: [const SignPiece.strip('Nuevo', 2, x: 5), ...o.pieces]),
        ],
      );
      final m = l.toLedMap();
      expect([m.ledAt(0, 0), m.ledAt(0, 1), m.ledAt(1, 1)], [2, 3, 4]);
      // pfscan is saved with the new numbers, so it loads back the same.
      final saved = l.toJson(mapHash: textHash(m.toWledJson()));
      final back = loadBoardLayout(
        outputs: [ws.copyWith(count: 5)],
        layoutJson: saved,
        ledmapJson: m.toWledJson(),
        scanJson: l.scanMap()!.toWledJson(),
      );
      expect(back.toLedMap().toWledJson(), m.toWledJson());
      // A new LED count drops the shape.
      expect(o.pieces.single.copyWith(ledCount: 4).shape, isNull);
    });

    test('a long straight strip wraps into rows that fit WLED', () {
      final l = BoardLayout([
        BoardOutput(ws, [const SignPiece.strip('A', 300)]),
      ]);
      final m = l.toLedMap();
      expect(m.width, stripRow);
      expect(m.height, 5);
      expect(checkLayout(l), isNull);
      final wide = BoardLayout([
        BoardOutput(ws, [const SignPiece.strip('A', 10, x: 200)]),
      ]);
      expect(checkLayout(wide), contains('128'));
    });

    test('overlapping pieces are counted', () {
      final l = BoardLayout([
        BoardOutput(ws, [const SignPiece.strip('A', 4), const SignPiece.strip('B', 4, x: 2)]),
      ]);
      expect(l.overlaps(), 2);
    });

    test('saved layout comes back on the same outputs, else one strip per output', () {
      final l = BoardLayout([
        BoardOutput(ws, [const SignPiece.strip('Cinta', 90), SignPiece.matrix('M', const MatrixLayout(23, 34), y: 3)]),
      ], powerLimitMa: 5000);
      final outs = [for (final o in l.outputs) o.led];
      final back = BoardLayout.fromBoard(outs, saved: l.toJson());
      expect(back.ranges().map((r) => r.p.name), ['Cinta', 'M']);
      expect(back.outputs.first.pieces[1].matrix!.width, 23);
      expect(back.outputs.first.pieces[1].y, 3);
      expect(back.powerLimitMa, 5000);
      // LED count changed in WLED: the saved pieces do not fit any more.
      final changed = BoardLayout.fromBoard([outs.first.copyWith(count: 100)], saved: l.toJson());
      expect(changed.outputs.single.pieces.single.count, 100);
      expect(BoardLayout.fromBoard(outs, saved: 'not json').outputs.single.pieces.single.count, 872);
    });

    test('checkLayout: empty output, shared pin, too many LEDs, bad matrix', () {
      expect(checkLayout(BoardLayout([BoardOutput(ws, [])])), contains('no tiene LED'));
      expect(
        checkLayout(
          BoardLayout([
            BoardOutput(ws, [const SignPiece.strip('A', 1)]),
            BoardOutput(ws, [const SignPiece.strip('B', 1)]),
          ]),
        ),
        contains('mismo pin'),
      );
      expect(
        checkLayout(
          BoardLayout([
            BoardOutput(ws, [const SignPiece.strip('A', 5000)]),
          ]),
        ),
        isNotNull,
      );
      expect(
        checkLayout(
          BoardLayout([
            BoardOutput(ws, [SignPiece.matrix('M', const MatrixLayout(1, 5))]),
          ]),
        ),
        contains('ancho'),
      );
    });
  });

  group('loadBoardLayout', () {
    final scan = LedMap('s', 3, 1, [0, 1, 2]);
    final outs = [ws.copyWith(count: 3)];

    test('no saved layout: the board map is the scan, one strip per output', () {
      final r = loadBoardLayout(outputs: outs, ledmapJson: scan.toWledJson());
      expect(r.hasScan, isTrue);
      expect(r.outputs.single.pieces.single.kind, PieceKind.strip);
    });

    test('our own map is not taken as a scan; a new phone scan is', () {
      final l = BoardLayout([
        BoardOutput(outs.first, [const SignPiece.strip('A', 3, vertical: true)]),
      ]);
      final sent = l.toLedMap().toWledJson();
      final saved = l.toJson(mapHash: textHash(sent));
      final mine = loadBoardLayout(outputs: outs, layoutJson: saved, ledmapJson: sent, scanJson: null);
      expect(mine.hasScan, isFalse);
      expect(mine.outputs.single.pieces.single.vertical, isTrue);
      final rescanned = loadBoardLayout(outputs: outs, layoutJson: saved, ledmapJson: scan.toWledJson());
      expect(rescanned.hasScan, isTrue);
      expect(rescanned.toLedMap().width, 3);
    });

    test('v0.37 screen beside the sign becomes a matrix piece', () {
      final m = const MatrixLayout(2, 2);
      final both = signWithMatrix(scan, 3, m);
      final mx = jsonEncode({...m.toJson(), 'beside': true, 'signOutputs': 1, 'signLeds': 3});
      final r = loadBoardLayout(
        outputs: [
          ws.copyWith(count: 3),
          ws.copyWith(pins: [4], count: 4),
        ],
        matrixJson: mx,
        ledmapJson: both.toWledJson(),
      );
      expect(r.ranges().map((x) => x.p.kind), [PieceKind.strip, PieceKind.matrix]);
      expect(r.scanMap()!.width, 3);
      // Same map as before.
      final again = r.toLedMap();
      expect(again.toWledJson().contains('[\n0,1,2,-1,-1,3,4'), isTrue);
    });
  });

  group('WLED 2D page matches a board that is one matrix (Mamfred 29.12)', () {
    const tree = MatrixLayout(23, 34, vertical: true, serpentine: true);
    const out = LedOutput(type: 22, order: 0, pins: [2], count: 782);

    test('the tree: top left, vertical, zig-zag, 23 x 34', () {
      final l = BoardLayout([BoardOutput(out, [const SignPiece.matrix('Matriz', tree)])]);
      expect(l.soleMatrix()!.wledPanel(), {'b': false, 'r': false, 'v': true, 's': true, 'x': 0, 'y': 0, 'w': 23, 'h': 34});
    });

    test('a bottom-right start is WLED bottom + right', () {
      const m = MatrixLayout(8, 8, start: MatrixStart.bottomRight);
      expect(m.wledPanel()['b'], isTrue);
      expect(m.wledPanel()['r'], isTrue);
      expect(m.wledPanel()['v'], isFalse);
    });

    test('fox and tree together: no single panel, the ledmap decides', () {
      final l = BoardLayout([
        BoardOutput(out, [const SignPiece.strip('Cinta', 190), const SignPiece.matrix('Matriz', tree, x: 27)]),
      ]);
      expect(l.soleMatrix(), isNull);
      final moved = BoardLayout([BoardOutput(out, [const SignPiece.matrix('Matriz', tree, x: 3)])]);
      expect(moved.soleMatrix(), isNull);
    });
  });
}
