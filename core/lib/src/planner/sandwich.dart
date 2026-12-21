import 'dart:math' as math;

import 'plan.dart';
import 'svg_measure.dart';

/// Library ids the sandwich sign uses (see `default_components.dart`).
const sandwichBoardId = 'mat-pvc-5mm';
const sandwichSpacerId = 'mat-pvc-strip-30mm';
const sandwichFilmId = 'mat-backlit-film';

/// Reference materials of a backlit "sandwich" sign, read from the
/// maker's own drawing (Mamfred's way): a PVC base and a PVC front of the
/// same outer contour, a PVC strip glued along the spacer guide line, and
/// the backlit film on the front.
///
/// [cutColor] is the colour of the cut lines: the biggest closed one is
/// the board outline. [spacerColor] (optional) is the colour of the
/// spacer guide line; its length is the strip metres. [design] must be at
/// real size (mm). The numbers are a reference: the maker checks them.
class SandwichMaterials {
  final double boardM2;
  final double spacerM;
  const SandwichMaterials(this.boardM2, this.spacerM);

  bool get isEmpty => boardM2 <= 0 && spacerM <= 0;

  static SandwichMaterials of(SvgDesign design, {String? cutColor, String? spacerColor}) {
    var board = 0.0;
    var spacer = 0.0;
    for (final p in design.parts) {
      for (var i = 0; i < p.lines.length; i++) {
        final l = p.lines[i];
        final c = p.colorOf(i);
        if (cutColor != null && c == cutColor && _closed(l)) board = math.max(board, _area(l).abs());
        if (spacerColor != null && spacerColor.isNotEmpty && c == spacerColor) spacer += _length(l);
      }
    }
    return SandwichMaterials(board / 1e6, spacer / 1000);
  }

  /// Quote lines: base + front boards, spacer strip, film on the front.
  List<PlanExtra> extras() => [
        if (boardM2 > 0) PlanExtra(sandwichBoardId, _round(boardM2 * 2), notes: 'Base + frente (referencia del dibujo)'),
        if (spacerM > 0) PlanExtra(sandwichSpacerId, _round(spacerM), notes: 'Largo de la línea guía (referencia)'),
        if (boardM2 > 0) PlanExtra(sandwichFilmId, _round(boardM2), notes: 'Frente (referencia del dibujo)'),
      ];
}

double _round(double x) => (x * 100).ceil() / 100;

bool _closed(List<math.Point<double>> l) => l.length >= 4 && l.first.distanceTo(l.last) <= 0.5;

double _length(List<math.Point<double>> l) {
  var s = 0.0;
  for (var i = 1; i < l.length; i++) {
    s += l[i].distanceTo(l[i - 1]);
  }
  return s;
}

double _area(List<math.Point<double>> l) {
  var a = 0.0;
  for (var i = 0, j = l.length - 1; i < l.length; j = i++) {
    a += (l[j].x + l[i].x) * (l[j].y - l[i].y);
  }
  return a / 2;
}
