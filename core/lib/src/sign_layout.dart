import 'dart:convert';
import 'dart:math' as math;

import 'led_map.dart';
import 'led_matrix.dart';
import 'led_types.dart';

/// What a piece of the sign is: a strip (its LEDs anywhere, found by the
/// scan or drawn as a straight line) or a rectangular LED matrix.
enum PieceKind { strip, matrix }

/// One piece of an output (Mamfred 28.12: "gpio2: LED 1 to 90 strip, 91 to
/// 200 matrix W×H"). Pieces of one output follow each other on its data
/// line; [x], [y] place the piece on the sign's map (cells).
class SignPiece {
  final PieceKind kind;
  final String name;

  /// LEDs of a strip piece.
  final int ledCount;

  /// The grid of a matrix piece.
  final MatrixLayout? matrix;

  /// Top-left cell of the piece on the map.
  final int x, y;

  /// A strip that is not in the scan is drawn as a straight line: down
  /// when [vertical], else to the right.
  final bool vertical;

  const SignPiece.strip(this.name, this.ledCount, {this.x = 0, this.y = 0, this.vertical = false})
    : kind = PieceKind.strip,
      matrix = null;

  const SignPiece.matrix(this.name, MatrixLayout this.matrix, {this.x = 0, this.y = 0})
    : kind = PieceKind.matrix,
      ledCount = 0,
      vertical = false;

  int get count => kind == PieceKind.matrix ? matrix!.count : ledCount;

  SignPiece copyWith({String? name, int? ledCount, MatrixLayout? matrix, int? x, int? y, bool? vertical}) =>
      kind == PieceKind.matrix
      ? SignPiece.matrix(name ?? this.name, matrix ?? this.matrix!, x: x ?? this.x, y: y ?? this.y)
      : SignPiece.strip(
          name ?? this.name,
          ledCount ?? this.ledCount,
          x: x ?? this.x,
          y: y ?? this.y,
          vertical: vertical ?? this.vertical,
        );

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'name': name,
    if (kind == PieceKind.strip) 'leds': ledCount,
    if (kind == PieceKind.strip && vertical) 'vertical': true,
    if (kind == PieceKind.matrix) 'matrix': matrix!.toJson(),
    'x': x,
    'y': y,
  };

  factory SignPiece.fromJson(Map<String, dynamic> j) {
    final x = (j['x'] as num?)?.toInt() ?? 0, y = (j['y'] as num?)?.toInt() ?? 0;
    final name = j['name'] as String? ?? '';
    if (j['kind'] == 'matrix') {
      return SignPiece.matrix(name, MatrixLayout.fromJson((j['matrix'] as Map).cast<String, dynamic>()), x: x, y: y);
    }
    return SignPiece.strip(name, (j['leds'] as num?)?.toInt() ?? 0, x: x, y: y, vertical: j['vertical'] == true);
  }
}

/// One output (data pin) of the board: its LED type and its pieces.
class BoardOutput {
  /// Type, colour order and pins; its count is the pieces' sum.
  final LedOutput led;
  final List<SignPiece> pieces;

  BoardOutput(LedOutput led, List<SignPiece> pieces)
    : pieces = List.unmodifiable(pieces),
      led = led.copyWith(count: pieces.fold<int>(0, (s, p) => s + p.count));

  int get count => led.count;

  BoardOutput copyWith({LedOutput? led, List<SignPiece>? pieces}) =>
      BoardOutput(led ?? this.led, pieces ?? this.pieces);
}

/// Where one piece sits on the strip: LEDs [first] to [last] (from 0).
typedef PieceRange = ({int output, int piece, int first, int last, SignPiece p});

/// Most LEDs one ESP32 board drives.
const boardMaxLeds = 4096;

/// The whole board (Mamfred 28.12, "Placa y LED"): outputs with their
/// pieces, plus the brightness limiter. Pieces are numbered along the
/// outputs, so the Studio knows from the start what each LED is.
class BoardLayout {
  final List<BoardOutput> outputs;

  /// Brightness limiter for the power supply, in mA. 0 = no limit (WLED's
  /// default of 850 mA made a new board look very dim: Mamfred 28.12).
  final int powerLimitMa;

  BoardLayout(List<BoardOutput> outputs, {this.powerLimitMa = 0}) : outputs = List.unmodifiable(outputs);

