import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../capture/record_frame.dart';
import '../capture/screen_grab.dart';
import 'studio_common.dart';

/// "Grabar pantalla" (v0.33): records a part of the PC screen (a video, an
/// animation) for a few seconds at the sign's LED positions. The result is
/// a picture clip (rows = LEDs, columns = frames), so it loops on the
/// timeline and is stored on the ESP32 with the show, like any clip.
/// Returns the picture and how long it was recorded (ms), or null when
/// cancelled.
Future<(StudioImage, int)?> showScreenRecordDialog(BuildContext context, SignMap map) =>
    showDialog<(StudioImage, int)>(context: context, barrierDismissible: false, builder: (_) => _RecordDialog(map));

class _RecordDialog extends StatefulWidget {
  final SignMap map;
  const _RecordDialog(this.map);

  @override
  State<_RecordDialog> createState() => _RecordDialogState();
}

class _RecordDialogState extends State<_RecordDialog> {
  static const _countdownSeconds = 5;
  static const _maxSide = 320;
  static const _pauseCheck = Duration(milliseconds: 50);

  final _grabber = ScreenGrabber.create();
  final _x = TextEditingController(text: '0'), _y = TextEditingController(text: '0');
  final _w = TextEditingController(), _h = TextEditingController();
  final _name = TextEditingController(text: tr('Video grabado', 'Recorded video'));
  bool _whole = true;
  double _seconds = 10;

