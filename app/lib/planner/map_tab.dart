import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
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

  /// A picture of the night view for the client quote.
  final void Function(Uint8List png)? onPreview;
  final WledClient? wled;
  const MapTab({super.key, required this.result, required this.onFacade, this.onPreview, this.wled});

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
  Duration _lastFrame = Duration.zero;
  bool _play = true;

  /// Bumped for every effect frame: repaints only the preview.
  final _frame = ValueNotifier<int>(0);

  /// Where the sign sits on the photo while the user moves it; saved in
  /// the plan when the gesture ends.
  late final _view = ValueNotifier<FacadeView>(widget.result.plan.facade);
  Timer? _commit;
  bool _route = false;
  bool _sending = false;
  ui.Image? _photo;
  String _photoPath = '';
  final _shot = GlobalKey();
  final _hole = TextEditingController(text: '12');

  FacadeView get _f => _view.value;

  void _move(FacadeView v, {bool save = false}) {
    _view.value = v;
    _commit?.cancel();
    if (save) {
      widget.onFacade(v);
    } else {
      _commit = Timer(const Duration(milliseconds: 400), () => widget.onFacade(_view.value));
    }
  }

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
    if (_commit?.isActive != true && a.plan.facade.toJson().toString() != b.plan.facade.toJson().toString()) {
      _view.value = b.plan.facade; // another plan was opened
    }
    if (!identical(a.plan.groups, b.plan.groups) || !identical(a.plan.settings, b.plan.settings) || a.pixels != b.pixels) {
      _build();
    } else if (_f.photoPath != _photoPath) {
      unawaited(_loadPhoto(_f.photoPath));
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _commit?.cancel();
    _frame.dispose();
    _view.dispose();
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
    final shape = _shape;
    // About 30 frames per second is plenty for the preview.
    if (!_play || shape == null || d - _lastFrame < const Duration(milliseconds: 33)) return;
    _lastFrame = d;
    final e = _effect;
    if (e == null) {
      _rgb.fillRange(0, _rgb.length, 1);
    } else {
      e.render(shape, d.inMicroseconds / 1e6, _rgb);
    }
    _frame.value++;
  }

  void _setPhoto(ui.Image? img) {
    final old = _photo;
    if (mounted) {
      setState(() => _photo = img);
    } else {
      img?.dispose();
    }
    if (old != null && old != img) {
      // Free the old picture after the frame that stops drawing it.
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  Future<void> _loadPhoto(String path) async {
    _photoPath = path;
    if (path.isEmpty) {
      _setPhoto(null);
      return;
    }
    try {
      final bytes = await File(path).readAsBytes();
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final desc = await ui.ImageDescriptor.encoded(buffer);
      // Big photos are scaled down to 2000 px wide; small ones stay as they are.
      final codec = await desc.instantiateCodec(targetWidth: desc.width > 2000 ? 2000 : null);
      final frame = await codec.getNextFrame();
      codec.dispose();
      desc.dispose();
      buffer.dispose();
      if (!mounted || _photoPath != path) {
        frame.image.dispose();
        return;
      }
      _setPhoto(frame.image);
    } on Exception catch (e) {
      _photoPath = ''; // try again next time
      _snack(tr('No pude abrir la foto: $e', 'Could not open the photo: $e'));
    }
  }

  Future<void> _pickPhoto() async {
    final f = await openFile(acceptedTypeGroups: [
      const XTypeGroup(label: 'Foto', extensions: ['jpg', 'jpeg', 'png', 'webp'])
    ]);
    if (f == null) return;
    _move(_f.copyWith(photoPath: f.path), save: true);
    unawaited(_loadPhoto(f.path));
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
    try {
      await File(path).writeAsBytes(bytes);
    } on FileSystemException catch (e) {
      _snack(tr('No pude guardar: ${e.message} ($path)', 'Could not save: ${e.message} ($path)'));
      return null;
    }
    _snack(tr('Guardado: $path', 'Saved: $path'));
    return path;
  }

  CutOptions? get _cut {
    final hole = parseNumber(_hole.text);
    if (hole == null || hole < 0 || hole > 200) {
      _snack(tr('Escribe el diámetro del agujero en mm (0 = sin agujeros).', 'Type the hole diameter in mm (0 = no holes).'));
      return null;
    }
    return CutOptions(holeMm: hole);
  }

  Future<void> _saveCut(bool dxf) async {
    final o = _cut;
    if (o == null) return;
    final text = dxf ? cutDxf(_l, options: o) : cutSvg(_l, options: o, title: widget.result.plan.title);
    await _saveText('${tr('Corte', 'Cut')} $_name.${dxf ? 'dxf' : 'svg'}', dxf ? 'dxf' : 'svg', dxf ? 'DXF' : 'SVG', text.toUtf8());
  }

  Future<Uint8List?> _png() async {
    final b = _shot.currentContext?.findRenderObject();
    if (b is! RenderRepaintBoundary) return null;
    // About 3000 px wide at most.
    final ratio = (3000 / math.max(1.0, b.size.width)).clamp(1.0, 2.0);
    final img = await b.toImage(pixelRatio: ratio);
    ByteData? data;
    try {
      data = await img.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      img.dispose();
    }
    return data?.buffer.asUint8List();
  }

  Future<void> _savePng() async {
    final png = await _png();
    if (png == null) return;
    await _saveText('${tr('Vista', 'Preview')} $_name.png', 'png', 'PNG', png);
  }

  Future<void> _useInQuote() async {
    final png = await _png();
    if (png == null) return;
    widget.onPreview?.call(png);
    _snack(tr('Listo: la cotización PDF lleva esta imagen.', 'Done: the quote PDF uses this picture.'));
  }

  Future<bool> _sendAnyway() async {
    final m = _map;
    final lost = (m?.dropped.length ?? 0) + (_l.pixelCount - _l.placed);
    if (lost == 0) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('El mapa está incompleto', 'The map is incomplete')),
        content: Text(tr(
            '$lost LED quedan fuera del mapa (grupos sin dibujo o LED que no caben) y no se verán en los efectos 2D. '
                'Para ellos usa el escaneo. ¿Enviar igual?',
            '$lost LEDs are not on the map (groups without a drawing or LEDs that do not fit) and will not show in 2D '
                'effects. Scan them instead. Send anyway?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.of('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Enviar igual', 'Send anyway'))),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _send() async {
    final w = widget.wled;
    if (w == null || !await _sendAnyway() || !mounted) return;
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
        if (!mounted) return;
        try {
          await w.fullSegment(m.width, m.height);
          break;
        } on Exception {
          // Still rebooting.
        }
      }
    } catch (e) {
      // Network errors, and an ArgumentError from the map builder.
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
      return wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: Padding(padding: const EdgeInsets.all(12), child: view)),
              SizedBox(width: 340, child: _side(t, cs)),
            ])
          : ListView(padding: const EdgeInsets.all(12), children: [
              AspectRatio(aspectRatio: 4 / 3, child: view),
              ..._sideItems(t, cs),
            ]);
    });
  }

  Widget _preview() {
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
                _move(_f.copyWith(width: (_f.width * k).clamp(0.02, 5.0)));
              }
            },
            child: GestureDetector(
              onPanUpdate: (d) => _move(_f.copyWith(
                centerX: (_f.centerX + d.delta.dx / box.maxWidth).clamp(-1.0, 2.0),
                centerY: (_f.centerY + d.delta.dy / box.maxHeight).clamp(-1.0, 2.0),
              )),
              onPanEnd: (_) => _move(_f, save: true),
              child: RepaintBoundary(
                key: _shot,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: CustomPaint(
                    size: Size(box.maxWidth, box.maxHeight),
                    painter: _NightPainter(_l, _rgb, photo, _view, _route, Listenable.merge([_frame, _view])),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  /// Side panel on wide screens; on phones its items go under the view in
  /// the same scrolling list (a list inside a list has no height).
  Widget _side(TextTheme t, ColorScheme cs) =>
      ListView(padding: const EdgeInsets.fromLTRB(4, 12, 16, 16), children: _sideItems(t, cs));

  List<Widget> _sideItems(TextTheme t, ColorScheme cs) {
    final f = _f;
    final missing = _l.missing;
    return [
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
        Expanded(child: Text(tr('Ruta de la cinta', 'Strip path'), textAlign: TextAlign.end, overflow: TextOverflow.ellipsis)),
        Switch(value: _route, onChanged: (v) => setState(() => _route = v)),
      ]),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(f.photoPath.isEmpty ? tr('Foto de la fachada…', 'Facade photo…') : tr('Cambiar foto…', 'Change photo…')),
          onPressed: _pickPhoto,
        ),
        if (f.photoPath.isNotEmpty)
          TextButton(
            onPressed: () {
              setState(() => _move(_f.copyWith(photoPath: ''), save: true));
              unawaited(_loadPhoto(''));
            },
            child: Text(tr('Quitar foto', 'Remove photo')),
          ),
      ]),
      const SizedBox(height: 8),
      Text(tr('Noche', 'Night')),
      Slider(
        value: f.night,
        onChanged: (v) => setState(() => _move(_f.copyWith(night: v))),
        onChangeEnd: (v) => _move(_f.copyWith(night: v), save: true),
      ),
      Text(tr('Tamaño en la foto', 'Size on the photo')),
      Slider(
        value: f.width.clamp(0.05, 1.5),
        min: 0.05,
        max: 1.5,
        onChanged: (v) => setState(() => _move(_f.copyWith(width: v))),
        onChangeEnd: (v) => _move(_f.copyWith(width: v), save: true),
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
      if (widget.onPreview != null) ...[
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.request_quote_outlined),
          label: Text(tr('Usar esta vista en la cotización', 'Use this view in the quote')),
          onPressed: _useInQuote,
        ),
      ],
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
          onPressed: () => _saveCut(false),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.content_cut),
          label: const Text('DXF'),
          onPressed: () => _saveCut(true),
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
    ];
  }
}