  int get total => outputs.fold<int>(0, (s, o) => s + o.count);

  BoardLayout copyWith({List<BoardOutput>? outputs, int? powerLimitMa}) =>
      BoardLayout(outputs ?? this.outputs, powerLimitMa: powerLimitMa ?? this.powerLimitMa);

  /// Every piece with its LED numbers, in strip order.
  List<PieceRange> ranges() {
    final out = <PieceRange>[];
    var next = 0;
    for (var o = 0; o < outputs.length; o++) {
      final ps = outputs[o].pieces;
      for (var k = 0; k < ps.length; k++) {
        out.add((output: o, piece: k, first: next, last: next + ps[k].count - 1, p: ps[k]));
        next += ps[k].count;
      }
    }
    return out;
  }

  /// cfg.json part: the outputs and the brightness limiter (global and on
  /// every output: WLED 16 limits each output on its own).
  Map<String, dynamic> cfg() {
    final outs = [for (final o in outputs) o.led];
    final base = ledOutputsCfg(outs);
    final ins = (base['hw']['led']['ins'] as List).cast<Map<String, dynamic>>();
    final total = this.total;
    for (var i = 0; i < ins.length; i++) {
      ins[i]['maxpwr'] = powerLimitMa <= 0 || total == 0 ? 0 : math.max(250, powerLimitMa * outs[i].count ~/ total);
      ins[i]['ledma'] = ins[i]['ledma'] ?? 55;
    }
    return {
      'hw': {
        'led': {'total': total, 'maxpwr': powerLimitMa <= 0 ? 0 : powerLimitMa, 'ins': ins},
      },
    };
  }

  /// The map of the whole board. Strip pieces take their LEDs' places from
  /// [scan] when it has them (moved so the piece's corner is at x, y);
  /// otherwise they are drawn as a straight line. Matrices are drawn from
  /// their wiring. Where two pieces cover a cell, the later one wins
  /// ([overlaps] tells).
  LedMap toLedMap({LedMap? scan, String name = 'Pixel Fox'}) {
    final placed = _placed(scan);
    var w = 1, h = 1;
    for (final c in placed) {
      w = math.max(w, c.x + 1);
      h = math.max(h, c.y + 1);
    }
    final grid = List<int>.filled(w * h, -1);
    for (final c in placed) {
      grid[c.y * w + c.x] = c.led;
    }
    return LedMap(name, w, h, grid);
  }

  /// LEDs that land on a cell another LED already uses.
  int overlaps({LedMap? scan}) {
    final seen = <int>{};
    var n = 0;
    for (final c in _placed(scan)) {
      if (!seen.add(c.y * 100000 + c.x)) n++;
    }
    return n;
  }

  /// Cells of one piece on the map (for drawing and dragging it).
  List<({int x, int y, int led})> pieceCells(PieceRange r, {LedMap? scan}) {
    final p = r.p;
    final out = <({int x, int y, int led})>[];
    if (p.kind == PieceKind.matrix) {
      final c = p.matrix!.cells();
      for (var k = 0; k < c.length; k++) {
        out.add((x: p.x + c[k].x, y: p.y + c[k].y, led: r.first + k));
      }
      return out;
    }
    final fromScan = scan == null ? const <({int x, int y, int led})>[] : _scanned(scan, r.first, r.last);
    if (fromScan.isNotEmpty) {
      var minX = 1 << 30, minY = 1 << 30;
      for (final c in fromScan) {
        minX = math.min(minX, c.x);
        minY = math.min(minY, c.y);
      }
      return [for (final c in fromScan) (x: c.x - minX + p.x, y: c.y - minY + p.y, led: c.led)];
    }
    for (var k = 0; k < p.ledCount; k++) {
      out.add(p.vertical ? (x: p.x, y: p.y + k, led: r.first + k) : (x: p.x + k, y: p.y, led: r.first + k));
    }
    return out;
  }

  /// How far right and down a piece reaches on the map (for placing the
  /// next piece beside the others).
  ({int w, int h}) size({LedMap? scan}) {
    var w = 0, h = 0;
    for (final c in _placed(scan)) {
      w = math.max(w, c.x + 1);
      h = math.max(h, c.y + 1);
    }
    return (w: w, h: h);
  }

