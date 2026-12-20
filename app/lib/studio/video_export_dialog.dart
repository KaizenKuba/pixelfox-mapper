import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import 'studio_common.dart' show tr;

/// Frames per second: GIF delays are in 1/100 s, so 10 fps is exact and
/// keeps the file small; MP4 gets smoother motion.
const int gifFps = 10;
const int mp4Fps = 20;

/// Widest exported frame in pixels.
const int videoMaxWidth = 720;

enum VideoFormat { gif, mp4 }

/// What the user picked in the export dialog.
class VideoChoice {
  final int seconds;
  final VideoFormat format;
  const VideoChoice(this.seconds, this.format);
}

/// True when ffmpeg is installed (then MP4 is offered).
Future<bool> ffmpegAvailable() async {
  try {
    final r = await Process.run('ffmpeg', ['-version']);
    return r.exitCode == 0;
  } on ProcessException {
    return false;
  }
}

/// Exports the show as a video for the client or social media.
/// [frameAt] gives the LED colours at a time in ms (the studio player).
Future<void> exportShowVideo(
  BuildContext context, {
  required SignMap map,
  required Uint8List Function(int ms) frameAt,
  required int lengthMs,
  required String name,
}) async {
  final hasFfmpeg = await ffmpegAvailable();
  if (!context.mounted) return;
  final choice = await showDialog<VideoChoice>(
    context: context,
    builder: (_) => _VideoDialog(lengthMs: lengthMs, mp4: hasFfmpeg),
  );
  if (choice == null || !context.mounted) return;
  final ext = choice.format == VideoFormat.gif ? 'gif' : 'mp4';
  final loc = await getSaveLocation(
    suggestedName: '$name.$ext',
    acceptedTypeGroups: [XTypeGroup(label: ext.toUpperCase(), extensions: [ext])],
  );
  if (loc == null || !context.mounted) return;
  final path = loc.path.toLowerCase().endsWith('.$ext') ? loc.path : '${loc.path}.$ext';

  final fps = choice.format == VideoFormat.gif ? gifFps : mp4Fps;
  final count = choice.seconds * fps;
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (_) => AlertDialog(
      content: Row(children: [
        const CircularProgressIndicator(),
        const SizedBox(width: 20),
        Expanded(child: Text(tr('Creando el video ($count cuadros)… puede tardar un minuto.',
            'Making the video ($count frames)… this can take a minute.'))),
      ]),
    ),
  ));
  String message;
  try {
    final frames = <Uint8List>[];
    for (var i = 0; i < count; i++) {
      frames.add(frameAt((i * 1000 / fps).round()));
      // Let the progress dialog draw while the player renders.
      if (i % 15 == 0) await Future<void>.delayed(Duration.zero);
    }
    if (choice.format == VideoFormat.gif) {
      await File(path).writeAsBytes(await _gif(map, frames));
    } else {
      await _mp4(map, frames, path);
    }
    message = tr('Video guardado: $path', 'Video saved: $path');
  } on StateError {
    message = tr('El letrero no tiene posiciones de LED: escanéalo o usa el mapa del Planificador.',
        'The sign has no LED positions: scan it or use the planner map.');
  } catch (e) {
    final detail = '$e'.split('\n').first;
    message = tr('No se pudo crear el video ($detail).', 'Could not make the video ($detail).');
  } finally {
    navigator.pop();
  }
  messenger.showSnackBar(SnackBar(content: Text(message)));
}

/// Encodes in a background isolate. Kept top-level so the closure sends
/// only [map] and [frames] (no widgets) to the isolate.
Future<Uint8List> _gif(SignMap map, List<Uint8List> frames) =>
    Isolate.run(() => ShowVideo.of(map, maxWidth: videoMaxWidth).gif(frames, fps: gifFps));

/// PNG frames in a temp folder, joined by ffmpeg (H.264, plays everywhere).
Future<void> _mp4(SignMap map, List<Uint8List> frames, String path) async {
  final dir = await Directory.systemTemp.createTemp('pfvideo');
  final dirPath = dir.path;
  try {
    await Isolate.run(() {
      final v = ShowVideo.of(map, maxWidth: videoMaxWidth);
      for (var i = 0; i < frames.length; i++) {
        File('$dirPath/f${i.toString().padLeft(5, '0')}.png').writeAsBytesSync(v.png(frames[i]));
      }
    });
    final r = await Process.run('ffmpeg', [
      '-y', '-loglevel', 'error', '-framerate', '$mp4Fps', '-i', '$dirPath/f%05d.png',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', path,
    ]);
    if (r.exitCode != 0) throw Exception('ffmpeg: ${r.stderr}');
  } finally {
    await dir.delete(recursive: true);
  }
}

class _VideoDialog extends StatefulWidget {
  final int lengthMs;
  final bool mp4;
  const _VideoDialog({required this.lengthMs, required this.mp4});

  @override
  State<_VideoDialog> createState() => _VideoDialogState();
}

class _VideoDialogState extends State<_VideoDialog> {
  static const _lengths = [5, 10, 20, 30];
  late int _seconds;
  late VideoFormat _format;

  @override
  void initState() {
    super.initState();
    final show = (widget.lengthMs / 1000).ceil();
    _seconds = _lengths.firstWhere((s) => s >= show, orElse: () => _lengths.last);
    if (_seconds > 20) _seconds = 20;
    _format = widget.mp4 ? VideoFormat.mp4 : VideoFormat.gif;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Exportar video del show', 'Export show video')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Para mandarlo al cliente o subirlo a redes.', 'To send to the client or post on social media.')),
          const SizedBox(height: 16),
          Text(tr('Duración', 'Length')),
          SegmentedButton<int>(
            segments: [for (final s in _lengths) ButtonSegment(value: s, label: Text('$s s'))],
            selected: {_seconds},
            onSelectionChanged: (v) => setState(() => _seconds = v.first),
          ),
          const SizedBox(height: 16),
          Text(tr('Formato', 'Format')),
          SegmentedButton<VideoFormat>(
            segments: [
              const ButtonSegment(value: VideoFormat.gif, label: Text('GIF')),
              ButtonSegment(value: VideoFormat.mp4, label: const Text('MP4'), enabled: widget.mp4),
            ],
            selected: {_format},
            onSelectionChanged: (v) => setState(() => _format = v.first),
          ),
          const SizedBox(height: 8),
          Text(
            widget.mp4
                ? tr('MP4 es más liviano y se ve mejor.', 'MP4 is smaller and looks better.')
                : tr('Para MP4 instala ffmpeg (en Windows: winget install ffmpeg) y abre el Estudio otra vez.',
                    'For MP4 install ffmpeg (on Windows: winget install ffmpeg) and open the Studio again.'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancelar', 'Cancel'))),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(VideoChoice(_seconds, _format)),
            child: Text(tr('Exportar', 'Export')),
          ),
        ],
      );
}
