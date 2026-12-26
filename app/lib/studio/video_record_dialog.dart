import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import 'studio_common.dart';

/// "Abrir video" (v0.37): a video file from the PC (downloaded from the
/// internet, made in a design program) becomes a picture clip on the sign,
/// like "Grabar pantalla" but without playing it on the screen: choose the
/// part (start and length), see it on the sign's LEDs, and save. ffmpeg,
/// shipped next to the program on Windows, decodes the video.
/// Returns the picture and its length (ms), or null when cancelled.
/// [file] skips the file picker (development screenshots).
Future<(StudioImage, int)?> showVideoRecordDialog(BuildContext context, SignMap map, {String? file}) async {
  final picked = file == null
      ? await openFile(
          acceptedTypeGroups: [
            const XTypeGroup(label: 'Video (MP4, MOV, AVI, MKV, WEBM, GIF)', extensions: _videoExtensions),
          ],
        )
      : null;
  final path = file ?? picked?.path;
  if (path == null || !context.mounted) return null;
  return showDialog<(StudioImage, int)>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _VideoDialog(map, path),
  );
}

const _videoExtensions = ['mp4', 'mov', 'avi', 'mkv', 'webm', 'gif', 'm4v', 'wmv'];

/// ffmpeg: next to pixelfox_mapper.exe on Windows (the release zip has it in
/// the "ffmpeg" folder), else the one on the PATH.
String ffmpegPath() {
  if (!Platform.isWindows) return 'ffmpeg';
  final dir = File(Platform.resolvedExecutable).parent.path;
  final sep = Platform.pathSeparator;
  return '$dir${sep}ffmpeg${sep}ffmpeg.exe';
}

class _VideoDialog extends StatefulWidget {
  final SignMap map;
  final String file;
  const _VideoDialog(this.map, this.file);

  @override
  State<_VideoDialog> createState() => _VideoDialogState();
}

class _VideoDialogState extends State<_VideoDialog> {
  late final _name = TextEditingController(text: _baseName(widget.file));
  late final (int, int) _size = videoFrameSize(widget.map.leds);
  late final List<math.Point<int>> _points = ledSamplePoints(
    widget.map.leds,
    _size.$1,
    _size.$2,
  ).whereType<math.Point<int>>().toList();
  late final List<math.Point<double>> _found = widget.map.leds.whereType<math.Point<double>>().toList();

  Duration? _length;
  Uint8List? _thumb;
  double _start = 0, _seconds = 8;
  VideoFit _fit = VideoFit.cover;
  bool _loading = true, _busy = false;
  String? _error;

  /// LED colours of the last decoded part (one entry per frame, RGB per
  /// found LED), shown as a moving preview on the sign's dots.
  List<Uint8List> _frames = const [];
  int _fps = 20, _shown = 0;
  Timer? _play;

  @override
  void initState() {
    super.initState();
    unawaited(_probe());
  }

  @override
  void dispose() {
    _play?.cancel();
    _name.dispose();
    super.dispose();
  }

  static String _baseName(String path) {
    final n = path.split(RegExp(r'[\\/]')).last;
    final dot = n.lastIndexOf('.');
    return dot > 0 ? n.substring(0, dot) : n;
  }

  double get _maxStart => math.max(0, (_length?.inMilliseconds ?? 0) / 1000 - 1);
  double get _maxSeconds {
    final left = (_length?.inMilliseconds ?? 0) / 1000 - _start;
    return math.max(1, math.min(recordMaxSeconds.toDouble(), left));
  }

  String _missingFfmpeg() => tr(
    'Falta el programa de video (ffmpeg) junto a Pixel Fox. Descomprime de nuevo el zip completo de la versión.',
    'The video program (ffmpeg) is missing next to Pixel Fox. Unzip the whole release zip again.',
  );