  List<({int x, int y, int led})> _placed(LedMap? scan) => [for (final r in ranges()) ...pieceCells(r, scan: scan)];

  static List<({int x, int y, int led})> _scanned(LedMap scan, int first, int last) {
    final out = <({int x, int y, int led})>[];
    for (var y = 0; y < scan.height; y++) {
      for (var x = 0; x < scan.width; x++) {
        final led = scan.ledAt(x, y);
        if (led >= first && led <= last) out.add((x: x, y: y, led: led));
      }
    }
    return out;
  }

  /// /pfgroups.json: one Studio track per piece.
  String groupsJson() => jsonEncode({
    'groups': [
      for (final r in ranges()) {'name': r.p.name, 'leds': '${r.first}-${r.last}'},
    ],
  });

  /// What the board keeps in /pflayout.json (the LED types stay in cfg).
  /// [mapHash] = [textHash] of the ledmap sent with it, so a later scan
  /// from the phone (a new ledmap) is noticed.
  String toJson({String? mapHash}) => jsonEncode({
    'v': 1,
    'powerLimitMa': powerLimitMa,
    if (mapHash != null) 'mapHash': mapHash,
    'outputs': [
      for (final o in outputs)
        {
          'pieces': [for (final p in o.pieces) p.toJson()],
        },
    ],
  });

  /// The layout kept on the board, put back on the board's [current]
  /// outputs. When the saved file does not fit them any more (outputs
  /// changed in WLED), each output becomes one strip piece.
  static BoardLayout fromBoard(
    List<LedOutput> current, {
    String? saved,
    int powerLimitMa = 0,
    String stripName = 'Cinta',
  }) {
    final j = _decode(saved);
    final savedOuts = j?['outputs'] as List?;
    final limit = (j?['powerLimitMa'] as num?)?.toInt() ?? powerLimitMa;
    final outs = <BoardOutput>[];
    for (var i = 0; i < current.length; i++) {
      List<SignPiece>? pieces;
      if (savedOuts != null && i < savedOuts.length && savedOuts[i] is Map) {
        pieces = [
          for (final p in ((savedOuts[i] as Map)['pieces'] as List? ?? const []))
            if (p is Map) SignPiece.fromJson(p.cast<String, dynamic>()),
        ];
        if (pieces.fold<int>(0, (s, p) => s + p.count) != current[i].count) pieces = null;
      }
      outs.add(BoardOutput(current[i], pieces ?? [SignPiece.strip('$stripName ${i + 1}', current[i].count)]));
    }
    return BoardLayout(outs, powerLimitMa: limit);
  }

  static Map<String, dynamic>? _decode(String? s) {
    if (s == null || s.trim().isEmpty) return null;
    try {
      final j = jsonDecode(s);
      return j is Map<String, dynamic> ? j : null;
    } on FormatException {
      return null;
    }
  }
}

/// Brightness limiter now set on the board, in mA (0 = off), from cfg.json.
int powerLimitFromCfg(Map<String, dynamic> cfg) {
  final led = (cfg['hw'] as Map?)?['led'] as Map?;
  final global = (led?['maxpwr'] as num?)?.toInt() ?? 0;
  if (global <= 0) return 0;
  final ins = led?['ins'] as List? ?? const [];
  // WLED 16 limits each output: off on every output means off. An output
  // that doesn't say follows the global limit.
  final perOut = [
    for (final o in ins)
      if (o is Map && o['maxpwr'] is num) (o['maxpwr'] as num).toInt(),
  ];
  if (perOut.isNotEmpty && perOut.every((m) => m == 0)) return 0;
  return global;
}

