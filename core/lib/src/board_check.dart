import 'dart:math' as math;
import 'dart:typed_data';

import 'led_map.dart';
import 'led_types.dart';
import 'sign_layout.dart';

/// What the board really kept after "Guardar en la placa" (Mamfred 28.12:
/// WLED showed another LED count, pin and matrix than the app). Compares
/// the saved [want] with the board's /json/cfg and ledmap.json read back
/// after the restart. Empty = the board has exactly what was saved.
/// Spanish texts, or English with [en].
List<String> boardMismatches(
  BoardLayout want,
  Map<String, dynamic> cfg,
  String? boardMap, {
  required String wantMap,
  bool en = false,
}) {
  String m(String es, String english) => en ? english : es;
  final out = <String>[];
  final got = ledOutputsFromCfg(cfg);
  if (got.length != want.outputs.length) {
    out.add(
      m(
        'La placa tiene ${got.length} salida(s) de LED, se guardaron ${want.outputs.length}.',
        'The board has ${got.length} LED output(s), ${want.outputs.length} were saved.',
      ),
    );
  }
  for (var i = 0; i < math.min(got.length, want.outputs.length); i++) {
    final g = got[i], w = want.outputs[i].led;
    final n = i + 1;
    if (g.pins.isEmpty || w.pins.isEmpty || g.pins.first != w.pins.first) {
      final gp = g.pins.isEmpty ? '-' : '${g.pins.first}';
      out.add(m('Salida $n: la placa usa el pin $gp, no el ${w.pins.first}.',
          'Output $n: the board uses pin $gp, not ${w.pins.first}.'));
    }
    if (g.count != w.count) {
      out.add(m('Salida $n: la placa tiene ${g.count} LED, no ${w.count}.',
          'Output $n: the board has ${g.count} LEDs, not ${w.count}.'));
    }
    if (g.type != w.type) {
      out.add(m('Salida $n: otro tipo de LED en la placa (${g.type}, no ${w.type}).',
          'Output $n: another LED type on the board (${g.type}, not ${w.type}).'));
    }
  }
  final wantGrid = LedMap.fromWledJson(wantMap);
  final grid = boardMatrix(cfg);
  if (grid == null || grid.w != wantGrid.width || grid.h != wantGrid.height) {
    final want = '${wantGrid.width}×${wantGrid.height}';
    out.add(grid == null
        ? m('La placa no tiene matriz; se guardó una de $want.', 'The board has no matrix; one of $want was saved.')
        : m('La placa tiene una matriz de ${grid.w}×${grid.h}; se guardó una de $want.',
            'The board has a ${grid.w}×${grid.h} matrix; one of $want was saved.'));
  }
  if (boardMap == null) {
    out.add(m('La placa no tiene el mapa (ledmap.json).', 'The board has no map (ledmap.json).'));
  } else {
    final cells = _cellsOrNull(boardMap);
    if (cells == null || !_same(cells, wantGrid.cells)) {
      out.add(m('El mapa de la placa (ledmap.json) no es el que se guardó.',
          'The map on the board (ledmap.json) is not the one saved.'));
    }
  }
  return out;
}

/// The 2D grid WLED has (hw.led.matrix, first panel), or null for 1D.
({int w, int h})? boardMatrix(Map<String, dynamic> cfg) {
  final matrix = ((cfg['hw'] as Map?)?['led'] as Map?)?['matrix'] as Map?;
  final panels = matrix?['panels'] as List?;
  if (panels == null || panels.isEmpty || panels.first is! Map) return null;
  final p = panels.first as Map;
  final w = (p['w'] as num?)?.toInt() ?? 0, h = (p['h'] as num?)?.toInt() ?? 0;
  return w > 0 && h > 0 ? (w: w, h: h) : null;
}

List<int>? _cellsOrNull(String text) {
  try {
    return LedMap.fromWledJson(text).cells;
  } on FormatException {
    return null;
  } on TypeError {
    return null;
  }
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Colours of the order test ([orderTestFrame]).
const orderTestFirst = 0xFFFFFF, orderTestTop = 0xFF0000, orderTestLeft = 0x00FF00, orderTestRest = 0x000814;

/// One RGB frame (3 bytes per LED, in strip order) that shows on the real
/// sign how the app thinks each piece is wired: in every piece the top
/// row is red, the left column green and LED 1 white; the rest is a dim
/// blue. If the red line is not on top of the real matrix, the corner or
/// "by columns" is wrong (Mamfred's tree, 28.12).
Uint8List orderTestFrame(BoardLayout l) {
  final rgb = Uint8List(l.total * 3);
  void put(int led, int c) {
    if (led < 0 || led >= l.total) return;
    rgb[led * 3] = (c >> 16) & 255;
    rgb[led * 3 + 1] = (c >> 8) & 255;
    rgb[led * 3 + 2] = c & 255;
  }

  for (final r in l.ranges()) {
    final cells = l.pieceCells(r);
    if (cells.isEmpty) continue;
    final minX = cells.map((c) => c.x).reduce(math.min);
    final minY = cells.map((c) => c.y).reduce(math.min);
    for (final c in cells) {
      put(c.led, c.y == minY ? orderTestTop : (c.x == minX ? orderTestLeft : orderTestRest));
    }
    put(r.first, orderTestFirst);
  }
  return rgb;
}
