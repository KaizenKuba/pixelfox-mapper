import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../studio/studio_common.dart';
import '../wled/sign_loader.dart';
import '../wled/wled_client.dart';

/// Paint the sign LED by LED with a finger: the sign shows every stroke
/// live, and "Save on the sign" stores the picture so the ESP32 shows it on
/// its own (as a Studio show with one painting).
class PaintScreen extends StatefulWidget {
  final WledClient wled;
  const PaintScreen({super.key, required this.wled});

  @override
  State<PaintScreen> createState() => _PaintScreenState();
}

/// [move] = pan and pinch-zoom the drawing without painting.
enum _Tool { brush, eraser, move }

class _PaintScreenState extends State<PaintScreen> {
  SignMap? _map;
  ui.Image? _photo;
  String? _error;
  bool _busy = true;
  bool _liveReady = false;

  /// ARGB per LED in strip order, alpha 0 = not painted.
  List<int> _paint = [];
  final List<List<int>> _undo = [];
  _Tool _tool = _Tool.brush;
  int _color = 0xFFFF2020;
  double _size = 18;
  int _lastSend = 0;
  bool _sendQueued = false;

  /// Zoom of the drawing (pinch with the hand tool).
  final _zoom = TransformationController();

  WledClient get _w => widget.wled;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _zoom.dispose();
    _w.release();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final map = await signFromBoard(_w);
      if (map == null) {
        setState(() {
          _error = tr('El letrero no tiene mapa: escanéalo primero.', 'The sign has no map: scan it first.');
          _busy = false;
        });
        return;
      }
      ui.Image? photo;
      if (map.photo != null && map.photoLeds != null) {
        try {
          final codec = await ui.instantiateImageCodec(map.photo!);
          photo = (await codec.getNextFrame()).image;
        } catch (_) {}
      }
      // A painting saved before on this sign comes back to be changed.
      List<int>? old;
      try {
        final bytes = await _w.file(paintFile);
        if (bytes != null) old = StudioClip.decodePaint(String.fromCharCodes(bytes));
      } catch (_) {}
      await _w.prepareLive();
      setState(() {
        _map = map;
        _photo = photo;
        _paint = List<int>.filled(map.length, 0);
        if (old != null) {
          for (var i = 0; i < old.length && i < _paint.length; i++) {
            _paint[i] = old[i];
          }
        }
        _liveReady = true;
        _busy = false;
      });
      _sendLive();
    } catch (e) {
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  /// Copy of the painting kept on the board, so it can be opened again.
  static const paintFile = '/pfpaint.txt';

  // ------------------------------------------------------------ live view

  Uint8List _ledBytes() {
    final n = _paint.length;
    final rgb = Uint8List(n * 3);
    int g(int v) => (math.pow(v / 255, 2.2) * 255 + 0.5).floor();
    for (var i = 0; i < n; i++) {
      final v = _paint[i];
      final a = ((v >> 24) & 255) / 255;
      if (a == 0) continue;
      rgb[i * 3] = g((((v >> 16) & 255) * a).round());
      rgb[i * 3 + 1] = g((((v >> 8) & 255) * a).round());
      rgb[i * 3 + 2] = g(((v & 255) * a).round());
    }
    return rgb;
  }

  /// At most ~30 frames a second while the finger moves, then keep the
  /// last frame on the sign.
  void _sendLive() {
    if (!_liveReady) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastSend < 33) {
      if (!_sendQueued) {
        _sendQueued = true;
        Future<void>.delayed(const Duration(milliseconds: 40), () {
          _sendQueued = false;
          if (mounted) _sendLive();
        });
      }
      return;
    }
    _lastSend = now;
    _w.show(_ledBytes()).catchError((Object _) {});
  }

  // ------------------------------------------------------------ painting

  int get _value => _tool == _Tool.eraser ? 0 : (0xFF000000 | (_color & 0xFFFFFF));

  void _strokeStart() {
    _undo.add(List<int>.of(_paint));
    if (_undo.length > 40) _undo.removeAt(0);
  }

  void _paintAt(Offset at, Size size) {
    final map = _map;
    if (map == null) return;
    final v = _View.of(map, _photo, size);
    if (v == null) return;
    // Zoomed in, the brush gets finer so single LEDs can be painted.
    final scale = _zoom.value.getMaxScaleOnAxis();
    final r = math.max(_size / scale, v.r * (scale > 1.5 ? 1.0 : 1.3));
    var changed = false;
    for (var i = 0; i < v.pts.length && i < _paint.length; i++) {
      if (v.pts[i] == null) continue;
      if ((v.at(i) - at).distance <= r && _paint[i] != _value) {
        _paint[i] = _value;
        changed = true;
      }
    }
    if (changed) {
      setState(() {});
      _sendLive();
    }
  }

  /// Logo = LEDs before the text, text = from "first LED of the text".
  void _fill({int? from, int? to}) {
    final map = _map;
    if (map == null) return;
    _strokeStart();
    final a = from ?? 0, b = to ?? _paint.length;
    for (var i = a; i < b && i < _paint.length; i++) {
      if (map.leds[i] != null) _paint[i] = _value;
    }
    setState(() {});
    _sendLive();
  }

  void _undoStep() {
    if (_undo.isEmpty) return;
    setState(() => _paint = _undo.removeLast());
    _sendLive();
  }

  Future<void> _save() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Guardar en el letrero', 'Save on the sign')),
        content: Text(tr(
            'El letrero mostrará esta pintura solo, también después de un corte de luz. '
                'Reemplaza el show del Estudio que tenga guardado (el archivo del PC no cambia).',
            'The sign will show this painting on its own, also after a power cut. '
                'It replaces the Studio show stored on it (the file on the PC does not change).')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancelar', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Guardar', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final p = StudioProject(name: 'Pintura', tracks: [StudioTrack('Todo el letrero', Zone.all)], clips: [
        StudioClip(id: 'paint', track: 0, startMs: 0, durMs: 10000, kind: ClipKind.paint, paint: _paint),
      ]);
      // Every LED of the sign counts as "whole sign" for the player.
      final bin = p.encode(zoneLeds: [_paint.length, _paint.length, _paint.length]);
      var fx = ((await _w.pixelFoxConfig())['studioFx'] as num?)?.toInt() ?? 255;
      if (fx == 255) {
        final list = await _w.effects();
        final st = list.where((e) => e.name == 'PF Studio show');
        if (st.isEmpty) {
          throw Exception(tr('el ESP32 necesita el firmware 0.10', 'the ESP32 needs firmware 0.10'));
        }
        fx = st.first.id;
      }
      await _w.uploadFile(Uint8List.fromList(StudioClip.encodePaint(_paint).codeUnits), paintFile);
      await _w.sendStudio(bin, fx);
      _liveReady = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('¡Guardado! El letrero muestra la pintura solo.',
                'Saved! The sign shows the painting on its own.'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ UI

  /// Zooms by [factor] keeping the drawing point under [focal] in place
  /// (1x to 8x, never off the drawing).
  void _zoomAt(Offset focal, double factor, Size size) {
    final m = _zoom.value;
    final s = m.getMaxScaleOnAxis();
    final t = m.getTranslation();
    final ns = (s * factor).clamp(1.0, 8.0);
    final px = (focal.dx - t.x) / s, py = (focal.dy - t.y) / s;
    final tx = (focal.dx - px * ns).clamp(size.width * (1 - ns), 0.0);
    final ty = (focal.dy - py * ns).clamp(size.height * (1 - ns), 0.0);
    setState(() => _zoom.value = Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(ns, ns, 1, 1));
  }

  /// Moves the zoomed view (scroll bars).
  void _panTo({double? x, double? y}) {
    final m = _zoom.value;
    final s = m.getMaxScaleOnAxis();
    final t = m.getTranslation();
    setState(() => _zoom.value = Matrix4.identity()
      ..translateByDouble(x ?? t.x, y ?? t.y, 0, 1)
      ..scaleByDouble(s, s, 1, 1));
  }

  Widget _zoomButton(IconData icon, String tip, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: IconButton.filledTonal(tooltip: tip, icon: Icon(icon), onPressed: onTap),
      );

  @override
  Widget build(BuildContext context) {
    final map = _map;
    final textFrom = map?.textFrom ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Pintar el letrero', 'Paint the sign')),
        actions: [
          IconButton(
              tooltip: tr('Deshacer', 'Undo'),
              icon: const Icon(Icons.undo),
              onPressed: _undo.isEmpty ? null : _undoStep),
          IconButton(
              tooltip: tr('Guardar en el letrero', 'Save on the sign'),
              icon: const Icon(Icons.save_alt),
              onPressed: _busy || map == null ? null : _save),
        ],
      ),
      body: Column(children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!)),
        Expanded(
          child: map == null
              ? const SizedBox()
              : Container(
                  color: const Color(0xFF0B0908),
                  child: LayoutBuilder(builder: (context, box) {
                    final size = Size(box.maxWidth, box.maxHeight);
                    final moving = _tool == _Tool.move;
                    // Positions inside the viewer stay in drawing
                    // coordinates, so painting works at any zoom.
                    final scale = _zoom.value.getMaxScaleOnAxis();
                    final tr0 = _zoom.value.getTranslation();
                    final viewer = InteractiveViewer(
                      transformationController: _zoom,
                      minScale: 1,
                      maxScale: 8,
                      panEnabled: moving,
                      scaleEnabled: moving,
                      onInteractionEnd: (_) => setState(() {}),
                      child: GestureDetector(
                        onPanStart: moving
                            ? null
                            : (d) {
                                _strokeStart();
                                _paintAt(d.localPosition, size);
                              },
                        onPanUpdate: moving ? null : (d) => _paintAt(d.localPosition, size),
                        onTapDown: moving
                            ? null
                            : (d) {
                                _strokeStart();
                                _paintAt(d.localPosition, size);
                              },
                        child: SizedBox(
                          width: size.width,
                          height: size.height,
                          child: CustomPaint(painter: _Painter(map, _paint, _photo)),
                        ),
                      ),
                    );
                    // PC: the mouse wheel zooms where the pointer is; when
                    // zoomed in, bars at the bottom and right move the view.
                    return Stack(children: [
                      Listener(
                        onPointerSignal: (e) {
                          // In Move mode the viewer zooms with the wheel itself.
                          if (e is PointerScrollEvent && !moving) {
                            _zoomAt(e.localPosition, e.scrollDelta.dy < 0 ? 1.25 : 0.8, size);
                          }
                        },
                        child: viewer,
                      ),
                      Positioned(
                        right: 8,
                        top: 8,
                        child: Column(children: [
                          _zoomButton(Icons.add, tr('Acercar', 'Zoom in'),
                              () => _zoomAt(size.center(Offset.zero), 1.5, size)),
                          _zoomButton(Icons.remove, tr('Alejar', 'Zoom out'),
                              () => _zoomAt(size.center(Offset.zero), 1 / 1.5, size)),
                          _zoomButton(Icons.fit_screen, tr('Ver todo', 'Fit'),
                              () => setState(() => _zoom.value = Matrix4.identity())),
                        ]),
                      ),
                      if (scale > 1.01 && size.height > 320) ...[
                        Positioned(
                          left: 8,
                          right: 56,
                          bottom: 0,
                          child: Slider(
                            value: (-tr0.x / (size.width * (scale - 1))).clamp(0.0, 1.0),
                            onChanged: (v) => _panTo(x: -v * size.width * (scale - 1)),
                          ),
                        ),
                        Positioned(
                          right: 4,
                          top: 190,
                          bottom: 48,
                          child: RotatedBox(
                            quarterTurns: 1,
                            child: Slider(
                              value: (-tr0.y / (size.height * (scale - 1))).clamp(0.0, 1.0),
                              onChanged: (v) => _panTo(y: -v * size.height * (scale - 1)),
                            ),
                          ),
                        ),
                      ],
                    ]);
                  }),
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                SegmentedButton<_Tool>(
                  segments: [
                    ButtonSegment(value: _Tool.brush, icon: const Icon(Icons.brush), label: Text(tr('Pincel', 'Brush'))),
                    ButtonSegment(
                        value: _Tool.eraser,
                        icon: const Icon(Icons.cleaning_services_outlined),
                        label: Text(tr('Borrar', 'Erase'))),
                    ButtonSegment(
                        value: _Tool.move,
                        icon: const Icon(Icons.zoom_in),
                        tooltip: tr('Mover y zoom (dos dedos)', 'Move and zoom (two fingers)')),
                  ],
                  selected: {_tool},
                  onSelectionChanged: (s) => setState(() => _tool = s.first),
                ),
                const SizedBox(width: 10),
                InkWell(
                  onTap: () async {
                    final v = await pickColor(context, _color);
                    if (v != null) setState(() => _color = v);
                  },
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                        color: Color(_color),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white54)),
                  ),
                ),
              ]),
              Row(children: [
                const Icon(Icons.circle, size: 12),
                Expanded(
                  child: Slider(value: _size, min: 6, max: 70, onChanged: (v) => setState(() => _size = v)),
                ),
                const Icon(Icons.circle, size: 24),
              ]),
              Wrap(spacing: 6, children: [
                ActionChip(
                    avatar: const Icon(Icons.format_paint, size: 18),
                    label: Text(tr('Todo', 'All')),
                    onPressed: () => _fill()),
                if (textFrom > 0) ...[
                  ActionChip(label: Text(tr('Logo', 'Logo')), onPressed: () => _fill(to: textFrom)),
                  ActionChip(label: Text(tr('Texto', 'Text')), onPressed: () => _fill(from: textFrom)),
                ],
              ]),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Where the sign is drawn: LED spots on the screen (photo when there is one).