/// The facade photo darkened for the night, the sign drawing faintly lit
/// and every pixel as a glowing dot in its effect colour. Repaints on its
/// own for each effect frame and each move ([repaint]), without
/// rebuilding the tab.
class _NightPainter extends CustomPainter {
  final SignLayout l;
  final Float32List rgb;
  final ui.Image? photo;
  final ValueListenable<FacadeView> view;
  final bool route;
  _NightPainter(this.l, this.rgb, this.photo, this.view, this.route, Listenable repaint) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final f = view.value;
    final img = photo;
    if (img != null) {
      paintImage(canvas: canvas, rect: Offset.zero & size, image: img, fit: BoxFit.cover);
      canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black.withValues(alpha: 0.85 * f.night));
    } else {
      canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0B0908));
    }
    final b = l.bounds;
    final span = math.max(b.width, b.height);
    if (span <= 0 || size.isEmpty) return;
    // On the photo: the width the user set. Without a photo: fit the view.
    final k = img == null
        ? 0.85 * math.min(size.width / math.max(b.width, 1e-6), size.height / math.max(b.height, 1e-6))
        : f.width * size.width / math.max(b.width, span * 0.05);
    if (!k.isFinite || k <= 0) return;
    final cx = (img == null ? 0.5 : f.centerX) * size.width, cy = (img == null ? 0.5 : f.centerY) * size.height;
    Offset at(math.Point<double> p) => Offset(cx + (p.x - b.left - b.width / 2) * k, cy + (p.y - b.top - b.height / 2) * k);

    final face = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, 3 * k)
      ..color = const Color(0x66FFFFFF);
    final neon = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2, 8 * k)
      ..color = const Color(0xFFFF6A3D)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    for (final d in l.drawings) {
      for (final line in d.shape) {
        if (line.length < 2) continue;
        final first = at(line.first);
        final path = Path()..moveTo(first.dx, first.dy);
        for (final p in line.skip(1)) {
          final o = at(p);
          path.lineTo(o.dx, o.dy);
        }
        // Single-colour neon: a warm glowing line.
        canvas.drawPath(path, d.addressable ? face : neon);
      }
    }
    final r = math.max(1.5, 6 * k);
    final colours = List<Color?>.filled(l.spots.length, null);
    final centres = List<Offset?>.filled(l.spots.length, null);
    for (var i = 0; i < l.spots.length; i++) {
      final p = l.spots[i];
      if (p == null || i * 3 + 2 >= rgb.length) continue;
      centres[i] = at(p);
      colours[i] = Color.fromARGB(255, (rgb[i * 3].clamp(0.0, 1.0) * 255).round(),
          (rgb[i * 3 + 1].clamp(0.0, 1.0) * 255).round(), (rgb[i * 3 + 2].clamp(0.0, 1.0) * 255).round());
    }
    // Glow: all halos in one layer, blurred once.
    canvas.saveLayer(Offset.zero & size, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: r * 1.6, sigmaY: r * 1.6));
    final halo = Paint();
    for (var i = 0; i < centres.length; i++) {
      final o = centres[i];
      if (o != null) canvas.drawCircle(o, r * 2.2, halo..color = colours[i]!.withValues(alpha: 0.6));
    }
    canvas.restore();
    final core = Paint();
    for (var i = 0; i < centres.length; i++) {
      final o = centres[i];
      if (o != null) canvas.drawCircle(o, r * 0.7, core..color = Color.lerp(colours[i], Colors.white, 0.35)!);
    }
    if (route) {
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xFF34D399);
      final dot = Paint()..color = const Color(0xFF34D399);
      for (final g in l.groups) {
        final pts = [
          for (var i = g.first; i <= g.last && i < centres.length; i++)
            if (centres[i] != null) centres[i]!
        ];
        if (pts.length < 2) continue;
        canvas.drawPoints(ui.PointMode.polygon, pts, line);
        canvas.drawCircle(pts.first, 5, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_NightPainter old) =>
      !identical(old.l, l) || !identical(old.rgb, rgb) || old.photo != photo || old.route != route || old.view != view;
}

extension on String {
  Uint8List toUtf8() => Uint8List.fromList(utf8.encode(this));
}
