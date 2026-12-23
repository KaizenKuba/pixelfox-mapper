import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../main.dart' show fox;
import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../wled/wled_client.dart';
import 'effects_screen.dart';
import 'show_screen.dart';

class ResultScreen extends StatefulWidget {
  final ScanResult result;
  final GrayImage fullPhoto;
  final WledClient? wled;

  /// Parts of a scan by parts: stored on the board as LED groups
  /// (/pfgroups.json) for the PC studio.
  final List<ScanPart>? parts;

  /// The same scan with short gaps filled in ("completar"); null = none
  /// to fill.
  final ScanResult? completed;

  /// Shows "Escanear sólo los que faltan": the screen then closes with
  /// [scanMissing] and the scan screen scans only those LEDs.
  final bool canScanMissing;

  /// Shows "Enviar informe del escaneo" (photos + numbers).
  final Future<void> Function(BuildContext context, ScanResult shown)? onReport;

  /// What the screen returns for "scan only the missing ones".
  static const scanMissing = 'missing';

  const ResultScreen(
      {super.key,
      required this.result,
      required this.fullPhoto,
      this.wled,
      this.parts,
      this.completed,
      this.canScanMissing = false,
      this.onReport});

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> with LangAware {
  int _turns = 0;
  bool _mirror = false;
  bool _sending = false;
  bool _sent = false;
  bool _complete = true;

  ScanResult get r {
    final c = widget.completed;
    return _complete && c != null ? c : widget.result;
  }

  (Map<int, LedPoint>, int, int) get _points {
    final pts = turnPoints(r.found, r.imageWidth, r.imageHeight,
        quarterTurns: _turns, mirror: _mirror);
    final odd = _turns.isOdd;
    return (pts, odd ? r.imageHeight : r.imageWidth, odd ? r.imageWidth : r.imageHeight);
  }

  LedMap get _map => const LedMapBuilder().build('Pixel Fox', _points.$1);

  Future<void> _send() async {
    final m = _map;
    setState(() => _sending = true);
    final msg = ScaffoldMessenger.of(context);
    try {
      await widget.wled!.uploadLedmap(m.toWledJson());
      await widget.wled!.setMatrix(m.width, m.height);
      // Photo of the sign with the LED spots, for the PC studio preview.
      try {
        final ph = widget.fullPhoto;
        final (jpg, spots) = signPhoto(
            ph.width, ph.height, ph.data,
            {for (final e in r.found.entries) e.key: math.Point(e.value.x, e.value.y)},
            r.ledCount,
            quarterTurns: _turns, mirror: _mirror);
        await widget.wled!.uploadFile(jpg, '/pfphoto.jpg');
        await widget.wled!.uploadFile(Uint8List.fromList(utf8.encode(spots)), '/pfphoto.json');
      } catch (_) {
        // The studio still works without the photo.
      }
      final parts = widget.parts;
      if (parts != null && parts.isNotEmpty) {
        try {
          final groups = [
            for (final p in parts) {'name': p.name, 'leds': '${p.first}-${p.last}'}
          ];
          await widget.wled!
              .uploadFile(Uint8List.fromList(utf8.encode(jsonEncode({'groups': groups}))), '/pfgroups.json');
        } catch (_) {}
      }
      await widget.wled!.reboot();
      msg.showSnackBar(SnackBar(content: Text(S.of('sent'))));
      // When the board is back, stretch the segment over the new grid.
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(seconds: 3));
        try {
          await widget.wled!.fullSegment(m.width, m.height);
          break;
        } catch (_) {}
      }
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      msg.showSnackBar(SnackBar(content: Text('${S.of('error')}: $e')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (pts, w, h) = _points;
    final map = _map;
    final missing = r.missing;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(S.of('result'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        AspectRatio(
          aspectRatio: w / h,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF0B0908),
              borderRadius: BorderRadius.circular(12),
            ),
            child: CustomPaint(painter: _MapPainter(pts, w, h)),
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: Text('${widget.result.found.length} / ${r.ledCount} ${S.of('found')}', style: t.titleLarge),
          ),
          IconButton(
            tooltip: S.of('rotate'),
            icon: const Icon(Icons.rotate_90_degrees_cw),
            onPressed: () => setState(() => _turns = (_turns + 1) % 4),
          ),
          IconButton(
            tooltip: S.of('mirror'),
            icon: const Icon(Icons.flip),
            onPressed: () => setState(() => _mirror = !_mirror),
          ),
        ]),
        Text('${S.of('missing')}: ${missing.isEmpty ? S.of('none') : _ranges(missing)}'),
        Text('${S.of('grid')}: ${map.width} × ${map.height}'),
        if (widget.completed case final c?)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _complete,
            onChanged: (v) => setState(() => _complete = v),
            title: Text(tr('Completar huecos (+${guessedCount(c)} LED)', 'Fill gaps (+${guessedCount(c)} LEDs)')),
            subtitle: Text(tr(
                'Un LED que no se vio, entre dos encontrados, se pone en medio (anillo hueco en el dibujo).',
                'A LED that was not seen, between two found ones, goes in between (hollow ring in the drawing).')),
          ),
        if (widget.canScanMissing && widget.result.missing.isNotEmpty) ...[
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.youtube_searched_for),
            label: Text(tr('Escanear sólo los que faltan (${widget.result.missing.length})',
                'Scan only the missing ones (${widget.result.missing.length})')),
            onPressed: () => Navigator.of(context).pop(ResultScreen.scanMissing),
          ),
          Text(
              tr('No muevas el teléfono: los encontrados se quedan donde están.',
                  "Don't move the phone: the found ones stay where they are."),
              style: t.bodySmall),
        ],
        const SizedBox(height: 20),
        if (widget.wled != null)
          FilledButton.icon(
            icon: const Icon(Icons.upload),
            label: Text(S.of('send')),
            onPressed: _sending ? null : _send,
          ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.auto_awesome),
          label: Text(S.of('pfEffects')),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => ShowScreen(
                    ledCount: r.ledCount,
                    points: {for (final e in pts.entries) e.key: math.Point(e.value.x, e.value.y)},
                    wled: widget.wled,
                  ))),
        ),
        if (_sent) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.tune),
            label: Text(S.of('openEffects')),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => EffectsScreen(wled: widget.wled!))),
          ),
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy),
          label: Text(S.of('copy')),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: map.toWledJson()));
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(S.of('copied'))));
            }
          },
        ),
        if (widget.onReport case final report?)
          OutlinedButton.icon(
            icon: const Icon(Icons.bug_report_outlined),
            label: Text(tr('Enviar informe del escaneo', 'Send scan report')),
            onPressed: () => report(context, r),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(S.of('again'))),
      ]),
    );
  }

  /// 3,4,5,9 -> "3-5, 9"
  static String _ranges(List<int> v) {
    final out = <String>[];
    var a = v.first, b = v.first;
    for (final x in v.skip(1)) {
      if (x == b + 1) {
        b = x;
      } else {
        out.add(a == b ? '$a' : '$a-$b');
        a = b = x;
      }
    }
    out.add(a == b ? '$a' : '$a-$b');
    return out.join(', ');
  }
}

class _MapPainter extends CustomPainter {
  final Map<int, LedPoint> pts;
  final int w, h;
  _MapPainter(this.pts, this.w, this.h);

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / w, sy = size.height / h;
    final n = pts.length;
    final glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    final dot = Paint();
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final keys = pts.keys.toList()..sort();
    for (var k = 0; k < keys.length; k++) {
      final p = pts[keys[k]]!;
      // Colour runs along the strip so the wiring order is visible.
      final c = HSVColor.fromAHSV(1, (k / n) * 300, 0.75, 1).toColor();
      final o = Offset(p.x * sx, p.y * sy);
      if (p.guessed) {
        canvas.drawCircle(o, 2.6, ring..color = c);
        continue;
      }
      canvas.drawCircle(o, 3.5, glow..color = c.withValues(alpha: 0.6));
      canvas.drawCircle(o, 1.6, dot..color = k == 0 ? fox : c);
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => old.pts != pts;
}
