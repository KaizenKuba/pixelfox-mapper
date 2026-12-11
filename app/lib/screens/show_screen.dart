import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../wled/wled_client.dart';

/// Pixel Fox effects: drawn by the app on the real shape of the sign,
/// shown as a preview and (when a sign is connected) sent live over DDP.
class ShowScreen extends StatefulWidget {
  final int ledCount;
  final Map<int, math.Point<double>> points;
  final WledClient? wled;

  const ShowScreen({super.key, required this.ledCount, required this.points, this.wled});

  @override
  State<ShowScreen> createState() => _ShowScreenState();
}

class _ShowScreenState extends State<ShowScreen> with LangAware, SingleTickerProviderStateMixin {
  late final ShapeLayout _layout = ShapeLayout.fromPoints(widget.ledCount, widget.points);
  final List<ShapeEffect> _effects = pixelFoxEffects();
  late final Float32List _rgb = Float32List(widget.ledCount * 3);
  final ValueNotifier<int> _frame = ValueNotifier(0);
  late final Ticker _ticker;
  int _sel = 0;
  double _bri = 0.8, _speed = 1;
  bool _live = false;
  double _t = 0;
  Duration _last = Duration.zero;
  bool _sending = false;
  Duration _lastSent = Duration.zero;
  bool _ready = false;

  bool get _canLive => widget.wled != null && WledClient.canStream;

  @override
  void initState() {
    super.initState();
    _live = _canLive;
    _ticker = createTicker(_tick)..start();
    _prepare();
  }

  /// Live pixels must not go through the board's ledmap (see
  /// WledClient.prepareLive), else nothing shows on the sign.
  Future<void> _prepare() async {
    if (!_canLive) return;
    try {
      await widget.wled!.prepareLive();
    } catch (_) {
      // Old firmware or no answer: still try to stream.
    }
    _ready = true;
  }

  void _tick(Duration now) {
    final dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    _t += dt.clamp(0, 0.1) * _speed;
    _rgb.fillRange(0, _rgb.length, 0);
    _effects[_sel].render(_layout, _t, _rgb);
    _frame.value++;
    // ~30 frames per second is smooth and easy on the ESP32.
    if (_live && _ready && !_sending && now - _lastSent >= const Duration(milliseconds: 33)) {
      _lastSent = now;
      _sending = true;
      widget.wled!
          .stream(toRgbBytes(_rgb, brightness: _bri))
          .catchError((_) {})
          .whenComplete(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final aspect = math.max(0.2, _layout.aspect);
    return Scaffold(
      appBar: AppBar(title: Text(S.of('pfEffects'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        AspectRatio(
          aspectRatio: 1 / aspect,
          child: Container(
            decoration: BoxDecoration(color: const Color(0xFF050404), borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.all(10),
            child: RepaintBoundary(
              child: CustomPaint(painter: _LivePainter(_layout, _rgb, _frame, _bri)),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text('${widget.points.length} LEDs · ${_layout.shapeCount} ${S.of('parts')}', style: t.bodySmall),
        if (_canLive)
          SwitchListTile(
            value: _live,
            onChanged: (v) {
              setState(() => _live = v);
              if (!v) widget.wled!.release();
            },
            title: Text(S.of('live')),
            subtitle: Text(S.of('liveHint')),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(S.of('previewOnly'), style: t.bodySmall),
          ),
        const SizedBox(height: 8),
        for (var i = 0; i < _effects.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            color: i == _sel ? Theme.of(context).colorScheme.primaryContainer : null,
            child: ListTile(
              leading: Icon(_icon(_effects[i].id)),
              title: Text(S.of('fx_${_effects[i].id}')),
              subtitle: Text(S.of('fx_${_effects[i].id}_d')),
              onTap: () => setState(() {
                _sel = i;
                _t = 0;
              }),
            ),
          ),
        const SizedBox(height: 8),
        _slider(S.of('brightness'), _bri, 0.05, 1, (v) => _bri = v),
        _slider(S.of('speed'), _speed, 0.2, 3, (v) => _speed = v),
      ]),
    );
  }

  static IconData _icon(String id) => switch (id) {
        'show' => Icons.auto_awesome,
        'sweep' => Icons.swipe_right_alt,
        'fire' => Icons.local_fire_department,
        'chase' => Icons.pets,
        _ => Icons.waves,
      };

  Widget _slider(String label, double v, double min, double max, void Function(double) set) {
    return Row(children: [
      SizedBox(width: 96, child: Text(label)),
      Expanded(child: Slider(value: v, min: min, max: max, onChanged: (x) => setState(() => set(x)))),
    ]);
  }

  @override
  void dispose() {
    _ticker.dispose();
    widget.wled?.release();
    super.dispose();
  }
}

class _LivePainter extends CustomPainter {
  final ShapeLayout layout;
  final Float32List rgb;
  final double bri;
  _LivePainter(this.layout, this.rgb, ValueNotifier<int> frame, this.bri) : super(repaint: frame);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final r = math.max(1.5, s / 130);
    final glow = Paint()..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 1.6);
    final dot = Paint();
    for (var i = 0; i < layout.ledCount; i++) {
      final p = layout.pos[i];
      if (p == null) continue;
      final c = Color.fromARGB(
        255,
        (math.min(1.0, rgb[i * 3] * bri * 1.1) * 255).round(),
        (math.min(1.0, rgb[i * 3 + 1] * bri * 1.1) * 255).round(),
        (math.min(1.0, rgb[i * 3 + 2] * bri * 1.1) * 255).round(),
      );
      final o = Offset(p.x * s, p.y * s);
      canvas.drawCircle(o, r * 2.2, glow..color = c.withValues(alpha: 0.55));
      canvas.drawCircle(o, r, dot..color = c);
    }
  }

  @override
  bool shouldRepaint(_LivePainter old) => true;
}

/// Helper: open the show from LED grid positions (a WLED ledmap).
Map<int, math.Point<double>> pointsFromMap(LedMap m) => {
      for (final e in m.positions().entries) e.key: math.Point(e.value.x.toDouble(), e.value.y.toDouble())
    };

/// Waits for the board after a reboot, then reads its ledmap.
Future<LedMap?> loadBoardMap(WledClient w) async {
  for (var i = 0; i < 6; i++) {
    try {
      final j = await w.ledmap();
      return j == null ? null : LedMap.fromWledJson(j);
    } catch (_) {
      await Future<void>.delayed(const Duration(seconds: 3));
    }
  }
  return null;
}