/// A problem with [l] that stops "Guardar" (Spanish, or English with
/// [en]), or null.
String? checkLayout(BoardLayout l, {bool en = false}) {
  String t(String es, String english) => en ? english : es;
  if (l.outputs.isEmpty) return t('Agrega al menos una salida.', 'Add at least one output.');
  if (l.total > boardMaxLeds) {
    return t(
      'Son ${l.total} LED: una placa ESP32 maneja hasta $boardMaxLeds.',
      'That is ${l.total} LEDs: one ESP32 board drives up to $boardMaxLeds.',
    );
  }
  final pins = <int>{};
  for (var i = 0; i < l.outputs.length; i++) {
    final o = l.outputs[i];
    if (o.pieces.isEmpty || o.count < 1) {
      return t(
        'La salida ${i + 1} no tiene LED: agrega una cinta o una matriz, o bórrala.',
        'Output ${i + 1} has no LEDs: add a strip or a matrix, or delete it.',
      );
    }
    for (final p in o.pieces) {
      if (p.kind == PieceKind.matrix && !p.matrix!.isValid) {
        return t(
          '«${p.name}»: el ancho y el alto van de 2 a ${MatrixLayout.maxSide} LED.',
          '"${p.name}": width and height go from 2 to ${MatrixLayout.maxSide} LEDs.',
        );
      }
      if (p.kind == PieceKind.strip && p.ledCount < 1) {
        return t('«${p.name}» necesita al menos 1 LED.', '"${p.name}" needs at least 1 LED.');
      }
    }
    final problem = checkOutput(o.led, chipFor(o.led.type, o.led.order), en: en);
    if (problem != null) return '${t('Salida', 'Output')} ${i + 1}: $problem';
    for (final p in o.led.pins) {
      if (!pins.add(p)) {
        return t('Dos salidas no pueden usar el mismo pin ($p).', 'Two outputs can not use the same pin ($p).');
      }
    }
  }
  return null;
}

/// Short stable fingerprint of a file's text (FNV-1a, 32 bit, hex).
String textHash(String s) {
  var h = 0x811c9dc5;
  for (final c in utf8.encode(s)) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// What "Placa y LED" starts from: the layout and the scan-only map.
typedef LoadedBoard = ({BoardLayout layout, LedMap? scan});

/// Rebuilds the board's pieces from what it stores: [layoutJson]
/// (/pflayout.json, v0.39), else an older screen set-up [matrixJson]
/// (/pfmatrix.json, v0.37), else one strip per output. [ledmapJson] is
/// the board's map; it is the scan unless it is the map "Placa y LED"
/// sent itself (then the scan is [scanJson], /pfscan.json).
LoadedBoard loadBoardLayout({
  required List<LedOutput> outputs,
  String? layoutJson,
  String? matrixJson,
  String? ledmapJson,
  String? scanJson,
  int powerLimitMa = 0,
  String stripName = 'Cinta',
  String matrixName = 'Matriz',
}) {
  LedMap? parse(String? s) {
    if (s == null || s.trim().isEmpty) return null;
    try {
      final m = LedMap.fromWledJson(s);
      return m.positions().isEmpty ? null : m;
    } on Object {
      return null;
    }
  }

  final board = parse(ledmapJson);
  final saved = BoardLayout._decode(layoutJson);
  if (saved != null) {
    final sent = saved['mapHash'] as String?;
    final ours = ledmapJson != null && sent != null && textHash(ledmapJson) == sent;
    return (
      layout: BoardLayout.fromBoard(outputs, saved: layoutJson, powerLimitMa: powerLimitMa, stripName: stripName),
      scan: ours ? parse(scanJson) : board,
    );
  }
  final mx = BoardLayout._decode(matrixJson);
  if (mx != null && outputs.isNotEmpty) {
    final m = MatrixLayout.fromJson(mx);
    if (mx['beside'] == true) {
      final n = ((mx['signOutputs'] as num?)?.toInt() ?? outputs.length - 1).clamp(0, outputs.length);
      final leds = (mx['signLeds'] as num?)?.toInt() ?? 0;
      final scan = board != null && leds > 0 ? signPart(board, leds) : null;
      final left = scan == null ? 0 : scan.width + matrixGap;
      return (
        layout: BoardLayout([
          for (var i = 0; i < outputs.length; i++)
            BoardOutput(outputs[i], [
              i == n && outputs[i].count == m.count
                  ? SignPiece.matrix(matrixName, m, x: left)
                  : SignPiece.strip('$stripName ${i + 1}', outputs[i].count),
            ]),
        ], powerLimitMa: powerLimitMa),
        scan: scan,
      );
    }
    if (outputs.length == 1 && outputs.first.count == m.count) {
      return (
        layout: BoardLayout([
          BoardOutput(outputs.first, [SignPiece.matrix(matrixName, m)]),
        ], powerLimitMa: powerLimitMa),
        scan: null,
      );
    }
  }
  return (layout: BoardLayout.fromBoard(outputs, powerLimitMa: powerLimitMa, stripName: stripName), scan: board);
}
