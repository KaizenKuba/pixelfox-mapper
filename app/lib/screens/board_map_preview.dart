import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../studio/studio_common.dart' show tr;

/// Colours of the pieces on the map, in strip order.
const pieceColours = [
  Color(0xFFFF8A00),
  Color(0xFF2E9BFF),
  Color(0xFF2ECC71),
  Color(0xFFE84393),
  Color(0xFFF1C40F),
  Color(0xFF9B59B6),
  Color(0xFF1ABC9C),
  Color(0xFFE74C3C),
];

Color pieceColour(int i) => pieceColours[i % pieceColours.length];

/// The board's map with every piece in its colour. Drag a piece to move
/// it (Mamfred 28.12: build the sign bigger or smaller by adding strips
/// and matrices to the preview).
class BoardMapPreview extends StatefulWidget {
  final BoardLayout layout;

  /// Index in [BoardLayout.ranges] of the piece to show highlighted.
  final int? selected;
  final ValueChanged<int> onSelect;

  /// A piece moved to a new top-left cell.
  final void Function(int range, int x, int y) onMove;

  const BoardMapPreview({
    super.key,
    required this.layout,
    required this.selected,
    required this.onSelect,
    required this.onMove,
  });

  @override
  State<BoardMapPreview> createState() => _BoardMapPreviewState();
}

class _BoardMapPreviewState extends State<BoardMapPreview> {
  int? _drag;
  Offset _start = Offset.zero;
  ({int x, int y}) _from = (x: 0, y: 0);

  /// Cells shown: the pieces plus room to drag them right and down.
  static const _room = 6;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ranges = widget.layout.ranges();
    final cells = [for (final r in ranges) widget.layout.pieceCells(r)];
    final size = widget.layout.size();
    final cols = size.w + _room, rows = size.h + _room;
    return LayoutBuilder(
      builder: (context, c) {
        final cell = math.max(2.0, math.min(c.maxWidth / cols, (c.maxHeight.isFinite ? c.maxHeight : 420) / rows));
        Offset toCell(Offset p) => Offset(p.dx / cell, p.dy / cell);
        int? hit(Offset p) {
          final q = toCell(p);
          var best = 1.6, found = -1;
          for (var i = 0; i < cells.length; i++) {
            for (final k in cells[i]) {
              final d = (Offset(k.x + 0.5, k.y + 0.5) - q).distance;
              if (d < best) {
                best = d;
                found = i;
              }
            }
          }
          return found < 0 ? null : found;
        }

        return GestureDetector(
          onTapDown: (d) {
            final i = hit(d.localPosition);
            if (i != null) widget.onSelect(i);
          },
          onPanStart: (d) {
            final i = hit(d.localPosition);
            if (i == null) return;
            widget.onSelect(i);
            _drag = i;
            _start = d.localPosition;
            _from = (x: ranges[i].p.x, y: ranges[i].p.y);
          },
          onPanUpdate: (d) {
            final i = _drag;
            if (i == null) return;
            final delta = toCell(d.localPosition) - toCell(_start);
            final x = math.max(0, _from.x + delta.dx.round()), y = math.max(0, _from.y + delta.dy.round());
            if (x != ranges[i].p.x || y != ranges[i].p.y) widget.onMove(i, x, y);
          },
          onPanEnd: (_) => _drag = null,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF111111),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: CustomPaint(
              size: Size(cols * cell, rows * cell),
              painter: _MapPainter(cells, cell, widget.selected),
            ),
          ),
        );
      },
    );
  }
}

class _MapPainter extends CustomPainter {
  final List<List<({int x, int y, int led})>> cells;
  final double cell;
  final int? selected;
  _MapPainter(this.cells, this.cell, this.selected);

  @override
  void paint(Canvas canvas, Size size) {
    final seen = <int>{};
    final r = math.max(1.0, cell * 0.38);
    for (var i = 0; i < cells.length; i++) {
      final paint = Paint()..color = pieceColour(i).withValues(alpha: selected == null || selected == i ? 1 : 0.45);
      final over = Paint()..color = Colors.red;
      // The wiring: a thin line from LED to LED in strip order, so "by
      // rows" and "by columns" look different (Mamfred's tree 28.12).
      if (cells[i].length > 1) {
        final path = Path()..moveTo((cells[i].first.x + 0.5) * cell, (cells[i].first.y + 0.5) * cell);
        for (final k in cells[i].skip(1)) {
          path.lineTo((k.x + 0.5) * cell, (k.y + 0.5) * cell);
        }
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.6, cell * 0.12)
            ..color = pieceColour(i).withValues(alpha: 0.5),
        );
      }
      for (final k in cells[i]) {
        final c = Offset((k.x + 0.5) * cell, (k.y + 0.5) * cell);
        canvas.drawCircle(c, r, seen.add(k.y * 100000 + k.x) ? paint : over);
      }
      // LED 1 of the piece in white, where the strip comes in.
      if (cells[i].isNotEmpty) {
        final f = cells[i].first;
        canvas.drawCircle(Offset((f.x + 0.5) * cell, (f.y + 0.5) * cell), r * 1.3, Paint()..color = Colors.white);
      }
      if (selected == i && cells[i].isNotEmpty) {
        var minX = 1 << 30, minY = 1 << 30, maxX = 0, maxY = 0;
        for (final k in cells[i]) {
          minX = math.min(minX, k.x);
          minY = math.min(minY, k.y);
          maxX = math.max(maxX, k.x);
          maxY = math.max(maxY, k.y);
        }
        canvas.drawRect(
          Rect.fromLTRB(minX * cell, minY * cell, (maxX + 1) * cell, (maxY + 1) * cell),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = Colors.white70,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => true;
}

/// Short text of where a piece sits on the strip: "LED 1–90".
String pieceRangeText(PieceRange r) => 'LED ${r.first + 1}–${r.last + 1}';

/// Name of a matrix corner.
String matrixStartName(MatrixStart s) => switch (s) {
  MatrixStart.topLeft => tr('Arriba a la izquierda', 'Top left'),
  MatrixStart.topRight => tr('Arriba a la derecha', 'Top right'),
  MatrixStart.bottomLeft => tr('Abajo a la izquierda', 'Bottom left'),
  MatrixStart.bottomRight => tr('Abajo a la derecha', 'Bottom right'),
};
