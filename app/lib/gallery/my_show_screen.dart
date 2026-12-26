import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/engine.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../wled/effects.dart';
import '../wled/sign_loader.dart';
import '../wled/wled_client.dart';
import 'dot_preview.dart';
import 'effect_frames.dart';

const _piecesKey = 'pfMyShow_v1';

/// Opens the C++ engine; null where there is none (then tiles show names).
typedef EngineOpener = PfEngine? Function();

PfEngine? _openEngine() {
  try {
    return PfEngine.open();
  } on Object {
    // ArgumentError / UnsupportedError when the library is missing.
    return null;
  }
}

/// Lets the user pick a picture file; null when nothing was picked.
typedef PhotoPicker = Future<Uint8List?> Function();

Future<Uint8List?> _pickPhoto() async {
  final f = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Imagen',
        extensions: ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif'],
        mimeTypes: ['image/*'],
        uniformTypeIdentifiers: ['public.image'],
      ),
    ],
  );
  return f?.readAsBytes();
}

/// Name of each photo motion on the screen.
String motionLabel(PhotoMotion m) => switch (m) {
  PhotoMotion.still => tr('Quieta', 'Still'),
  PhotoMotion.left => tr('← Izquierda', '← Left'),
  PhotoMotion.right => tr('Derecha →', 'Right →'),
  PhotoMotion.up => tr('↑ Arriba', '↑ Up'),
  PhotoMotion.down => tr('↓ Abajo', '↓ Down'),
  PhotoMotion.zoom => tr('Acercar', 'Zoom'),
  PhotoMotion.spin => tr('Girar', 'Spin'),
};

/// Phone: effects as animated tiles on the real sign (by group), and
/// "Mi show" = a simple list of effects with their seconds, sent to the
/// sign to play on its own in a loop.
class MyShowScreen extends StatefulWidget {
  final WledClient? wled;
  final EngineOpener openEngine;
  final PhotoPicker pickPhoto;

  /// Sign to show instead of reading the board (tests, demo).
  final List<math.Point<double>?>? leds;

  const MyShowScreen({super.key, this.wled, this.openEngine = _openEngine, this.leds, this.pickPhoto = _pickPhoto});

  @override
  State<MyShowScreen> createState() => _MyShowScreenState();
}

