import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../studio/studio_common.dart';
import '../wled/wled_client.dart';

/// Planner tab "Map and night view": the LEDs placed from the SVG drawing
/// (no scan needed), the sign glowing at night on a photo of the facade
/// with a live Pixel Fox effect, the cut / drill files for the CNC and
/// sending the map to the sign.
class MapTab extends StatefulWidget {
  final PlanResult result;
  final void Function(FacadeView) onFacade;
  final WledClient? wled;
  const MapTab({super.key, required this.result, required this.onFacade, this.wled});

  @override
  State<MapTab> createState() => _MapTabState();
}

enum _Fx { show, sweep, fire, chase, ripple, white }

class _MapTabState extends State<MapTab> with SingleTickerProviderStateMixin {
  late SignLayout _l;
  LedMap? _map;
  ShapeLayout? _shape;
  late Float32List _rgb;
  _Fx _fx = _Fx.show;
  ShapeEffect? _effect;
  late final Ticker _ticker = createTicker(_tick);
  double _t = 0;
  bool _play = true;
  bool _route = false;
  bool _sending = false;
  ui.Image? _photo;
  String _photoPath = '';
  final _shot = GlobalKey();
  final _hole = TextEditingController(text: '12');

  FacadeView get _f => widget.result.plan.facade;

  @override
  void initState() {
    super.initState();
    _build();
    _ticker.start();
  }

  @override
  void didUpdateWidget(MapTab old) {
    super.didUpdateWidget(old);
    final a = old.result, b = widget.result;
    // Moving the sign on the photo only changes the facade: keep the layout.
    if (!identical(a.plan.groups, b.plan.groups) || !identical(a.plan.settings, b.plan.settings) || a.pixels != b.pixels) {
      _build();
    } else if (b.plan.facade.photoPath != _photoPath) {
      unawaited(_loadPhoto(b.plan.facade.photoPath));
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _hole.dispose();
    _photo?.dispose();
    super.dispose();
  }

  void _build() {
    _l = SignLayout.fromResult(widget.result);
    final pts = _l.points;
    _map = pts.isEmpty ? null : _l.ledMap(widget.result.plan.title.isEmpty ? 'Pixel Fox' : widget.result.plan.title);
    _shape = pts.isEmpty ? null : ShapeLayout.fromPoints(_l.pixelCount, pts);
    _rgb = Float32List(_l.pixelCount * 3);
    _effect = _makeEffect(_fx);
    if (_f.photoPath != _photoPath) unawaited(_loadPhoto(_f.photoPath));
  }

  ShapeEffect? _makeEffect(_Fx fx) => switch (fx) {
        _Fx.show => AutoShowEffect(),
        _Fx.sweep => SweepEffect(),
        _Fx.fire => FireEffect(),
        _Fx.chase => ShapeChaseEffect(),
        _Fx.ripple => RippleEffect(),
        _Fx.white => null,
      };

  String _fxName(_Fx fx) => switch (fx) {
        _Fx.show => tr('Show automático', 'Auto show'),
        _Fx.sweep => tr('Barrido de color', 'Colour sweep'),
        _Fx.fire => tr('Fuego', 'Fire'),
        _Fx.chase => tr('Partes una por una', 'Parts one by one'),
        _Fx.ripple => tr('Ondas', 'Ripples'),
        _Fx.white => tr('Blanco fijo', 'Steady white'),
      };

  void _tick(Duration d) {
    if (!_play || _shape == null) return;
    _t = d.inMicroseconds / 1e6;
    final e = _effect;
    if (e == null) {
      _rgb.fillRange(0, _rgb.length, 1);
    } else {
      e.render(_shape!, _t, _rgb);
    }
    setState(() {});
  }

  Future<void> _loadPhoto(String path) async {
    _photoPath = path;
    if (path.isEmpty) {
      setState(() => _photo = null);
      return;
    }
    try {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 2000);
      final frame = await codec.getNextFrame();
      if (!mounted || _photoPath != path) return;
      setState(() => _photo = frame.image);
    } on Exception catch (e) {
      _snack(tr('No pude abrir la foto: $e', 'Could not open the photo: $e'));
    }
  }

  Future<void> _pickPhoto() async {
    final f = await openFile(acceptedTypeGroups: [
      const XTypeGroup(label: 'Foto', extensions: ['jpg', 'jpeg', 'png', 'webp'])
    ]);
    if (f == null) return;
    widget.onFacade(_f.copyWith(photoPath: f.path));
  }