  Future<void> _probe() async {
    try {
      final r = await Process.run(ffmpegPath(), ['-hide_banner', '-i', widget.file]);
      final d = parseFfmpegDuration('${r.stderr}');
      if (!mounted) return;
      if (d == null || d.inMilliseconds < 300) {
        setState(() {
          _loading = false;
          _error = tr(
            'Este archivo no parece un video que se pueda abrir.',
            'This file does not look like a video that can be opened.',
          );
        });
        return;
      }
      setState(() {
        _length = d;
        _seconds = math.min(_seconds, d.inMilliseconds / 1000).clamp(1, recordMaxSeconds).toDouble();
        _loading = false;
      });
      await _preview();
    } on ProcessException {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _missingFfmpeg();
        });
      }
    }
  }

  /// Decodes the chosen part and plays it on the dots; returns false on error.
  Future<bool> _preview() async {
    _play?.cancel();
    setState(() {
      _busy = true;
      _error = null;
    });
    final secs = _seconds;
    final fps = recordFps(secs.ceil());
    final (w, h) = _size;
    try {
      final thumb = Process.run(ffmpegPath(), videoThumbArgs(widget.file, _start), stdoutEncoding: null);
      final run = await Process.run(
        ffmpegPath(),
        videoDecodeArgs(widget.file, _start, secs, w, h, fps, fit: _fit),
        stdoutEncoding: null,
        stderrEncoding: utf8,
      );
      final th = await thumb;
      if (!mounted) return false;
      if (run.exitCode != 0) {
        setState(() {
          _busy = false;
          _frames = const []; // never save the part chosen before
          _error = tr('No se pudo leer el video: ${run.stderr}', 'Could not read the video: ${run.stderr}');
        });
        return false;
      }
      final raw = splitRawFrames(Uint8List.fromList(run.stdout as List<int>), w, h);
      final frames = [for (final f in raw.take(recordMaxFrames)) sampleLeds(f, w, h, w * 4, _points, bgra: false)];
      setState(() {
        _busy = false;
        _frames = frames;
        _fps = fps;
        _shown = 0;
        if (th.exitCode == 0) _thumb = Uint8List.fromList(th.stdout as List<int>);
        if (frames.isEmpty) {
          _error = tr('En esta parte del video no hay imágenes.', 'This part of the video has no pictures.');
        }
      });
      if (frames.isNotEmpty) {
        _play = Timer.periodic(Duration(milliseconds: (1000 / fps).round()), (_) {
          if (mounted) setState(() => _shown = (_shown + 1) % _frames.length);
        });
      }
      return frames.isNotEmpty;
    } on ProcessException {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _missingFfmpeg();
        });
      }
      return false;
    }
  }

  Future<void> _save() async {
    if (_frames.isEmpty && !await _preview()) return;
    if (!mounted || _frames.isEmpty) return;
    final name = _name.text.trim().isEmpty ? _baseName(widget.file) : _name.text.trim();
    final im = recordingImage('vid${DateTime.now().microsecondsSinceEpoch}', name, _frames, _points.length);
    final ms = (_frames.length * 1000 / _fps).round();
    Navigator.pop(context, (im, ms));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final len = _length;
    return AlertDialog(
      title: Text(tr('Abrir video', 'Open a video')),
      content: SizedBox(
        width: 560,
        child: _loading
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(
                        'Elige la parte del video que quieres en el letrero. Se ve abajo en los LEDs de tu letrero. '
                            'Al guardar queda en Mis imágenes y en la línea de tiempo, y funciona sin el PC.',
                        'Choose the part of the video you want on the sign. You see it below on your sign\'s LEDs. '
                            'When saved it goes into My pictures and onto the timeline, and works without the PC.',
                      ),
                      style: t.bodyMedium,
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 170,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _box(
                              cs,
                              tr('Video', 'Video'),
                              _thumb == null ? null : Image.memory(_thumb!, fit: BoxFit.contain, gaplessPlayback: true),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _box(
                              cs,
                              tr('En tu letrero', 'On your sign'),
                              _frames.isEmpty
                                  ? null
                                  : CustomPaint(painter: _DotsPainter(_found, _frames[_shown % _frames.length])),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (len != null) ...[
                      const SizedBox(height: 8),
                      Text('${tr('Empieza en', 'Starts at')}: ${_fmt(_start)} / ${_fmt(len.inMilliseconds / 1000)}'),
                      Slider(
                        value: _start.clamp(0, _maxStart),
                        max: math.max(_maxStart, 0.01),
                        onChanged: _busy || _maxStart <= 0 ? null : (v) => setState(() => _start = v),
                        onChangeEnd: (_) => _preview(),
                      ),
                      Text('${tr('Duración', 'Length')}: ${_seconds.toStringAsFixed(1)} s'),
                      Slider(
                        value: _seconds.clamp(1, _maxSeconds),
                        min: 1,
                        max: math.max(_maxSeconds, 1.01),
                        onChanged: _busy ? null : (v) => setState(() => _seconds = v),
                        onChangeEnd: (_) => _preview(),
                      ),
                      SegmentedButton<VideoFit>(
                        segments: [
                          ButtonSegment(value: VideoFit.cover, label: Text(tr('Llenar el letrero', 'Fill the sign'))),
                          ButtonSegment(value: VideoFit.contain, label: Text(tr('Video entero', 'Whole video'))),
                        ],
                        selected: {_fit},
                        onSelectionChanged: _busy
                            ? null
                            : (s) {
                                setState(() => _fit = s.first);
                                _preview();
                              },
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _name,
                        decoration: InputDecoration(labelText: tr('Nombre', 'Name'), isDense: true),
                      ),
                    ],
                    if (_busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_error!, style: TextStyle(color: cs.error)),
                      ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar', 'Cancel'))),
        FilledButton.icon(
          icon: const Icon(Icons.save_alt, size: 18),
          label: Text(tr('Guardar en Mis imágenes', 'Save to My pictures')),
          onPressed: _busy || len == null ? null : _save,
        ),
      ],
    );
  }

  static String _fmt(double s) {
    final m = s ~/ 60;
    final r = s - m * 60;
    return '$m:${r.toStringAsFixed(1).padLeft(4, '0')}';
  }

  Widget _box(ColorScheme cs, String label, Widget? child) => Container(
    decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(8)),
    clipBehavior: Clip.antiAlias,
    child: Stack(
      children: [
        Positioned.fill(child: child ?? const SizedBox()),
        Positioned(
          left: 6,
          top: 4,
          child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ),
      ],
    ),
  );
}

/// The sign's LEDs as dots in the colours of one frame.
class _DotsPainter extends CustomPainter {
  final List<math.Point<double>> leds;
  final Uint8List rgb;
  _DotsPainter(this.leds, this.rgb);

  @override
  void paint(Canvas canvas, Size size) {
    if (leds.isEmpty) return;
    var minX = leds.first.x, maxX = minX, minY = leds.first.y, maxY = minY;
    for (final p in leds) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
    const pad = 14.0;
    final w = math.max(maxX - minX, 1e-6), h = math.max(maxY - minY, 1e-6);
    final s = math.min((size.width - 2 * pad) / w, (size.height - 2 * pad) / h);
    final ox = (size.width - w * s) / 2, oy = (size.height - h * s) / 2;
    final r = math.max(1.5, math.min(4.0, s * math.min(w, h) / 60));
    final paint = Paint();
    for (var i = 0; i < leds.length; i++) {
      final o = i * 3;
      if (o + 2 >= rgb.length) break;
      paint.color = Color.fromARGB(255, rgb[o], rgb[o + 1], rgb[o + 2]);
      canvas.drawCircle(Offset(ox + (leds[i].x - minX) * s, oy + (leds[i].y - minY) * s), r, paint);
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.rgb != rgb;
}
