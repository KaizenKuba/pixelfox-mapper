import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../capture/screen_grab.dart';
import 'studio_common.dart';

/// "Grabar pantalla" (v0.33): records a part of the PC screen (a video, an
/// animation) for a few seconds at the sign's LED positions. The result is
/// a picture clip (rows = LEDs, columns = frames), so it loops on the
/// timeline and is stored on the ESP32 with the show, like any clip.
/// Returns the picture and how long it was recorded (ms), or null when
/// cancelled.
Future<(StudioImage, int)?> showScreenRecordDialog(
  BuildContext context,
  SignMap map,
) => showDialog<(StudioImage, int)>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _RecordDialog(map),
);

class _RecordDialog extends StatefulWidget {
  final SignMap map;
  const _RecordDialog(this.map);

  @override
  State<_RecordDialog> createState() => _RecordDialogState();
}

class _RecordDialogState extends State<_RecordDialog> {
  static const _countdownSeconds = 5;
  static const _maxSide = 320;

  final _grabber = ScreenGrabber.create();
  final _x = TextEditingController(text: '0'),
      _y = TextEditingController(text: '0');
  final _w = TextEditingController(), _h = TextEditingController();
  final _name = TextEditingController(
    text: tr('Video grabado', 'Recorded video'),
  );
  bool _whole = true;
  double _seconds = 10;

  /// null = not recording; negative = countdown; 0..1 = recording.
  double? _progress;
  int _countdown = 0;
  bool _cancelled = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = _grabber.screen;
    _w.text = '${s.width ~/ 2}';
    _h.text = '${s.height ~/ 2}';
  }

  @override
  void dispose() {
    _cancelled = true;
    _grabber.dispose();
    for (final c in [_x, _y, _w, _h, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  ScreenRect? _rect() {
    if (_whole) return _grabber.screen;
    final r = ScreenRect(
      int.tryParse(_x.text) ?? -1,
      int.tryParse(_y.text) ?? -1,
      int.tryParse(_w.text) ?? 0,
      int.tryParse(_h.text) ?? 0,
    );
    return r.isValid && r.x >= 0 && r.y >= 0 ? r : null;
  }

  Future<void> _record() async {
    final r = _rect();
    if (r == null) {
      setState(
        () => _error = tr(
          'Revisa X, Y, ancho y alto (números enteros, ancho y alto mayores que 0).',
          'Check X, Y, width and height (whole numbers, width and height above 0).',
        ),
      );
      return;
    }
    setState(() => _error = null);
    for (var k = _countdownSeconds; k > 0; k--) {
      if (_cancelled || !mounted) return;
      setState(() {
        _countdown = k;
        _progress = -1;
      });
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    final secs = _seconds.round();
    final fps = recordFps(secs);
    final total = secs * fps;
    final (ow, oh) = shrunkSize(r, maxSide: _maxSide);
    // Only LEDs with a position: the board lays the picture's rows over
    // the LEDs on the map, in strip order.
    final points = ledSamplePoints(
      widget.map.leds,
      ow,
      oh,
    ).whereType<math.Point<int>>().toList();
    final frames = <Uint8List>[];
    final clock = Stopwatch()..start();
    try {
      for (var k = 0; k < total; k++) {
        if (_cancelled || !mounted) return;
        final wait = (k * 1000 / fps).round() - clock.elapsedMilliseconds;
        // Always give the screen a moment (the grab itself blocks), so
        // the dialog and Cancel keep working.
        await Future<void>.delayed(Duration(milliseconds: math.max(1, wait)));
        final f = await _grabber.grab(r, ow, oh);
        frames.add(sampleLeds(f.pixels, f.width, f.height, f.stride, points));
        if (mounted && k % fps == 0) setState(() => _progress = k / total);
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _progress = null;
          _error = tr(
            'No se pudo grabar la pantalla: $e',
            'Could not record the screen: $e',
          );
        });
      }
      return;
    }
    if (!mounted || _cancelled) return;
    final name = _name.text.trim().isEmpty
        ? tr('Video grabado', 'Recorded video')
        : _name.text.trim();
    final im = recordingImage(
      'rec${DateTime.now().microsecondsSinceEpoch}',
      name,
      frames,
      points.length,
    );
    // A slow PC grabs fewer frames a second: the clip lasts as long as the
    // recording really took, so it plays at the real speed.
    Navigator.pop(context, (
      im,
      math.max(secs * 1000, clock.elapsedMilliseconds),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final busy = _progress != null;
    final secs = _seconds.round();
    Widget num(String label, TextEditingController c) => Expanded(
      child: TextField(
        controller: c,
        enabled: !busy,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: label, isDense: true),
      ),
    );
    return AlertDialog(
      title: Text(tr('Grabar pantalla', 'Record the screen')),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Pon en la pantalla lo que quieres en el letrero (un video, una animación) y graba unos segundos. '
                    'Queda como un clip en Mis imágenes: se repite, va en el show y se guarda en el letrero, '
                    'así funciona sin el PC. Después de «Grabar» tienes 5 segundos para poner tu video delante.',
                'Put on the screen what you want on the sign (a video, an animation) and record a few seconds. '
                    'It becomes a clip in My pictures: it loops, goes in the show and is stored on the sign, '
                    'so it works without the PC. After "Record" you have 5 seconds to bring your video to the front.',
              ),
              style: t.bodyMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              enabled: !busy,
              decoration: InputDecoration(
                labelText: tr('Nombre', 'Name'),
                isDense: true,
              ),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Toda la pantalla', 'Whole screen')),
              value: _whole,
              onChanged: busy ? null : (v) => setState(() => _whole = v),
            ),
            if (!_whole)
              Row(
                children: [
                  num('X', _x),
                  const SizedBox(width: 8),
                  num('Y', _y),
                  const SizedBox(width: 8),
                  num(tr('Ancho', 'Width'), _w),
                  const SizedBox(width: 8),
                  num(tr('Alto', 'Height'), _h),
                ],
              ),
            const SizedBox(height: 8),
            Text(
              '${tr('Duración', 'Length')}: $secs s · ${recordFps(secs)} ${tr('cuadros por segundo', 'frames a second')}',
            ),
            Slider(
              value: _seconds,
              min: 2,
              max: recordMaxSeconds.toDouble(),
              divisions: recordMaxSeconds - 2,
              onChanged: busy ? null : (v) => setState(() => _seconds = v),
            ),
            if (busy && _progress! < 0)
              Text(
                tr('Empieza en $_countdown…', 'Starting in $_countdown…'),
                style: t.titleMedium,
              ),
            if (busy && _progress! >= 0) ...[
              Text(tr('Grabando…', 'Recording…'), style: t.titleMedium),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: math.max(0.02, _progress!)),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            _cancelled = true;
            Navigator.pop(context);
          },
          child: Text(tr('Cancelar', 'Cancel')),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.fiber_manual_record, size: 18),
          label: Text(tr('Grabar', 'Record')),
          onPressed: busy ? null : _record,
        ),
      ],
    );
  }
}