class _View {
  final List<math.Point<double>?> pts;
  final double minX, minY, s, ox, oy, r, w, h;
  final bool usePhoto;
  _View(this.pts, this.minX, this.minY, this.s, this.ox, this.oy, this.r, this.w, this.h, this.usePhoto);

  Offset at(int i) {
    final p = pts[i]!;
    return Offset(ox + (p.x - minX) * s, oy + (p.y - minY) * s);
  }

  static _View? of(SignMap map, ui.Image? photo, Size size) {
    final usePhoto = photo != null && map.photoLeds != null;
    final pts = usePhoto ? map.photoLeds! : map.leds;
    double minX = 0, minY = 0, maxX, maxY;
    if (usePhoto) {
      maxX = photo.width.toDouble();
      maxY = photo.height.toDouble();
    } else {
      minX = minY = double.infinity;
      maxX = maxY = -double.infinity;
      for (final p in pts) {
        if (p == null) continue;
        minX = math.min(minX, p.x);
        minY = math.min(minY, p.y);
        maxX = math.max(maxX, p.x);
        maxY = math.max(maxY, p.y);
      }
      if (!minX.isFinite) return null;
      final pad = math.max(maxX - minX, maxY - minY) * 0.04 + 1;
      minX -= pad;
      minY -= pad;
      maxX += pad;
      maxY += pad;
    }
    final w = maxX - minX, h = maxY - minY;
    final s = math.min(size.width / w, size.height / h);
    final ox = (size.width - w * s) / 2, oy = (size.height - h * s) / 2;
    var n = 0;
    for (final p in pts) {
      if (p != null) n++;
    }
    final r = math.max(2.0, math.min(9.0, math.sqrt(w * h / math.max(1, n)) * s * 0.25));
    return _View(pts, minX, minY, s, ox, oy, r, w, h, usePhoto);
  }
}

