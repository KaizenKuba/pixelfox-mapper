import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

/// The sign as glowing dots at the scanned LED positions.
class DotPreview extends StatelessWidget {
  final List<math.Point<double>?> leds;
  final Uint8List? rgb;
  const DotPreview({super.key, required this.leds, this.rgb});

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _DotPainter(leds, rgb), child: const SizedBox.expand());
}

class _DotPainter extends CustomPainter {
  final List<math.Point<double>?> leds;
  final Uint8List? rgb;
  _DotPainter(this.leds, this.rgb);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0B0B10));
    final pts = leds.whereType<math.Point<double>>();
    if (pts.isEmpty) return;
    var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
    for (final p in pts) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
    const pad = 6.0;
    final w = math.max(1.0, maxX - minX), h = math.max(1.0, maxY - minY);
    final scale = math.min((size.width - 2 * pad) / w, (size.height - 2 * pad) / h);
    final ox = (size.width - w * scale) / 2, oy = (size.height - h * scale) / 2;
    final r = (math.sqrt(size.width * size.height / pts.length) * 0.32).clamp(1.2, 5.0);
    final paint = Paint();
    final c = rgb;
    for (var i = 0; i < leds.length; i++) {
      final p = leds[i];
      if (p == null) continue;
      final col = c != null && c.length >= i * 3 + 3
          ? Color.fromARGB(255, c[i * 3], c[i * 3 + 1], c[i * 3 + 2])
          : const Color(0xFF2A2A33);
      paint.color = col;
      canvas.drawCircle(Offset(ox + (p.x - minX) * scale, oy + (p.y - minY) * scale), r, paint);
    }
  }

  @override
  bool shouldRepaint(_DotPainter old) => old.rgb != rgb || old.leds != leds;
}
