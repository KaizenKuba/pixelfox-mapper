import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../capture/screen_grab.dart';
import '../studio/studio_common.dart';
import '../wled/sign_loader.dart';
import '../wled/wled_client.dart';

/// "Pantalla al letrero": a part of the PC screen (a video, a game, a
/// slideshow, a music visualizer) is shown live on the sign. The sign's
/// shape is laid over that part and each LED takes the colour under it.
/// Only while this screen is open and playing; the sign goes back to its
/// own show a few seconds after Stop.
class ScreenCaptureScreen extends StatefulWidget {
  final WledClient wled;
  const ScreenCaptureScreen({super.key, required this.wled});

  @override
  State<ScreenCaptureScreen> createState() => _ScreenCaptureScreenState();
}

class _ScreenCaptureScreenState extends State<ScreenCaptureScreen> {
  static const _defaultFps = 25.0;
  static const _maxSide = 320;

  final _grabber = ScreenGrabber.create();
  final _x = TextEditingController(), _y = TextEditingController();
  final _w = TextEditingController(), _h = TextEditingController();

  SignMap? _map;
  String? _error;
  bool _loading = true;
  bool _wholeScreen = true;
  double _fps = _defaultFps;
  double _bright = 1;
  Timer? _timer;
  bool _frameBusy = false;
  bool _starting = false;

  /// Bumped on every start/stop so a frame already on its way after Stop is dropped.
  int _gen = 0;
  Uint8List? _last;
  int _frames = 0;
  DateTime _since = DateTime.now();
  double _shownFps = 0;

  WledClient get _wled => widget.wled;
  bool get _running => _timer != null;

  @override
  void initState() {
    super.initState();
    final s = _grabber.screen;
    _x.text = '0';
    _y.text = '0';
    _w.text = '${s.width ~/ 2}';
    _h.text = '${s.height ~/ 2}';
    _load();
  }

  @override
  void dispose() {
    _gen++;
    _timer?.cancel();
    _wled.release();
    _grabber.dispose();
    for (final c in [_x, _y, _w, _h]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final map = await signFromBoard(_wled);
      if (!mounted) return;
      setState(() {
        _map = map;
        _loading = false;
        if (map == null) {
          _error = tr('El letrero no tiene mapa: escanéalo o envía el mapa del Planificador primero.',
              'The sign has no map: scan it or send the Planner map first.');
        }
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = tr('No se pudo leer el letrero: $e', 'Could not read the sign: $e');
      });
    }
  }

  ScreenRect? _rect() {
    if (_wholeScreen) return _grabber.screen;
    final r = ScreenRect(int.tryParse(_x.text) ?? -1, int.tryParse(_y.text) ?? -1, int.tryParse(_w.text) ?? 0,
        int.tryParse(_h.text) ?? 0);
    if (!r.isValid || r.x < 0 || r.y < 0) return null;
    return r;
  }

  Future<void> _start() async {
    final map = _map;
    final r = _rect();
    if (map == null || _starting || _running) return;
    if (r == null) {
      _snack(tr('Revisa X, Y, ancho y alto (números enteros, ancho y alto mayores que 0).',
          'Check X, Y, width and height (whole numbers, width and height above 0).'));
      return;
    }
    setState(() => _starting = true);
    try {
      await _wled.prepareLive();
    } on Exception catch (e) {
      _snack(tr('No se pudo preparar el letrero: $e', 'Could not prepare the sign: $e'));
      return;
    } finally {
      if (mounted) setState(() => _starting = false);
    }
    final (ow, oh) = shrunkSize(r, maxSide: _maxSide);
    final points = ledSamplePoints(map.leds, ow, oh);
    _frames = 0;
    _since = DateTime.now();
    if (!mounted || _running) return;
    final gen = ++_gen;
    setState(() {
      _timer = Timer.periodic(Duration(milliseconds: (1000 / _fps).round()), (_) => _frame(gen, r, ow, oh, points));
    });
  }

  Future<void> _frame(int gen, ScreenRect r, int ow, int oh, List<math.Point<int>?> points) async {
    if (_frameBusy || gen != _gen) return; // the last frame is still on its way, or stopped
    _frameBusy = true;
    try {
      final f = await _grabber.grab(r, ow, oh);
      if (gen != _gen) return;
      final rgb = sampleLeds(f.pixels, f.width, f.height, f.stride, points);
      if (_bright < 1) {
        for (var i = 0; i < rgb.length; i++) {
          rgb[i] = (rgb[i] * _bright).round();
        }
      }
      await _wled.stream(rgb);
      _last = rgb;
      _frames++;
      final secs = DateTime.now().difference(_since).inMilliseconds / 1000;
      if (secs >= 1 && mounted) {
        setState(() {
          _shownFps = _frames / secs;
          _frames = 0;
          _since = DateTime.now();
        });
      }
    } on Object catch (e) {
      if (gen != _gen) return;
      _stop();
      _snack(tr('Se detuvo la captura: $e', 'Capture stopped: $e'));
    } finally {
      _frameBusy = false;
    }
  }