  /// Windows: the see-through frame the user moves over the video.
  RecordFrame? _frame;
  bool _frameFailed = false;
  bool _stop = false;
  bool _paused = false;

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
    _frame?.close();
    _grabber.dispose();
    for (final c in [_x, _y, _w, _h, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _frameTitle => tr(
    'Pixel Fox: pon este marco sobre tu video (muévelo y estíralo)',
    'Pixel Fox: put this frame over your video (move and stretch it)',
  );

  /// Shows the frame (again) over the middle of the screen.
  void _showFrame() {
    if (_frame?.isOpen ?? false) return;
    final s = _grabber.screen;
    final f = RecordFrame.open(
      ScreenRect(s.width ~/ 4, s.height ~/ 4, s.width ~/ 2, s.height ~/ 2),
      _frameTitle,
      onClosed: () {
        if (mounted) setState(() {});
      },
      onButton: _frameButton,
      labels: {
        FrameButton.record: tr('● Grabar', '● Record'),
        FrameButton.pause: tr('❚❚ Pausa', '❚❚ Pause'),
        FrameButton.save: tr('■ Guardar', '■ Save'),
      },
    );
    setState(() {
      _frame = f;
      _frameFailed = f == null;
    });
  }

  /// The buttons on the frame's bar: record at once (the video is already
  /// under the frame, so no countdown), pause / go on, stop and keep.
  void _frameButton(FrameButton b) {
    if (!mounted) return;
    switch (b) {
      case FrameButton.record:
        if (_progress == null) unawaited(_record(countdown: 0));
      case FrameButton.pause:
        if (_progress == null || _progress! < 0) return;
        setState(() => _paused = !_paused);
        _frame?.setButton(FrameButton.pause, _paused ? tr('▶ Seguir', '▶ Go on') : tr('❚❚ Pausa', '❚❚ Pause'));
        if (_paused) _frame?.title = tr('Pixel Fox: en pausa', 'Pixel Fox: paused');
      case FrameButton.save:
        if (_progress != null) setState(() => _stop = true);
    }
  }

  void _setWhole(bool v) {
    setState(() => _whole = v);
    if (v) {
      _frame?.close();
      setState(() => _frame = null);
    } else if (!_frameFailed) {
      _showFrame();
    }
  }

  bool get _usesFrame => !_whole && _frame != null;

  ScreenRect? _rect() {
    if (_whole) return _grabber.screen;
    if (_usesFrame) return _frame!.rect;
    final r = ScreenRect(
      int.tryParse(_x.text) ?? -1,
      int.tryParse(_y.text) ?? -1,
      int.tryParse(_w.text) ?? 0,
      int.tryParse(_h.text) ?? 0,
    );
    return r.isValid && r.x >= 0 && r.y >= 0 ? r : null;
  }

  Future<void> _record({int countdown = _countdownSeconds}) async {
    final r = _rect();
    if (r == null && _usesFrame) {
      setState(
        () => _error = tr(
          'El marco está cerrado. Pulsa «Mostrar el marco» y ponlo sobre tu video.',
          'The frame is closed. Press "Show the frame" and put it over your video.',
        ),
      );
      return;
    }
    if (r == null) {
      setState(
        () => _error = tr(
          'Revisa X, Y, ancho y alto (números enteros, ancho y alto mayores que 0).',
          'Check X, Y, width and height (whole numbers, width and height above 0).',
        ),
      );
      return;
    }
    // Busy at once, so a second click (frame or dialog) starts nothing.
    setState(() {
      _error = null;
      _stop = false;
      _paused = false;
      _progress = countdown > 0 ? -1 : 0;
    });
    for (var k = countdown; k > 0; k--) {
      if (_cancelled || !mounted) return;
      _frame?.title = tr('Pixel Fox: empieza en $k…', 'Pixel Fox: starting in $k…');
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
    final points = ledSamplePoints(widget.map.leds, ow, oh).whereType<math.Point<int>>().toList();
    final frames = <Uint8List>[];
    final clock = Stopwatch()..start();
    try {
      for (var k = 0; k < total; k++) {
        if (_cancelled || !mounted) return;
        // "Detener", or the frame closed with its X: keep what is recorded.
        if (_stop || (_usesFrame && !_frame!.isOpen)) break;
        if (_paused) {
          // Paused time is not part of the clip.
          clock.stop();
          while (_paused && !_stop && !_cancelled && mounted && (!_usesFrame || _frame!.isOpen)) {
            await Future<void>.delayed(_pauseCheck);
          }
          clock.start();
          if (_stop || _cancelled || !mounted || (_usesFrame && !_frame!.isOpen)) break;
        }
        final wait = (k * 1000 / fps).round() - clock.elapsedMilliseconds;
        // Always give the screen a moment (the grab itself blocks), so
        // the dialog and Cancel keep working.
        await Future<void>.delayed(Duration(milliseconds: math.max(1, wait)));
        final f = await _grabber.grab(r, ow, oh);
        frames.add(sampleLeds(f.pixels, f.width, f.height, f.stride, points));
        if (mounted && k % fps == 0) {
          setState(() => _progress = k / total);
          _frame?.title = tr('Pixel Fox: grabando… ${secs - k ~/ fps} s', 'Pixel Fox: recording… ${secs - k ~/ fps} s');
        }
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _progress = null;
          _error = tr('No se pudo grabar la pantalla: $e', 'Could not record the screen: $e');
        });
      }
      return;
    }
    if (!mounted || _cancelled) return;
    _frame?.close();
    if (frames.length < 2) {
      setState(() {
        _progress = null;
        _error = tr('La grabación fue demasiado corta.', 'The recording was too short.');
      });
      return;
    }
    final name = _name.text.trim().isEmpty ? tr('Video grabado', 'Recorded video') : _name.text.trim();
    final im = recordingImage('rec${DateTime.now().microsecondsSinceEpoch}', name, frames, points.length);
    // A slow PC grabs fewer frames a second: the clip lasts as long as the
    // recording really took, so it plays at the real speed.
    final stoppedEarly = frames.length < total;
    Navigator.pop(context, (
      im,
      stoppedEarly ? clock.elapsedMilliseconds : math.max(secs * 1000, clock.elapsedMilliseconds),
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
              decoration: InputDecoration(labelText: tr('Nombre', 'Name'), isDense: true),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Toda la pantalla', 'Whole screen')),
              value: _whole,
              onChanged: busy ? null : _setWhole,
            ),
            if (_usesFrame) ...[
              Text(
                tr(
                  'Mueve el marco por su barra de arriba y estíralo por los bordes hasta que tu video quede dentro. '
                      'Lo que se ve dentro del marco es lo que se graba. Puedes hacer clic en el video a través del marco.',
                  'Move the frame by its top bar and stretch it by the edges until your video is inside. '
                      'What you see inside the frame is what gets recorded. You can click the video through the frame.',
                ),
                style: t.bodySmall,
              ),
              if (!_frame!.isOpen)
                TextButton.icon(
                  icon: const Icon(Icons.crop_free, size: 18),
                  label: Text(tr('Mostrar el marco', 'Show the frame')),
                  onPressed: busy ? null : _showFrame,
                ),
            ],
            if (!_whole && !_usesFrame)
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
              Text(tr('Empieza en $_countdown…', 'Starting in $_countdown…'), style: t.titleMedium),
            if (busy && _progress! >= 0) ...[
              Text(tr('Grabando…', 'Recording…'), style: t.titleMedium),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: math.max(0.02, _progress!)),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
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
        if (busy && _progress! >= 0)
          OutlinedButton.icon(
            icon: const Icon(Icons.stop, size: 18),
            label: Text(tr('Detener y guardar', 'Stop and save')),
            onPressed: () => setState(() => _stop = true),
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