class _Painter extends CustomPainter {
  final SignMap map;
  final List<int> colors;
  final ui.Image? photo;
  _Painter(this.map, this.colors, this.photo);

  @override
  void paint(Canvas canvas, Size size) {
    final v = _View.of(map, photo, size);
    if (v == null) return;
    if (v.usePhoto) {
      canvas.drawImageRect(photo!, Rect.fromLTWH(0, 0, v.w, v.h), Rect.fromLTWH(v.ox, v.oy, v.w * v.s, v.h * v.s),
          Paint()..color = const Color(0x55FFFFFF));
    }
    final dim = Paint()..color = const Color(0x33FFFFFF);
    final dot = Paint();
    for (var i = 0; i < v.pts.length; i++) {
      if (v.pts[i] == null) continue;
      final o = v.at(i);
      final c = i < colors.length ? colors[i] : 0;
      if ((c >> 24) & 255 == 0) {
        canvas.drawCircle(o, v.r * 0.6, dim);
        continue;
      }
      final col = Color(0xFF000000 | (c & 0xFFFFFF));
      canvas.drawCircle(o, v.r * 1.9, Paint()..color = col.withValues(alpha: 0.22));
      canvas.drawCircle(o, v.r, dot..color = col);
    }
  }

  @override
  bool shouldRepaint(_Painter old) => true;
}