  void _stop() {
    _gen++;
    _timer?.cancel();
    _wled.release();
    if (mounted) setState(() => _timer = null);
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Pantalla al letrero', 'Screen to sign'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
              : ListView(padding: const EdgeInsets.all(16), children: _body()),
    );
  }

  List<Widget> _body() {
    final s = _grabber.screen;
    return [
      Text(
          tr('Lo que se ve en esta parte de la pantalla aparece en vivo en el letrero: un video, una '
              'presentación, un juego o un visualizador de música. La forma del letrero se pone encima '
              'de esa parte sin estirarla.',
              'What is shown in this part of the screen appears live on the sign: a video, a slideshow, a game '
              'or a music visualizer. The sign shape is laid over that part without stretching it.')),
      const SizedBox(height: 12),
      SwitchListTile(
        title: Text(tr('Toda la pantalla (${s.width} × ${s.height})', 'Whole screen (${s.width} × ${s.height})')),
        value: _wholeScreen,
        onChanged: _running ? null : (v) => setState(() => _wholeScreen = v),
      ),
      if (!_wholeScreen)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 12, runSpacing: 8, children: [
            _num(_x, 'X'),
            _num(_y, 'Y'),
            _num(_w, tr('Ancho', 'Width')),
            _num(_h, tr('Alto', 'Height')),
          ]),
        ),
      ListTile(
        title: Text(tr('Cuadros por segundo: ${_fps.round()}', 'Frames per second: ${_fps.round()}')),
        subtitle: Slider(
            min: 5, max: 40, divisions: 7, value: _fps, onChanged: _running ? null : (v) => setState(() => _fps = v)),
      ),
      ListTile(
        title: Text(tr('Brillo: ${(_bright * 100).round()} %', 'Brightness: ${(_bright * 100).round()} %')),
        subtitle: Slider(min: 0.1, max: 1, value: _bright, onChanged: (v) => setState(() => _bright = v)),
      ),
      const SizedBox(height: 8),
      Row(children: [
        FilledButton.icon(
          icon: Icon(_running ? Icons.stop : Icons.play_arrow),
          label: Text(_running ? tr('Detener', 'Stop') : tr('Mostrar en el letrero', 'Show on the sign')),
          onPressed: _starting ? null : (_running ? _stop : _start),
        ),
        const SizedBox(width: 16),
        if (_running) Text(tr('${_shownFps.toStringAsFixed(0)} cuadros/s', '${_shownFps.toStringAsFixed(0)} fps')),
      ]),
      const SizedBox(height: 16),
      if (_map != null)
        Center(
          child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 260),
          child: AspectRatio(
            aspectRatio: _signAspect(_map!.leds),
            child: Container(
              color: Colors.black,
              padding: const EdgeInsets.all(8),
              child: CustomPaint(painter: _LedPreview(_map!.leds, _last)),
            ),
          ),
          ),
        ),
      const SizedBox(height: 8),
      Text(
          tr('Consejo: pon el video en una ventana y elige esa parte de la pantalla. Al detener, el letrero '
              'vuelve solo a su show en unos segundos.',
              'Tip: play the video in a window and pick that part of the screen. After Stop the sign goes back '
              'to its show by itself in a few seconds.'),
          style: Theme.of(context).textTheme.bodySmall),
    ];
  }

  Widget _num(TextEditingController c, String label) => SizedBox(
        width: 110,
        child: TextField(
          controller: c,
          enabled: !_running,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: label, isDense: true),
        ),
      );
}

/// Width / height of the sign, kept between 1:2 and 6:1 so the preview fits.
double _signAspect(List<math.Point<double>?> leds) {
  final pts = leds.whereType<math.Point<double>>();
  if (pts.isEmpty) return 2;
  final xs = pts.map((p) => p.x), ys = pts.map((p) => p.y);
  final w = xs.reduce(math.max) - xs.reduce(math.min), h = ys.reduce(math.max) - ys.reduce(math.min);
  if (h <= 0) return 6;
  return (w / h).clamp(0.5, 6.0);
}

/// The sign's LEDs with the colours last sent.
class _LedPreview extends CustomPainter {
  final List<math.Point<double>?> leds;
  final Uint8List? rgb;
  _LedPreview(this.leds, this.rgb);

  @override
  void paint(Canvas canvas, Size size) {
    final pts = ledSamplePoints(leds, size.width.round(), size.height.round());
    final p = Paint();
    for (var i = 0; i < pts.length; i++) {
      final q = pts[i];
      if (q == null) continue;
      final c = rgb;
      p.color = c == null || c.length < i * 3 + 3
          ? const Color(0xFF333333)
          : Color.fromARGB(255, c[i * 3], c[i * 3 + 1], c[i * 3 + 2]);
      canvas.drawCircle(Offset(q.x.toDouble(), q.y.toDouble()), 3, p);
    }
  }

  @override
  bool shouldRepaint(_LedPreview old) => !identical(old.rgb, rgb) || old.leds != leds;
}