  void _snack(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  String get _name {
    final t = widget.result.plan.title.trim();
    return (t.isEmpty ? 'letrero' : t).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  }

  Future<String?> _saveText(String name, String ext, String label, List<int> bytes) async {
    final loc = await getSaveLocation(suggestedName: name, acceptedTypeGroups: [XTypeGroup(label: label, extensions: [ext])]);
    if (loc == null) return null;
    final path = loc.path.toLowerCase().endsWith('.$ext') ? loc.path : '${loc.path}.$ext';
    await File(path).writeAsBytes(bytes);
    _snack(tr('Guardado: $path', 'Saved: $path'));
    return path;
  }

  CutOptions get _cut => CutOptions(holeMm: parseNumber(_hole.text) ?? 0, route: true, labels: true);

  Future<void> _savePng() async {
    final b = _shot.currentContext?.findRenderObject();
    if (b is! RenderRepaintBoundary) return;
    final img = await b.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (data == null) return;
    await _saveText('${tr('Vista', 'Preview')} $_name.png', 'png', 'PNG', data.buffer.asUint8List());
  }

  Future<void> _send() async {
    final w = widget.wled;
    if (w == null) return;
    setState(() => _sending = true);
    try {
      final m = _map;
      if (m == null) return;
      await w.uploadLedmap(m.toWledJson());
      await w.setMatrix(m.width, m.height);
      final p = _l.previewImage();
      final (jpg, spots) = signPhoto(p.width, p.height, p.gray, p.spots, _l.pixelCount);
      await w.uploadFile(jpg, '/pfphoto.jpg');
      await w.uploadFile(_l.groupsJson().toUtf8(), '/pfgroups.json');
      await w.uploadFile(spots.toUtf8(), '/pfphoto.json');
      await w.reboot();
      _snack(tr('Mapa enviado. El letrero se reinicia.', 'Map sent. The sign restarts.'));
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(seconds: 3));
        try {
          await w.fullSegment(m.width, m.height);
          break;
        } on Exception {
          // Still rebooting.
        }
      }
    } on Exception catch (e) {
      _snack('${S.of('error')}: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    if (_l.drawings.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.draw_outlined, size: 48, color: cs.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(tr('Todavía no hay dibujo del letrero.', 'There is no drawing of the sign yet.'), style: t.titleMedium),
            const SizedBox(height: 6),
            Text(
              tr('En «1 · Letrero» usa «Importar SVG» (Illustrator, Aspire, Inkscape). Con el dibujo el programa '
                  'pone cada LED en su lugar: mapa sin escanear, vista de noche y archivos de corte.',
                  'In "1 · Sign" use "Import SVG" (Illustrator, Aspire, Inkscape). With the drawing every LED gets '
                  'its place: map without scanning, night view and cut files.'),
              textAlign: TextAlign.center,
            ),
          ]),
        ),
      );
    }
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth > 900;
      final view = _preview();
      final side = _side(t, cs);
      return wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: Padding(padding: const EdgeInsets.all(12), child: view)),
              SizedBox(width: 340, child: side),
            ])
          : ListView(padding: const EdgeInsets.all(12), children: [AspectRatio(aspectRatio: 4 / 3, child: view), side]);
    });
  }

  Widget _preview() {
    final f = _f;
    final photo = _photo;
    final aspect = photo == null ? 16 / 9 : photo.width / photo.height;
    return Center(
      child: AspectRatio(
        aspectRatio: aspect,
        child: LayoutBuilder(builder: (context, box) {
          return Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) {
                final k = e.scrollDelta.dy > 0 ? 0.95 : 1.05;
                widget.onFacade(f.copyWith(width: (f.width * k).clamp(0.02, 5.0)));
              }
            },
            child: GestureDetector(
              onPanUpdate: (d) => widget.onFacade(f.copyWith(
                centerX: (f.centerX + d.delta.dx / box.maxWidth).clamp(-1.0, 2.0),
                centerY: (f.centerY + d.delta.dy / box.maxHeight).clamp(-1.0, 2.0),
              )),
              child: RepaintBoundary(
                key: _shot,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: CustomPaint(
                    size: Size(box.maxWidth, box.maxHeight),
                    painter: _NightPainter(_l, _rgb, photo, f, _route),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _side(TextTheme t, ColorScheme cs) {
    final f = _f;
    final missing = _l.missing;
    return ListView(padding: const EdgeInsets.fromLTRB(4, 12, 16, 16), children: [
      Text(tr('Mapa sin escanear', 'Map without scanning'), style: t.titleMedium),
      const SizedBox(height: 4),
      Text(tr('${_l.placed} de ${_l.pixelCount} píxeles ubicados según el dibujo.',
          '${_l.placed} of ${_l.pixelCount} pixels placed from the drawing.')),
      if (_map != null)
        Text(tr('Cuadrícula WLED: ${_map!.width} × ${_map!.height}', 'WLED grid: ${_map!.width} × ${_map!.height}')),
      if (_map != null && _map!.dropped.isNotEmpty)
        Text(
          tr('${_map!.dropped.length} LED no caben en la cuadrícula (LED muy juntos para el tamaño máximo de WLED).',
              '${_map!.dropped.length} LEDs do not fit the grid (LEDs too close for the biggest WLED grid).'),
          style: const TextStyle(color: Colors.orange),
        ),
      if (missing.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            tr('Sin dibujo (escanéalos o impórtalos del SVG): ${missing.join(', ')}',
                'No drawing (scan them or import from SVG): ${missing.join(', ')}'),
            style: TextStyle(color: cs.error),
          ),
        ),
      const SizedBox(height: 8),
      Text(
        tr('La cinta sigue el dibujo en el orden y sentido del SVG (punto verde = primer LED de cada grupo). '
            'Instálala igual o el mapa no calza: si no, escanea.',
            'The strip follows the drawing in the order and direction of the SVG (green dot = first LED of each '
            'group). Install it the same way or the map will not match: otherwise scan.'),
        style: t.bodySmall,
      ),
      const Divider(height: 28),
      Text(tr('Vista de noche', 'Night view'), style: t.titleMedium),
      const SizedBox(height: 8),
      DropdownButtonFormField<_Fx>(
        initialValue: _fx,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr('Efecto', 'Effect'), isDense: true, border: const OutlineInputBorder()),
        items: [for (final fx in _Fx.values) DropdownMenuItem(value: fx, child: Text(_fxName(fx)))],
        onChanged: (v) => setState(() {
          _fx = v ?? _Fx.show;
          _effect = _makeEffect(_fx);
        }),
      ),
      Row(children: [
        IconButton(
          tooltip: _play ? tr('Pausa', 'Pause') : tr('Reproducir', 'Play'),
          icon: Icon(_play ? Icons.pause : Icons.play_arrow),
          onPressed: () => setState(() => _play = !_play),
        ),
        const Spacer(),
        Flexible(child: Text(tr('Ruta de la cinta', 'Strip path'), overflow: TextOverflow.ellipsis)),
        Switch(value: _route, onChanged: (v) => setState(() => _route = v)),
      ]),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(f.photoPath.isEmpty ? tr('Foto de la fachada…', 'Facade photo…') : tr('Cambiar foto…', 'Change photo…')),
          onPressed: _pickPhoto,
        ),
        if (f.photoPath.isNotEmpty)
          TextButton(onPressed: () => widget.onFacade(f.copyWith(photoPath: '')), child: Text(tr('Quitar foto', 'Remove photo'))),
      ]),
      const SizedBox(height: 8),
      Text(tr('Noche', 'Night')),
      Slider(value: f.night, onChanged: (v) => widget.onFacade(f.copyWith(night: v))),
      Text(tr('Tamaño en la foto', 'Size on the photo')),
      Slider(
        value: f.width.clamp(0.05, 1.5),
        min: 0.05,
        max: 1.5,
        onChanged: (v) => widget.onFacade(f.copyWith(width: v)),
      ),
      Text(tr('Arrastra el letrero para moverlo; la rueda del mouse cambia el tamaño.',
          'Drag the sign to move it; the mouse wheel changes the size.'),
          style: t.bodySmall),
      const SizedBox(height: 8),
      FilledButton.tonalIcon(
        icon: const Icon(Icons.image_outlined),
        label: Text(tr('Guardar imagen para el cliente (PNG)', 'Save image for the client (PNG)')),
        onPressed: _savePng,
      ),
      const Divider(height: 28),
      Text(tr('Archivos de corte (CNC / láser)', 'Cut files (CNC / laser)'), style: t.titleMedium),
      const SizedBox(height: 4),
      Text(
        tr('Capas: CORTE (rojo), AGUJEROS para píxeles (azul), RUTA de la cinta (verde), TEXTO. Escala 1:1 en mm.',
            'Layers: CORTE cut (red), AGUJEROS pixel holes (blue), RUTA strip path (green), TEXTO. 1:1 in mm.'),
        style: t.bodySmall,
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _hole,
        decoration: InputDecoration(
          labelText: tr('Agujero para píxeles (mm, 0 = sin agujeros)', 'Pixel hole (mm, 0 = no holes)'),
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.content_cut),
          label: const Text('SVG'),
          onPressed: () => _saveText('${tr('Corte', 'Cut')} $_name.svg', 'svg', 'SVG',
              cutSvg(_l, options: _cut, title: widget.result.plan.title).toUtf8()),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.content_cut),
          label: const Text('DXF'),
          onPressed: () => _saveText('${tr('Corte', 'Cut')} $_name.dxf', 'dxf', 'DXF', cutDxf(_l, options: _cut).toUtf8()),
        ),
      ]),
      const Divider(height: 28),
      Text(tr('Al letrero', 'To the sign'), style: t.titleMedium),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        icon: const Icon(Icons.save_alt),
        label: Text(tr('Guardar ledmap.json', 'Save ledmap.json')),
        onPressed: _map == null ? null : () => _saveText('ledmap.json', 'json', 'JSON', _map!.toWledJson().toUtf8()),
      ),
      const SizedBox(height: 8),
      if (widget.wled != null)
        FilledButton.icon(
          icon: const Icon(Icons.upload),
          label: Text(tr('Enviar mapa al letrero', 'Send map to the sign')),
          onPressed: _sending || _map == null ? null : _send,
        )
      else
        Text(tr('Conecta el letrero en la pantalla de inicio para enviar el mapa directo.',
            'Connect the sign on the home screen to send the map directly.'),
            style: t.bodySmall),
    ]);
  }
}