class _MyShowScreenState extends State<MyShowScreen> with LangAware, SingleTickerProviderStateMixin {
  List<math.Point<double>?> _leds = demoSign();
  bool _demoSign = true;
  EffectFrames? _frames;
  Map<String, int> _numbers = {};
  List<WledEffect> _boardFx = [];
  List<ShowPiece> _pieces = [];
  late final Ticker _ticker;
  int _frame = 0;
  bool _busy = false;
  String? _liveName;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) {
      final f = (d.inMilliseconds * EffectFrames.frameCount ~/ EffectFrames.loopMs) % EffectFrames.frameCount;
      if (f != _frame && mounted) setState(() => _frame = f);
    });
    unawaited(_start());
  }

  @override
  void dispose() {
    _stopPhotoLive();
    _liveTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = decodePieces(prefs.getString(_piecesKey));
    // Show the saved list before any network read, so a "+" tapped early
    // adds to it instead of replacing it.
    if (mounted) setState(() => _pieces = saved);
    var leds = widget.leds;
    final w = widget.wled;
    if (w != null) {
      try {
        leds ??= (await signFromBoard(w))?.leds;
        _boardFx = await w.effects();
      } on Exception {
        // No sign answer: tiles still play here, only "try on the sign" is off.
      }
    }
    if (!mounted) return;
    setState(() {
      if (leds != null && leds.whereType<math.Point<double>>().isNotEmpty) {
        _leds = leds;
        _demoSign = false;
      }
    });
    final eng = widget.openEngine();
    if (eng == null) return;
    final frames = EffectFrames(eng, _leds);
    final numbers = frames.numbers;
    setState(() {
      _frames = frames;
      _numbers = numbers;
    });
    _ticker.start();
    final order = [
      for (final names in effectCategories.values)
        for (final n in names)
          if (numbers.containsKey(n)) numbers[n]!,
    ];
    await for (final _ in frames.renderAll(order)) {
      if (!mounted) return;
      setState(() {});
    }
  }

  Future<void> _savePieces(List<ShowPiece> p) async {
    setState(() => _pieces = p);
    await (await SharedPreferences.getInstance()).setString(_piecesKey, encodePieces(p));
  }

  int? _boardId(String name) {
    for (final e in _boardFx) {
      if (e.name == name) return e.id;
    }
    return null;
  }

  Future<void> _tryOnSign(String name, [ShowPiece? piece]) async {
    final w = widget.wled, id = _boardId(name);
    if (w == null || id == null) return;
    final p = piece ?? ShowPiece(id, name);
    try {
      // Every PF option, so the sign looks like the tile (WLED keeps the
      // palette and zone of the effect before when only the number is sent).
      await w.setSegment(p.liveSegment(id));
      if (mounted) setState(() => _liveName = name);
    } on Exception catch (e) {
      _snack('${S.of('error')}: $e');
    }
  }

  Timer? _liveTimer;
  ShowPiece? _livePiece;

  /// Settings of piece [i] (speed, brightness...), shown live on the sign.
  Future<void> _editPiece(int i) async {
    if (i < 0 || i >= _pieces.length) return;
    if (_pieces[i].isPhoto) unawaited(_photoOnSign(_pieces[i]));
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) {
          final p = _pieces[i];
          void set(ShowPiece n) {
            setSheet(() {});
            unawaited(_savePieces([..._pieces]..[i] = n));
            if (n.isPhoto) {
              // The live player picks up the new settings on its next frame.
              _photoLive = n;
              return;
            }
            // Throttle: at most one update every 200 ms while dragging,
            // always ending with the latest value.
            _livePiece = n;
            _liveTimer ??= Timer(const Duration(milliseconds: 200), () async {
              final last = _livePiece;
              _livePiece = null;
              if (last != null) await _tryOnSign(last.name, last);
              _liveTimer = null;
              final again = _livePiece;
              if (again != null && mounted) await _tryOnSign(again.name, again);
            });
          }

          Widget slider(String label, int v, int min, ShowPiece Function(int) f) => Row(
            children: [
              SizedBox(width: 110, child: Text(label)),
              Expanded(
                child: Slider(value: v.toDouble(), min: min.toDouble(), max: 255, onChanged: (x) => set(f(x.round()))),
              ),
            ],
          );

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.isPhoto ? tr('Mi imagen', 'My picture') : tileName(p.name),
                    style: Theme.of(c).textTheme.titleLarge,
                  ),
                  Text(
                    widget.wled == null || (p.isPhoto ? _demoSign : _boardId(p.name) == null)
                        ? tr('Se guarda en Mi show.', 'Saved in My show.')
                        : tr(
                            'Lo ves en el letrero mientras lo cambias.',
                            'You see it on the sign while you change it.',
                          ),
                    style: Theme.of(c).textTheme.bodySmall,
                  ),
                  if (p.isPhoto) ..._photoControls(p, set),
                  if (p.isPhoto)
                    slider(tr('Velocidad', 'Speed'), p.speed, 0, (x) => p.copyWith(speed: x))
                  else ...[
                    slider(tr('Velocidad', 'Speed'), p.speed, 0, (x) => p.copyWith(speed: x)),
                    slider(tr('Intensidad', 'Intensity'), p.amount, 0, (x) => p.copyWith(amount: x)),
                  ],
                  slider(tr('Brillo', 'Brightness'), p.bright, minPieceBright, (x) => p.copyWith(bright: x)),
                  if (!p.isPhoto) ...[
                    slider(tr('Cambio de color', 'Colour shift'), p.hue, 0, (x) => p.copyWith(hue: x)),
                    slider(tr('Tamaño', 'Size'), p.size, 0, (x) => p.copyWith(size: x)),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('Espejo', 'Mirror')),
                      value: p.mirror,
                      onChanged: (v) => set(p.copyWith(mirror: v)),
                    ),
                  ],
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Al revés', 'Reverse')),
                    value: p.reverse,
                    onChanged: (v) => set(p.copyWith(reverse: v)),
                  ),
                  TextButton(
                    onPressed: () => set(
                      p.isPhoto
                          ? ShowPiece.photo(p.photo!, seconds: p.seconds)
                          : ShowPiece(p.fx, p.name, seconds: p.seconds),
                    ),
                    child: Text(tr('Volver a lo normal', 'Back to normal')),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (_pieces.isNotEmpty && i < _pieces.length && _pieces[i].isPhoto) _stopPhotoLive();
  }

  /// Motion choice and preview of a photo piece.
  List<Widget> _photoControls(ShowPiece p, void Function(ShowPiece) set) => [
    const SizedBox(height: 8),
    SizedBox(
      height: 120,
      child: _PhotoPreview(frames: _photoFramesOf(p) ?? const [], leds: _leds, reverse: p.reverse),
    ),
    const SizedBox(height: 8),
    Text(tr('Cómo se mueve', 'How it moves')),
    Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final m in PhotoMotion.values)
          ChoiceChip(
            label: Text(motionLabel(m)),
            selected: p.motion == m,
            onSelected: (_) => set(p.copyWith(motion: m)),
          ),
      ],
    ),
    const SizedBox(height: 4),
    Text(
      p.motion == PhotoMotion.still
          ? tr(
              'Quieta: se ve la imagen entera, ajustada al letrero.',
              'Still: the whole picture shows, fitted to the sign.',
            )
          : tr('En movimiento la imagen llena todo el letrero.', 'Moving, the picture fills the whole sign.'),
      style: Theme.of(context).textTheme.bodySmall,
    ),
    OutlinedButton.icon(
      onPressed: () => set(p.copyWith(photo: turnPhoto(p.photo!))),
      icon: const Icon(Icons.rotate_90_degrees_cw_outlined, size: 18),
      label: Text(tr('Girar 90°', 'Turn 90°')),
    ),
  ];

  void _snack(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _add(String name) {
    final fx = _numbers[name] ?? _fallbackNumber(name);
    if (fx == null) return;
    unawaited(_savePieces([..._pieces, ShowPiece(fx, name)]));
    _snack(tr('Agregado a Mi show: ${tileName(name)}', 'Added to My show: ${tileName(name)}'));
  }

  /// Without the engine: the effect's place in the firmware list.
  int? _fallbackNumber(String name) {
    final i = _boardFx.where((e) => e.name.startsWith('PF ') && e.name != 'PF Studio show').toList();
    final k = i.indexWhere((e) => e.name == name);
    return k < 0 ? null : k;
  }

  Future<void> _send() async {
    final w = widget.wled;
    if (w == null || _pieces.isEmpty) return;
    setState(() => _busy = true);
    try {
      final fx = await w.studioFxId();
      if (fx == null) throw Exception(tr('el letrero necesita firmware nuevo', 'the sign needs new firmware'));
      final n = _leds.length;
      final counts = _frames?.zoneLeds ?? [n, n, n];
      // Pictures need the real LED positions (the scan map).
      if (_demoSign && _pieces.any((p) => p.isPhoto)) {
        throw Exception(
          tr(
            'para las imágenes el letrero necesita su mapa: escanéalo primero',
            'pictures need the sign\'s map: scan it first',
          ),
        );
      }
      final bin = phoneShow(_pieces, leds: _leds).encode(zoneLeds: counts);
      if (bin.length > studioMaxShowBytes) {
        throw Exception(
          tr(
            'Mi show es muy grande (${bin.length ~/ 1024} KB, máx. ${studioMaxShowBytes ~/ 1024} KB): quita alguna imagen.',
            'My show is too big (${bin.length ~/ 1024} KB, max ${studioMaxShowBytes ~/ 1024} KB): remove a picture.',
          ),
        );
      }
      await w.sendStudio(bin, fx);
      _snack(
        tr(
          '¡Listo! El letrero repite Mi show solo, también después de un corte de luz.',
          'Done! The sign repeats My show on its own, also after a power cut.',
        ),
      );
    } on Exception catch (e) {
      _snack('${S.of('error')}: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Preview frames of photo pieces, per photo, motion and sign.
  final Map<String, List<Uint8List>> _photoCache = {};

  List<Uint8List>? _photoFramesOf(ShowPiece p, {int frames = EffectFrames.frameCount}) {
    final png = p.photo;
    if (png == null) return null;
    final key = '${identityHashCode(png)}/${p.motion.name}/${identityHashCode(_leds)}/$frames';
    return _photoCache.putIfAbsent(key, () => photoFileFrames(png, _leds, p.motion, frames: frames));
  }

  /// Picture of a list row at this moment (photo or effect).
  Uint8List? _rgbOfPiece(ShowPiece p) {
    if (!p.isPhoto) return _rgbOf(p.name);
    final f = _photoFramesOf(p);
    if (f == null || f.isEmpty) return null;
    final k = _frame % f.length;
    return f[p.reverse ? f.length - 1 - k : k];
  }

  Future<void> _addPhoto() async {
    if (_pieces.where((p) => p.isPhoto).length >= maxPhotoPieces) {
      _snack(tr('Mi show ya tiene $maxPhotoPieces imágenes.', 'My show already has $maxPhotoPieces pictures.'));
      return;
    }
    final Uint8List? bytes;
    try {
      bytes = await widget.pickPhoto();
    } on Exception catch (e) {
      _snack('${S.of('error')}: $e');
      return;
    }
    if (bytes == null || !mounted) return;
    Uint8List? png;
    try {
      // Big camera photos take a moment: off the screen's thread.
      png = await compute(shrinkPhoto, bytes);
    } on Object {
      png = null;
    }
    if (!mounted) return;
    if (png == null) {
      _snack(tr('Ese archivo no es una imagen.', 'That file is not a picture.'));
      return;
    }
    await _savePieces([..._pieces, ShowPiece.photo(png)]);
    if (mounted) await _editPiece(_pieces.length - 1);
  }

  Timer? _photoTimer;
  ShowPiece? _photoLive;
  int _photoStep = 0;

  /// Bumped by every start and stop, so a start still waiting for the
  /// sign can tell it was called off.
  int _photoGen = 0;

  /// Plays a photo piece live on the sign (DDP) while its settings are
  /// open, so the installer sees the motion there.
  Future<void> _photoOnSign(ShowPiece p) async {
    final w = widget.wled;
    if (w == null || _demoSign) return;
    _photoLive = p;
    if (_photoTimer != null) return;
    final gen = ++_photoGen;
    try {
      await w.prepareLive();
    } on Exception catch (e) {
      _snack('${S.of('error')}: $e');
      return;
    }
    // Closed (or opened again) while the sign was answering.
    if (!mounted || gen != _photoGen || _photoTimer != null) return;
    _photoTimer = Timer.periodic(const Duration(milliseconds: 66), (_) {
      final now = _photoLive;
      final f = now == null ? null : _photoFramesOf(now, frames: photoFrameCount);
      if (now == null || f == null || f.isEmpty) return;
      // Same speed as on the board: one round per photoRoundAt(speed) ms.
      final perTick = f.length * 66 / photoRoundAt(now.speed);
      _photoStep++;
      var k = (now.motion == PhotoMotion.still ? 0 : (_photoStep * perTick).floor()) % f.length;
      if (now.reverse) k = f.length - 1 - k;
      final rgb = f[k];
      final dim = Uint8List(rgb.length);
      for (var i = 0; i < rgb.length; i++) {
        dim[i] = rgb[i] * now.bright ~/ 255;
      }
      unawaited(w.stream(dim).catchError((Object _) {}));
    });
  }

  void _stopPhotoLive() {
    _photoGen++;
    _photoTimer?.cancel();
    _photoTimer = null;
    _photoLive = null;
    widget.wled?.release();
  }

  Uint8List? _rgbOf(String name) {
    final fx = _numbers[name];
    final f = fx == null ? null : _frames?.frames[fx];
    return f == null || f.isEmpty ? null : f[_frame % f.length];
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('Efectos y Mi show', 'Effects and My show')),
          bottom: TabBar(
            tabs: [
              Tab(text: tr('Efectos', 'Effects')),
              Tab(text: '${tr('Mi show', 'My show')} (${_pieces.length})'),
            ],
          ),
        ),
        body: TabBarView(children: [_gallery(context), _showList(context)]),
      ),
    );
  }

  Widget _gallery(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final en = S.lang.value == 'en';
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (_demoSign)
          Text(
            tr(
              'Vista con un letrero de ejemplo. Escanea tu letrero para ver los efectos sobre él.',
              'Preview on a sample sign. Scan your sign to see the effects on it.',
            ),
            style: t.bodySmall,
          ),
        if (_frames == null)
          Text(tr('Sin vista animada en este equipo.', 'No animated preview on this device.'), style: t.bodySmall),
        for (final cat in effectCategories.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 6),
            child: Text(en ? effectCategoriesEn[cat.key]! : cat.key, style: t.titleMedium),
          ),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.25,
            children: [for (final name in cat.value) _tile(context, name)],
          ),
        ],
      ],
    );
  }

  Widget _tile(BuildContext context, String name) {
    final live = _liveName == name;
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: live
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: Theme.of(context).colorScheme.primary, width: 3),
            )
          : null,
      child: InkWell(
        onTap: () => _tryOnSign(name),
        child: Column(
          children: [
            Expanded(
              child: DotPreview(leds: _leds, rgb: _rgbOf(name)),
            ),
            Row(
              children: [
                const SizedBox(width: 8),
                if (isSoundEffect(name)) const Icon(Icons.mic, size: 16),
                Expanded(child: Text(tileName(name), overflow: TextOverflow.ellipsis)),
                IconButton(
                  tooltip: tr('Agregar a Mi show', 'Add to My show'),
                  icon: const Icon(Icons.playlist_add),
                  onPressed: () => _add(name),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _showList(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final addPhoto = OutlinedButton.icon(
      icon: const Icon(Icons.add_photo_alternate_outlined),
      label: Text(tr('Agregar mi imagen', 'Add my picture')),
      onPressed: _busy ? null : () => unawaited(_addPhoto()),
    );
    if (_pieces.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Mi show está vacío. En «Efectos» toca + en los efectos que quieras; aquí los ordenas y eliges '
                    'cuántos segundos dura cada uno. También puedes poner una foto o un dibujo tuyo que se mueve '
                    'por el letrero.',
                'My show is empty. In "Effects" tap + on the effects you want; here you put them in order and '
                    'choose how many seconds each one lasts. You can also add a photo or drawing of yours that '
                    'moves over the sign.',
              ),
              style: t.bodyLarge,
            ),
            const SizedBox(height: 16),
            addPhoto,
          ],
        ),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Align(alignment: Alignment.centerLeft, child: addPhoto),
        ),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.all(8),
            itemCount: _pieces.length,
            onReorderItem: (a, b) {
              final l = [..._pieces];
              final p = l.removeAt(a);
              l.insert(b, p);
              unawaited(_savePieces(l));
            },
            itemBuilder: (c, i) {
              final p = _pieces[i];
              return Card(
                key: ValueKey('piece$i-${p.name}'),
                child: ListTile(
                  leading: SizedBox(
                    width: 64,
                    height: 44,
                    child: DotPreview(leds: _leds, rgb: _rgbOfPiece(p)),
                  ),
                  title: Text(
                    '${i + 1}. ${p.isPhoto ? '${tr('Mi imagen', 'My picture')} · ${motionLabel(p.motion)}' : tileName(p.name)}',
                  ),
                  subtitle: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: p.seconds <= minPieceSeconds
                            ? null
                            : () => _setSeconds(i, p.seconds - (p.seconds > 10 ? 5 : 1)),
                      ),
                      Text('${p.seconds} s'),
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: p.seconds >= maxPieceSeconds
                            ? null
                            : () => _setSeconds(i, p.seconds + (p.seconds >= 10 ? 5 : 1)),
                      ),
                    ],
                  ),
                  onTap: () => _editPiece(i),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: tr('Velocidad, brillo…', 'Speed, brightness…'),
                        icon: const Icon(Icons.tune),
                        onPressed: () => _editPiece(i),
                      ),
                      IconButton(
                        tooltip: tr('Quitar', 'Remove'),
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => unawaited(_savePieces([..._pieces]..removeAt(i))),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(child: Text('${tr('Dura', 'Length')} ${showLength(_pieces)} · ${tr('se repite', 'loops')}')),
              FilledButton.icon(
                icon: const Icon(Icons.send),
                label: Text(tr('Enviar al letrero', 'Send to the sign')),
                onPressed: widget.wled == null || _busy ? null : _send,
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _setSeconds(int i, int s) => unawaited(
    _savePieces([..._pieces]..[i] = _pieces[i].copyWith(seconds: s.clamp(minPieceSeconds, maxPieceSeconds))),
  );
}

/// A photo piece moving in its settings sheet (own clock, so it moves
/// while the sheet is open).
class _PhotoPreview extends StatefulWidget {
  final List<Uint8List> frames;
  final List<math.Point<double>?> leds;
  final bool reverse;

  const _PhotoPreview({required this.frames, required this.leds, required this.reverse});

  @override
  State<_PhotoPreview> createState() => _PhotoPreviewState();
}

class _PhotoPreviewState extends State<_PhotoPreview> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  int _k = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) {
      final n = widget.frames.length;
      if (n == 0) return;
      final k = (d.inMilliseconds * n ~/ EffectFrames.loopMs) % n;
      if (k != _k && mounted) setState(() => _k = k);
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.frames;
    if (f.isEmpty) return const SizedBox.shrink();
    final k = _k % f.length;
    return DotPreview(leds: widget.leds, rgb: f[widget.reverse ? f.length - 1 - k : k]);
  }
}
