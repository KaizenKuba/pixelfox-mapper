import 'dart:math' as math;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'layout.dart';

/// The sign drawn in a PDF, from the SVG drawing of the plan.
/// - [SignStyle.night]: dark background, LEDs as glowing dots in rainbow
///   colours along the strip (the quote: what the client gets).
/// - [SignStyle.route]: white background, the strip path in green with the
///   first LED, direction arrow and LED numbers of each group (the
///   assembly guide: how to lay the strip so the map matches).
enum SignStyle { night, route }

const _green = PdfColor.fromInt(0xFF16A34A);

pw.Widget signDrawingPdf(SignLayout l, {SignStyle style = SignStyle.night, double height = 220, double width = 540}) {
  final b = l.bounds;
  if (b.width <= 0 && b.height <= 0) return pw.SizedBox();
  const pad = 14.0;
  final k = math.min((width - 2 * pad) / math.max(b.width, 1e-6), (height - 2 * pad) / math.max(b.height, 1e-6));
  final w = b.width * k + 2 * pad, h = b.height * k + 2 * pad;
  // PDF y goes up: flip.
  PdfPoint at(math.Point<double> p) => PdfPoint((p.x - b.left) * k + pad, h - ((p.y - b.top) * k + pad));
  final night = style == SignStyle.night;

  void lines(PdfGraphics c, List<List<math.Point<double>>> ls) {
    for (final line in ls) {
      if (line.length < 2) continue;
      final a = at(line.first);
      c.moveTo(a.x, a.y);
      for (final p in line.skip(1)) {
        final q = at(p);
        c.lineTo(q.x, q.y);
      }
    }
  }

  final labels = <pw.Widget>[];
  final painter = pw.CustomPaint(
    size: PdfPoint(w, h),
    painter: (c, size) {
      if (night) {
        c
          ..setFillColor(const PdfColor.fromInt(0xFF0B0908))
          ..drawRRect(0, 0, w, h, 6, 6)
          ..fillPath();
      }
      for (final d in l.drawings) {
        c
          ..setStrokeColor(night
              ? (d.addressable ? const PdfColor.fromInt(0xFF3A3A3A) : const PdfColor.fromInt(0xFFFF6A3D))
              : PdfColors.grey500)
          ..setLineWidth(night && !d.addressable ? 2.2 : 0.6);
        lines(c, d.shape);
        c.strokePath();
      }
      if (night) {
        final n = math.max(1, l.pixelCount);
        final r = math.max(0.8, math.min(2.2, 6 * k));
        for (var i = 0; i < l.spots.length; i++) {
          final p = l.spots[i];
          if (p == null) continue;
          final q = at(p);
          final col = PdfColorHsv(360.0 * i / n, 0.85, 1);
          c
            ..saveContext()
            ..setGraphicState(const PdfGraphicState(opacity: 0.28))
            ..setFillColor(col)
            ..drawEllipse(q.x, q.y, r * 2.4, r * 2.4)
            ..fillPath()
            ..restoreContext()
            ..setFillColor(col)
            ..drawEllipse(q.x, q.y, r, r)
            ..fillPath();
        }
      } else {
        PdfPoint? prev;
        for (final g in l.groups) {
          final runs = l.runsOf(g);
          for (var j = 0; j < runs.length; j++) {
            final run = runs[j];
            if (prev != null) {
              // Jump wire to the next shape: thin grey.
              final a = at(run.first);
              c
                ..setStrokeColor(PdfColors.grey400)
                ..setLineWidth(0.4)
                ..setLineDashPattern([2, 2])
                ..moveTo(prev.x, prev.y)
                ..lineTo(a.x, a.y)
                ..strokePath()
                ..setLineDashPattern();
            }
            c
              ..setStrokeColor(_green)
              ..setLineWidth(1.1);
            lines(c, [run]);
            c.strokePath();
            prev = at(run.last);
          }
          if (runs.isEmpty || runs.first.length < 2) continue;
          final s0 = at(runs.first[0]), s1 = at(runs.first[1]);
          c
            ..setFillColor(_green)
            ..drawEllipse(s0.x, s0.y, 3, 3)
            ..fillPath();
          // Arrow on the first step: the direction to lay the strip.
          final ang = math.atan2(s1.y - s0.y, s1.x - s0.x);
          final tip = PdfPoint(s0.x + math.cos(ang) * 9, s0.y + math.sin(ang) * 9);
          c
            ..moveTo(tip.x, tip.y)
            ..lineTo(tip.x - math.cos(ang - 0.5) * 5, tip.y - math.sin(ang - 0.5) * 5)
            ..lineTo(tip.x - math.cos(ang + 0.5) * 5, tip.y - math.sin(ang + 0.5) * 5)
            ..closePath()
            ..fillPath();
        }
      }
    },
  );
  if (!night) {
    for (final g in l.groups) {
      final runs = l.runsOf(g);
      if (runs.isEmpty) continue;
      final s0 = at(runs.first.first);
      labels.add(pw.Positioned(
        left: math.min(w - 60, s0.x + 4),
        top: math.max(0, h - s0.y - 12),
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 0.5),
          color: PdfColors.white,
          child: pw.Text('${g.name} · ${g.first}–${g.last}', style: const pw.TextStyle(fontSize: 6, color: _green)),
        ),
      ));
    }
  }
  return pw.SizedBox(width: w, height: h, child: pw.Stack(children: [painter, ...labels]));
}