/// The facade photo darkened for the night, the sign drawing faintly lit
/// and every pixel as a glowing dot in its effect colour.
class _NightPainter extends CustomPainter {
  final SignLayout l;
  final Float32List rgb;
  final ui.Image? photo;
  final FacadeView f;
  final bool route;
  _NightPainter(this.l, this.rgb, this.photo, this.f, this.route);

  @override
  void paint(Canvas canvas, Size size) {
    final img = photo;
    if (img != null) {
      paintImage(canvas: canvas, rect: Offset.zero & size, image: img, fit: BoxFit.cover);
      canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black.withValues(alpha: 0.85 * f.night));
    } else {
      canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0B0908));
    }
    final b = l.bounds;
    if (b.width <= 0 && b.height <= 0) return;
    final signW = (img == null ? 0.8 : f.width) * size.width;
    final k = signW / math.max(1e-6, b.width);
    final cx = (img == null ? 0.5 : f.centerX) * size.width, cy = (img == null ? 0.5 : f.centerY) * size.height;
    Offset at(math.Point<double> p) => Offset(cx + (p.x - b.left - b.width / 2) * k, cy + (p.y - b.top - b.height / 2) * k);

    final face = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, 3 * k)
      ..color = const Color(0x66FFFFFF);
    for (final d in l.drawings) {
      for (final line in d.shape) {
        final path = Path()..moveTo(at(line.first).dx, at(line.first).dy);
        for (final p in line.skip(1)) {
          path.lineTo(at(p).dx, at(p).dy);
        }
        // Single-colour neon: drawn as a warm glowing line.
        canvas.drawPath(
            path,
            d.addressable
                ? face
                : (Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = math.max(2, 8 * k)
                  ..color = const Color(0xFFFF6A3D)
                  ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)));
      }
    }
    final r = math.max(1.5, 6 * k);
    final glow = Paint()..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 1.6);
    final core = Paint();
    for (var i = 0; i < l.spots.length; i++) {
      final p = l.spots[i];
      if (p == null || i * 3 + 2 >= rgb.length) continue;
      final c = Color.fromARGB(
          255, (rgb[i * 3].clamp(0.0, 1.0) * 255).round(), (rgb[i * 3 + 1].clamp(0.0, 1.0) * 255).round(), (rgb[i * 3 + 2].clamp(0.0, 1.0) * 255).round());
      final o = at(p);
      canvas.drawCircle(o, r * 2.2, glow..color = c.withValues(alpha: 0.55));
      canvas.drawCircle(o, r * 0.7, core..color = Color.lerp(c, Colors.white, 0.35)!);
    }
    if (route) {
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xFF34D399);
      for (final g in l.groups) {
        final pts = [for (var i = g.first; i <= g.last && i < l.spots.length; i++) if (l.spots[i] != null) at(l.spots[i]!)];
        if (pts.length < 2) continue;
        canvas.drawPoints(ui.PointMode.polygon, pts, line);
        canvas.drawCircle(pts.first, 5, Paint()..color = const Color(0xFF34D399));
      }
    }
  }

  @override
  bool shouldRepaint(_NightPainter old) => true;
}

extension on String {
  Uint8List toUtf8() => Uint8List.fromList(utf8.encode(this));
}
