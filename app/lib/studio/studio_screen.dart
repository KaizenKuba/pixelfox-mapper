import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/engine.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../wled/wled_client.dart';
import 'props.dart';
import 'studio_common.dart';
import 'timeline.dart';

/// Estudio Pixel Fox: Bekonix-style show designer for the PC.
///
/// Left: palette of effects (drawn as colour strips), colours and the
/// installer's own pictures, dragged onto the timeline. Top: live preview
/// of the sign (on the scan photo when there is one) played by the same
/// C++ code as the ESP32. Bottom: tracks (whole sign, logo, text...) with
/// clips. Right: settings of the selected clip. "Send to sign" stores the
/// show on the ESP32, which then plays it on its own, also after a power cut.
class StudioScreen extends StatefulWidget {
  final WledClient? wled;
  const StudioScreen({super.key, this.wled});

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> with SingleTickerProviderStateMixin, LangAware {
  PfEngine? _eng;
  String? _engError;
  StudioProject _p = StudioProject(name: 'Show');
  String? _path;
  List<String> _fxNames = [];
  final Map<int, ui.Image> _fxThumbs = {};
  final Map<String, ui.Image> _imgThumbs = {};

  /// The installer's own picture library, kept on this PC between sessions
  /// (all imported pictures; a project only stores the ones it uses).
  final List<StudioImage> _library = [];
  ui.Image? _photo;
  List<int> _zoneCounts = const [0, 0, 0];
  int _parts = 0;

  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool _playing = false;
  int _pos = 0;
  Uint8List _rgb = Uint8List(0);

  String? _sel;
  double _pps = 30;
  final List<String> _undo = [], _redo = [];
  String _saved = '';

  /// What "saved" compares: the timeline, the pictures and the name.
  String get _dirtyText => '${_stateText()}|${_p.images.map((i) => i.id).join(',')}|${_p.name}';
  bool get _dirty => _dirtyText != _saved;
  String _state = '';
  bool _music = true;
  bool _live = false;
  int _lastLive = 0;
  String? _busy;

  WledClient? get _wled => widget.wled;

  @override
  void initState() {
    super.initState();
    try {
      _eng = PfEngine.open();
      _fxNames = _eng!.effectNames;
    } catch (e) {
      _engError = '$e';
    }
    _example(_p);
    _state = _stateText();
    _saved = _dirtyText;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadLibrary();
      await _loadSign();
    });
  }

  // ------------------------------------------------------------ picture library

  /// %APPDATA%\PixelFox\Biblioteca on Windows, ~/.pixelfox/biblioteca elsewhere.
  static Directory get _libraryDir {
    final env = Platform.environment;
    final base = Platform.isWindows
        ? '${env['APPDATA'] ?? env['USERPROFILE'] ?? '.'}\\PixelFox\\Biblioteca'
        : '${env['HOME'] ?? '.'}/.pixelfox/biblioteca';
    return Directory(base);
  }

  static String _safeName(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9 _\-áéíóúñÁÉÍÓÚÑ]'), '_');

  Future<void> _loadLibrary() async {
    try {
      final dir = _libraryDir;
      if (!dir.existsSync()) return;
      final files = dir.listSync().whereType<File>().where((f) => f.path.toLowerCase().endsWith('.png')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final f in files) {
        final file = f.uri.pathSegments.last.replaceAll('.png', '');
        final cut = file.indexOf('__');
        if (cut < 0) continue;
        final im = StudioImage.decode(file.substring(0, cut), file.substring(cut + 2), await f.readAsBytes());
        if (im == null || _library.any((l) => l.id == im.id)) continue;
        _library.add(im);
        await _imageThumb(im);
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _saveToLibrary(StudioImage im) async {
    try {
      final dir = _libraryDir;
      await dir.create(recursive: true);
      await File('${dir.path}${Platform.pathSeparator}${im.id}__${_safeName(im.name)}.png').writeAsBytes(im.png());
      if (!_library.any((l) => l.id == im.id)) _library.add(im);
    } catch (e) {
      _snack('${S.of('error')}: $e');
    }
  }

  Future<void> _removeFromLibrary(StudioImage im) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('¿Quitar de Mis imágenes?', 'Remove from My pictures?')),
        content: Text(tr('Los shows que ya la usan la conservan.', 'Shows that already use it keep it.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.of('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Quitar', 'Remove'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      for (final f in _libraryDir.listSync().whereType<File>()) {
        if (f.uri.pathSegments.last.startsWith('${im.id}__')) f.deleteSync();
      }
    } catch (_) {}
    setState(() => _library.removeWhere((l) => l.id == im.id));
  }

  /// Pictures shown in the palette: this show's own plus the library.
  List<StudioImage> get _allImages => [
        ..._p.images,
        for (final l in _library)
          if (_p.image(l.id) == null) l,
      ];

  @override
  void dispose() {
    _ticker.dispose();
    if (_live) _wled?.release();
    super.dispose();
  }

  /// A small show to start from, so the timeline is not empty.
  void _example(StudioProject p) {
    int fx(String name) => math.max(0, _fxNames.indexOf(name));
    final all = p.tracks.indexWhere((t) => t.zone == Zone.all);
    final text = p.tracks.indexWhere((t) => t.zone == Zone.text);
    if (all < 0 || text < 0 || _fxNames.isEmpty) return;
    p.clips.addAll([
      StudioClip(id: 'e1', track: all, startMs: 0, durMs: 10000, fx: fx('PF Neon on'), name: 'PF Neon on', fadeOutMs: 800),
      StudioClip(id: 'e2', track: all, startMs: 10000, durMs: 10000, fx: fx('PF Fire'), name: 'PF Fire', fadeInMs: 800, fadeOutMs: 800),
      StudioClip(id: 'e3', track: text, startMs: 12000, durMs: 8000, fx: fx('PF Spell'), name: 'PF Spell', fadeInMs: 500),
    ]);
  }

  // ------------------------------------------------------------ sign map

  Future<void> _loadSign() async {
    setState(() => _busy = tr('Leyendo el letrero...', 'Reading the sign...'));
    try {
      SignMap? map;
      if (_wled != null) map = await _signFromBoard(_wled!);
      map ??= await _demoSign();
      _p.map = map;
      await _applyMap();
    } catch (e) {
      _snack('${S.of('error')}: $e');
      _p.map = await _demoSign();
      await _applyMap();
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<SignMap?> _signFromBoard(WledClient w) async {
    final info = await w.info();
    final text = await w.ledmap();
    var n = info.ledCount;
    final leds = <math.Point<double>?>[];
    if (text != null) {
      final m = LedMap.fromWledJson(text);
      final pos = m.positions();
      if (pos.isNotEmpty) n = math.max(n, pos.keys.reduce(math.max) + 1);
      leds.addAll(List.generate(n, (i) {
        final p = pos[i];
        return p == null ? null : math.Point(p.x.toDouble(), p.y.toDouble());
      }));
    }
    if (leds.whereType<math.Point<double>>().isEmpty) {
      _snack(tr('El letrero no tiene mapa: escanéalo con el teléfono primero.',
          'The sign has no map: scan it with the phone first.'));
      return null;
    }
    var textFrom = 0;
    try {
      textFrom = ((await w.pixelFoxConfig())['textFrom'] as num?)?.toInt() ?? 0;
    } catch (_) {}
    Uint8List? photo;
    List<math.Point<double>?>? photoLeds;
    try {
      final jpg = await w.file('/pfphoto.jpg');
      final spots = await w.file('/pfphoto.json');
      if (jpg != null && spots != null) {
        photo = jpg;
        photoLeds = signPhotoLeds(utf8.decode(spots));
      }
    } catch (_) {}
    return SignMap(leds, textFrom: textFrom, photo: photo, photoLeds: photoLeds);
  }

  Future<SignMap> _demoSign() async {
    final j = jsonDecode(await rootBundle.loadString('assets/fox_map.json')) as Map<String, dynamic>;
    final leds = [
      for (final p in j['leds'] as List) math.Point((p[0] as num).toDouble(), (p[1] as num).toDouble())
    ];
    var textFrom = 0;
    for (final c in j['chains'] as List? ?? const []) {
      if (c['name'] == 'text') textFrom = (c['start'] as num).toInt();
    }
    return SignMap(leds, textFrom: textFrom);
  }

  Future<void> _applyMap() async {
    final e = _eng, map = _p.map;
    if (e == null || map == null) return;
    _parts = e.layout(map.leds, textFrom: map.textFrom);
    _zoneCounts = e.zoneCounts();
    _photo = null;
    if (map.photo != null && map.photoLeds != null) {
      try {
        final codec = await ui.instantiateImageCodec(map.photo!);
        _photo = (await codec.getNextFrame()).image;
      } catch (_) {}
    }
    await _makeThumbs();
    for (final im in _p.images) {
      await _imageThumb(im);
    }
    _reload();
  }

  /// Each effect as a colour strip (rows = LEDs along the strip, columns
  /// = time), like the clips on the timeline.
  Future<void> _makeThumbs() async {
    final e = _eng!;
    _fxThumbs.clear();
    final zones = e.zones();
    final lit = [for (var i = 0; i < e.ledCount; i++) if (zones[i] != 255) i];
    if (lit.isEmpty) return;
    const rows = 24, cols = 72;
    final pick = [for (var r = 0; r < rows; r++) lit[(r * lit.length) ~/ rows]];
    e.audio(on: true, volume: 0.6, bands: List.filled(16, 150));
    for (var fx = 0; fx < _fxNames.length; fx++) {
      final p = StudioProject(
          tracks: [StudioTrack('t', Zone.all)],
          clips: [StudioClip(id: 't', track: 0, startMs: 0, durMs: 6000, fx: fx, name: _fxNames[fx])]);
      e.loadShow(p.encode(zoneLeds: _zoneCounts));
      final px = Uint8List(rows * cols * 4);
      for (var c = 0; c < cols; c++) {
        final rgb = e.render(c * 6000 ~/ cols);
        for (var r = 0; r < rows; r++) {
          final i = pick[r], o = (r * cols + c) * 4;
          px[o] = rgb[i * 3];
          px[o + 1] = rgb[i * 3 + 1];
          px[o + 2] = rgb[i * 3 + 2];
          px[o + 3] = 255;
        }
      }
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(px, cols, rows, ui.PixelFormat.rgba8888, done.complete);
      _fxThumbs[fx] = await done.future;
      if (fx % 6 == 5 && mounted) setState(() {});
    }
  }

  Future<void> _imageThumb(StudioImage im) async {
    final codec = await ui.instantiateImageCodec(im.png());
    _imgThumbs[im.id] = (await codec.getNextFrame()).image;
  }

  // ------------------------------------------------------------ playback

  void _reload() {
    final e = _eng;
    if (e == null || _p.map == null) return;
    e.loadShow(_p.encode(zoneLeds: _zoneCounts));
    _render();
    if (mounted) setState(() {});
  }

  int get _length => math.max(1000, _p.lengthMs);

  void _render() {
    final e = _eng;
    if (e == null || e.ledCount == 0) return;
    if (_music) {
      // Simulated music at 120 BPM, so the sound effects move in the preview.
      final beat = (_pos % 500) / 500;
      final bass = (230 * math.exp(-beat * 5)).round();
      final bands = [
        for (var b = 0; b < 16; b++)
          b < 4 ? bass : (90 + 80 * math.sin(_pos / (180.0 + b * 37) + b)).round().clamp(0, 255)
      ];
      e.audio(on: true, volume: 0.35 + 0.4 * math.exp(-beat * 4), bands: bands, peak: beat < 0.06);
    } else {
      e.audio(on: false);
    }
    _rgb = e.render(_pos);
    if (_live && _wled != null) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - _lastLive >= 33) {
        _lastLive = now;
        _wled!.stream(e.render(_pos, led: true));
      }
    }
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMilliseconds;
    _last = elapsed;
    _pos += dt;
    if (_pos >= _length) _pos %= _length;
    _render();
    setState(() {});
  }

  void _play() {
    if (_playing) {
      _ticker.stop();
    } else {
      _last = Duration.zero;
      _ticker.start();
    }
    setState(() => _playing = !_playing);
  }

  void _seek(int ms) {
    _pos = ms.clamp(0, _length);
    _render();
    setState(() {});
  }

  Future<void> _toggleLive() async {
    final w = _wled;
    if (w == null) return;
    if (_live) {
      w.release();
      setState(() => _live = false);
      return;
    }
    try {
      await w.prepareLive();
      setState(() => _live = true);
    } catch (e) {
      _snack('${S.of('error')}: $e');
    }
  }

  // ------------------------------------------------------------ editing

  String _stateText() => jsonEncode({
        'tracks': [for (final t in _p.tracks) t.toJson()],
        'clips': [for (final c in _p.clips) c.toJson()],
        'tail': _p.tailMs,
      });

  void _applyState(String s) {
    final j = jsonDecode(s) as Map<String, dynamic>;
    _p.tracks
      ..clear()
      ..addAll([for (final t in j['tracks'] as List) StudioTrack.fromJson(t as Map<String, dynamic>)]);
    _p.clips
      ..clear()
      ..addAll([for (final c in j['clips'] as List) StudioClip.fromJson(c as Map<String, dynamic>)]);
    _p.tailMs = (j['tail'] as num?)?.toInt() ?? 0;
    if (_p.clips.every((c) => c.id != _sel)) _sel = null;
  }

  /// One undo step after a finished change.
  void _commit() {
    final s = _stateText();
    if (s != _state) {
      _undo.add(_state);
      if (_undo.length > 100) _undo.removeAt(0);
      _redo.clear();
      _state = s;
    }
    _reload();
  }

  void _undoStep() {
    if (_undo.isEmpty) return;
    _redo.add(_state);
    _state = _undo.removeLast();
    _applyState(_state);
    _reload();
  }

  void _redoStep() {
    if (_redo.isEmpty) return;
    _undo.add(_state);
    _state = _redo.removeLast();
    _applyState(_state);
    _reload();
  }

  StudioClip? get _selected {
    for (final c in _p.clips) {
      if (c.id == _sel) return c;
    }
    return null;
  }

  String _newId() => 'c${DateTime.now().microsecondsSinceEpoch}';

  void _add(PaletteItem item, int track, int ms) {
    if (item.kind == ClipKind.image && _p.image(item.imageId) == null) {
      final lib = _library.where((l) => l.id == item.imageId);
      if (lib.isNotEmpty) _p.images.add(lib.first);
    }
    final c = StudioClip(
      id: _newId(),
      track: track,
      startMs: ms,
      durMs: item.kind == ClipKind.image ? 10000 : 8000,
      kind: item.kind,
      fx: item.fx,
      name: item.name,
      imageId: item.imageId,
      fadeInMs: 500,
      fadeOutMs: 500,
    );
    _p.clips.add(c);
    _sel = c.id;
    _commit();
  }

  /// Tap in the palette: add at the end of the selected clip's track (or
  /// the whole-sign track).
  void _addAtEnd(PaletteItem item) {
    var track = _selected?.track ?? _p.tracks.indexWhere((t) => t.zone == Zone.all);
    if (track < 0) track = 0;
    final end = _p.clips.where((c) => c.track == track).fold(0, (m, c) => math.max(m, c.endMs));
    _add(item, track, end);
  }

  void _delete() {
    final c = _selected;
    if (c == null) return;
    _p.clips.remove(c);
    _sel = null;
    _commit();
  }

  void _duplicate() {
    final c = _selected;
    if (c == null) return;
    final d = c.copy()
      ..id = _newId()
      ..startMs = c.endMs;
    _p.clips.add(d);
    _sel = d.id;
    _commit();
  }

  Future<void> _trackMenu(int t) async {
    final tr0 = _p.tracks[t];
    final name = TextEditingController(text: tr0.name);
    var zone = tr0.zone;
    final r = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(tr('Pista', 'Track')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: InputDecoration(labelText: tr('Nombre', 'Name'))),
            const SizedBox(height: 12),
            SegmentedButton<Zone>(
              segments: [for (final z in Zone.values) ButtonSegment(value: z, label: Text(zoneLabel(z)))],
              selected: {zone},
              onSelectionChanged: (s) => set(() => zone = s.first),
            ),
            const SizedBox(height: 8),
            Text(
                tr('Las pistas de arriba se ven encima de las de abajo.',
                    'Upper tracks are drawn over the lower ones.'),
                style: Theme.of(c).textTheme.bodySmall),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, 'add'), child: Text(tr('Nueva pista', 'New track'))),
            if (_p.tracks.length > 1)
              TextButton(onPressed: () => Navigator.pop(c, 'del'), child: Text(tr('Borrar pista', 'Delete track'))),
            FilledButton(onPressed: () => Navigator.pop(c, 'ok'), child: const Text('OK')),
          ],
        ),
      ),
    );
    if (r == null) return;
    if (r == 'ok') {
      tr0.name = name.text.trim().isEmpty ? tr0.name : name.text.trim();
      tr0.zone = zone;
    } else if (r == 'add') {
      _p.tracks.insert(t, StudioTrack('${tr('Pista', 'Track')} ${_p.tracks.length + 1}', Zone.all));
      for (final c in _p.clips) {
        if (c.track >= t) c.track++;
      }
    } else if (r == 'del') {
      _p.clips.removeWhere((c) => c.track == t);
      _p.tracks.removeAt(t);
      for (final c in _p.clips) {
        if (c.track > t) c.track--;
      }
    }
    _commit();
  }

  // ------------------------------------------------------------ files

  static const _projectType = XTypeGroup(label: 'Pixel Fox Studio', extensions: ['pfstudio']);

  Future<void> _new() async {
    if (!await _okToDrop()) return;
    final map = _p.map;
    setState(() {
      _p = StudioProject(name: 'Show', map: map);
      _example(_p);
      _path = null;
      _undo.clear();
      _redo.clear();
      _sel = null;
      _state = _stateText();
      _saved = _dirtyText;
    });
    _reload();
  }

  Future<bool> _okToDrop() async {
    if (!_dirty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('¿Descartar cambios?', 'Discard changes?')),
        content: Text(tr('El show actual no está guardado.', 'The current show is not saved.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.of('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Descartar', 'Discard'))),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _open() async {
    if (!await _okToDrop()) return;
    final f = await openFile(acceptedTypeGroups: [_projectType]);
    if (f == null) return;
    try {
      final p = StudioProject.fromJsonText(await f.readAsString());
      // A project from another sign keeps its own map; without one, keep ours.
      p.map ??= _p.map;
      setState(() {
        _p = p;
        _path = f.path;
        _undo.clear();
        _redo.clear();
        _sel = null;
        _state = _stateText();
        _saved = _dirtyText;
        _imgThumbs.clear();
      });
      await _applyMap();
      // Pictures of an opened show also go into My pictures.
      for (final im in p.images) {
        if (!_library.any((l) => l.id == im.id)) await _saveToLibrary(im);
      }
    } catch (e) {
      _snack('${S.of('error')}: $e');
    }
  }

  Future<void> _save({bool as = false}) async {
    var path = _path;
    if (path == null || as) {
      final loc = await getSaveLocation(
          suggestedName: '${_p.name}.pfstudio', acceptedTypeGroups: [_projectType]);
      if (loc == null) return;
      path = loc.path.endsWith('.pfstudio') ? loc.path : '${loc.path}.pfstudio';
      _p.name = path.split(RegExp(r'[\\/]')).last.replaceAll('.pfstudio', '');
    }
    await File(path).writeAsString(_p.toJsonText());
    setState(() {
      _path = path;
      _saved = _dirtyText;
    });
    _snack(tr('Guardado: $path', 'Saved: $path'));
  }

  Future<void> _importImage() async {
    final f = await openFile(acceptedTypeGroups: [
      const XTypeGroup(label: 'PNG / BMP / JPG / GIF', extensions: ['png', 'bmp', 'jpg', 'jpeg', 'gif']),
    ]);
    if (f == null) return;
    final bytes = await f.readAsBytes();
    final im = StudioImage.decode('i${DateTime.now().microsecondsSinceEpoch}', f.name.split('.').first, bytes);
    if (im == null) {
      _snack(tr('No se pudo leer la imagen.', 'Could not read the picture.'));
      return;
    }
    await _saveToLibrary(im);
    await _imageThumb(im);
    setState(() {});
    _snack(tr('Imagen guardada en Mis imágenes: arrástrala a una pista.',
        'Picture saved in My pictures: drag it onto a track.'));
  }

  Future<void> _signSettings() async {
    final map = _p.map;
    if (map == null) return;
    final ctl = TextEditingController(text: '${map.textFrom}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Letrero', 'Sign')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${map.length} LEDs · $_parts ${tr('partes', 'parts')}'),
          Text('${tr('Logo', 'Logo')}: ${_zoneCounts[1]} LEDs · ${tr('Texto', 'Text')}: ${_zoneCounts[2]} LEDs'),
          const SizedBox(height: 12),
          TextField(
            controller: ctl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
                labelText: tr('Primer LED del texto (0 = automático)', 'First LED of the text (0 = auto)')),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.of('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok != true) return;
    map.textFrom = int.tryParse(ctl.text.trim()) ?? map.textFrom;
    await _applyMap();
    if (_wled != null) {
      try {
        await _wled!.setTextFrom(map.textFrom);
      } catch (e) {
        _snack('${S.of('error')}: $e');
      }
    }
    setState(() {});
  }

  Future<void> _send() async {
    final w = _wled;
    if (w == null) {
      _snack(tr('Conecta el letrero en la pantalla de inicio primero.', 'Connect the sign on the start screen first.'));
      return;
    }
    if (_p.clips.isEmpty) return;
    final bin = _p.encode(zoneLeds: _zoneCounts);
    if (bin.length > 700 * 1024) {
      _snack(tr('El show es muy grande (${bin.length ~/ 1024} KB, máx. 700 KB): usa imágenes más pequeñas.',
          'The show is too big (${bin.length ~/ 1024} KB, max 700 KB): use smaller pictures.'));
      return;
    }
    setState(() => _busy = tr('Enviando al letrero...', 'Sending to the sign...'));
    try {
      if (_live) {
        w.release();
        _live = false;
      }
      var fx = ((await w.pixelFoxConfig())['studioFx'] as num?)?.toInt() ?? 255;
      if (fx == 255) {
        final list = await w.effects();
        fx = list.firstWhere((e) => e.name == 'PF Studio show', orElse: () => list.first).id;
        if (list.every((e) => e.name != 'PF Studio show')) {
          throw Exception(tr('el ESP32 necesita el firmware 0.9 o más nuevo', 'the ESP32 needs firmware 0.9 or newer'));
        }
      }
      await w.sendStudio(bin, fx);
      _snack(tr('¡Listo! El letrero reproduce el show solo (${bin.length ~/ 1024} KB).',
          'Done! The sign plays the show on its own (${bin.length ~/ 1024} KB).'));
    } catch (e) {
      _snack('${S.of('error')}: $e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  // ------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    if (_eng == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Estudio Pixel Fox')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
                '${tr('El estudio funciona en la versión para PC (Windows).', 'The studio runs in the PC (Windows) version.')}\n\n$_engError',
                textAlign: TextAlign.center),
          ),
        ),
      );
    }
    final sel = _selected;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _play,
        const SingleActivator(LogicalKeyboardKey.delete): _delete,
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undoStep,
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): _redoStep,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyD, control: true): _duplicate,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text('Estudio Pixel Fox · ${_p.name}${_dirty ? ' *' : ''}'),
            actions: [
              IconButton(tooltip: tr('Nuevo', 'New'), icon: const Icon(Icons.note_add_outlined), onPressed: _new),
              IconButton(tooltip: tr('Abrir', 'Open'), icon: const Icon(Icons.folder_open), onPressed: _open),
              IconButton(tooltip: tr('Guardar (Ctrl+S)', 'Save (Ctrl+S)'), icon: const Icon(Icons.save_outlined), onPressed: _save),
              IconButton(tooltip: tr('Guardar como', 'Save as'), icon: const Icon(Icons.save_as_outlined), onPressed: () => _save(as: true)),
              const VerticalDivider(width: 16, indent: 12, endIndent: 12),
              IconButton(tooltip: tr('Deshacer (Ctrl+Z)', 'Undo (Ctrl+Z)'), icon: const Icon(Icons.undo), onPressed: _undo.isEmpty ? null : _undoStep),
              IconButton(tooltip: tr('Rehacer (Ctrl+Y)', 'Redo (Ctrl+Y)'), icon: const Icon(Icons.redo), onPressed: _redo.isEmpty ? null : _redoStep),
              const VerticalDivider(width: 16, indent: 12, endIndent: 12),
              IconButton(tooltip: tr('Letrero', 'Sign'), icon: const Icon(Icons.tune), onPressed: _signSettings),
              TextButton(
                onPressed: () => S.lang.value = S.lang.value == 'es' ? 'en' : 'es',
                child: Text(S.lang.value.toUpperCase()),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                icon: const Icon(Icons.send),
                label: Text(tr('Enviar al letrero', 'Send to sign')),
                onPressed: _busy != null || _wled == null || _p.clips.isEmpty ? null : _send,
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: Column(children: [
            if (_busy != null) const LinearProgressIndicator(),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(width: 230, child: _palette()),
                const VerticalDivider(width: 1),
                Expanded(child: _previewArea()),
                const VerticalDivider(width: 1),
                SizedBox(
                  width: 300,
                  child: sel == null
                      ? _help()
                      : ClipPanel(
                          key: ValueKey(sel.id),
                          project: _p,
                          clip: sel,
                          onChanged: _reload,
                          onCommit: _commit,
                          onDelete: _delete,
                          onDuplicate: _duplicate,
                        ),
                ),
              ]),
            ),
            const Divider(height: 1),
            _transport(),
            Timeline(
              project: _p,
              posMs: _pos,
              pxPerSec: _pps,
              selectedId: _sel,
              fxThumbs: _fxThumbs,
              imageThumbs: _imgThumbs,
              onSelect: (id) => setState(() => _sel = id),
              onSeek: _seek,
              onChanged: _reload,
              onCommit: _commit,
              onDrop: _add,
              onTrackMenu: _trackMenu,
            ),
          ]),
        ),
      ),
    );
  }

  Widget _help() {
    final t = Theme.of(context).textTheme;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(tr('Cómo se usa', 'How to use it'), style: t.titleMedium),
      const SizedBox(height: 8),
      for (final line in [
        tr('1. Arrastra un efecto, un color o una imagen desde la izquierda a una pista.',
            '1. Drag an effect, a colour or a picture from the left onto a track.'),
        tr('2. Mueve el bloque con el ratón; estira sus bordes para cambiar la duración.',
            '2. Move the block with the mouse; drag its edges to change the length.'),
        tr('3. Haz clic en un bloque para cambiar velocidad, colores, aparecer / desaparecer...',
            '3. Click a block to change speed, colours, fade in / out...'),
        tr('4. Las pistas de arriba se ven encima: Texto y Logo sobre Todo el letrero.',
            '4. Upper tracks are drawn on top: Text and Logo over Whole sign.'),
        tr('5. Espacio = reproducir / pausa. Supr = borrar. Ctrl+Z = deshacer.',
            '5. Space = play / pause. Delete = delete. Ctrl+Z = undo.'),
        tr('6. "Enviar al letrero": el ESP32 guarda el show y lo repite solo, también después de un corte de luz.',
            '6. "Send to sign": the ESP32 stores the show and loops it on its own, also after a power cut.'),
        tr('Imágenes PNG/BMP: cada fila = un LED en el orden de la cinta, cada columna = un momento. El programa ajusta el tamaño.',
            'PNG/BMP pictures: each row = one LED in strip order, each column = a moment. The size is adjusted for you.'),
      ])
        Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(line, style: t.bodyMedium)),
    ]);
  }

  Widget _palette() {
    final t = Theme.of(context).textTheme;
    Widget item(PaletteItem it, Widget strip, String label) {
      final tile = Container(
        height: 48,
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFF231E1A),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white10),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: strip),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
          ),
        ]),
      );
      return Draggable<PaletteItem>(
        data: it,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: Material(
          color: Colors.transparent,
          child: Opacity(opacity: 0.85, child: SizedBox(width: 160, height: 44, child: tile)),
        ),
        child: InkWell(onTap: () => _addAtEnd(it), child: tile),
      );
    }

    return ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        child: Text(tr('Efectos', 'Effects'), style: t.titleSmall),
      ),
      for (var fx = 0; fx < _fxNames.length; fx++)
        item(
          PaletteItem(ClipKind.effect, fx: fx, name: _fxNames[fx]),
          _fxThumbs[fx] == null
              ? const ColoredBox(color: Colors.black)
              : RawImage(image: _fxThumbs[fx], fit: BoxFit.fill),
          '${effectLabel(_fxNames[fx])}${isSoundEffect(_fxNames[fx]) ? ' ♪' : ''}',
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
        child: Text(tr('Colores', 'Colours'), style: t.titleSmall),
      ),
      item(
        const PaletteItem(ClipKind.color, name: 'Color'),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFFF7A1E), Color(0xFF1E64FF)]))),
        tr('Color fijo / degradado', 'Plain colour / gradient'),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
        child: Text(tr('Mis imágenes', 'My pictures'), style: t.titleSmall),
      ),
      for (final im in _allImages)
        Stack(children: [
          item(
            PaletteItem(ClipKind.image, name: im.name, imageId: im.id),
            _imgThumbs[im.id] == null
                ? const ColoredBox(color: Colors.black)
                : RawImage(image: _imgThumbs[im.id], fit: BoxFit.fill),
            '${im.name} (${im.width}×${im.height})',
          ),
          if (_library.any((l) => l.id == im.id))
            Positioned(
              right: 2,
              top: 0,
              child: IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                tooltip: tr('Quitar de Mis imágenes', 'Remove from My pictures'),
                icon: const Icon(Icons.close),
                onPressed: () => _removeFromLibrary(im),
              ),
            ),
        ]),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: OutlinedButton.icon(
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(tr('Importar imagen', 'Import picture')),
          onPressed: _importImage,
        ),
      ),
    ]);
  }

  Widget _previewArea() {
    final map = _p.map;
    return Container(
      color: const Color(0xFF0B0908),
      child: map == null
          ? const Center(child: CircularProgressIndicator())
          : CustomPaint(
              painter: _SignPainter(map, _rgb, _photo),
              child: const SizedBox.expand(),
            ),
    );
  }

  Widget _transport() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(children: [
        IconButton(
          tooltip: tr('Al inicio', 'To start'),
          icon: const Icon(Icons.skip_previous),
          onPressed: () => _seek(0),
        ),
        IconButton.filled(
          tooltip: tr('Reproducir / pausa (Espacio)', 'Play / pause (Space)'),
          icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
          onPressed: _play,
        ),
        const SizedBox(width: 12),
        Text('${clock(_pos)} / ${clock(_length)}', style: const TextStyle(fontFeatures: [ui.FontFeature.tabularFigures()])),
        const SizedBox(width: 16),
        FilterChip(
          avatar: const Icon(Icons.music_note, size: 16),
          tooltip: tr(
              'Solo para la vista previa en el PC: mueve los efectos con sonido '
                  '(PF Sound shapes, PF Music heart) como si sonara música a 120 BPM. '
                  'No reproduce audio y no cambia otros efectos. '
                  'En el letrero, esos efectos usan el micrófono.',
              'Preview on the PC only: moves the sound effects (PF Sound shapes, '
                  'PF Music heart) as if music played at 120 BPM. It plays no audio '
                  'and does not change other effects. On the sign these effects use the microphone.'),
          label: Text(tr('Simular música (vista previa)', 'Simulate music (preview)')),
          selected: _music,
          onSelected: (v) => setState(() {
            _music = v;
            _render();
          }),
        ),
        const SizedBox(width: 8),
        if (_wled != null)
          FilterChip(
            avatar: const Icon(Icons.cast, size: 16),
            label: Text(tr('Ver en el letrero en vivo', 'Live on the sign')),
            selected: _live,
            onSelected: (_) => _toggleLive(),
          ),
        const Spacer(),
        const Icon(Icons.zoom_out, size: 18),
        SizedBox(
          width: 160,
          child: Slider(value: _pps, min: 6, max: 120, onChanged: (v) => setState(() => _pps = v)),
        ),
        const Icon(Icons.zoom_in, size: 18),
      ]),
    );
  }
}

/// The sign: LEDs glowing in their colours, on the scan photo when there is one.
class _SignPainter extends CustomPainter {
  final SignMap map;
  final Uint8List rgb;
  final ui.Image? photo;
  _SignPainter(this.map, this.rgb, this.photo);

  @override
  void paint(Canvas canvas, Size size) {
    final usePhoto = photo != null && map.photoLeds != null;
    final pts = usePhoto ? map.photoLeds! : map.leds;
    double minX, minY, maxX, maxY;
    if (usePhoto) {
      minX = 0;
      minY = 0;
      maxX = photo!.width.toDouble();
      maxY = photo!.height.toDouble();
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
      if (!minX.isFinite) return;
      final pad = math.max(maxX - minX, maxY - minY) * 0.04 + 1;
      minX -= pad;
      minY -= pad;
      maxX += pad;
      maxY += pad;
    }
    final w = maxX - minX, h = maxY - minY;
    final s = math.min(size.width / w, size.height / h);
    final ox = (size.width - w * s) / 2, oy = (size.height - h * s) / 2;
    if (usePhoto) {
      canvas.drawImageRect(
        photo!,
        Rect.fromLTWH(0, 0, w, h),
        Rect.fromLTWH(ox, oy, w * s, h * s),
        Paint()..color = const Color(0x55FFFFFF),
      );
    }
    // LED size from the typical spacing.
    var n = 0;
    for (final p in pts) {
      if (p != null) n++;
    }
    final r = math.max(1.5, math.min(7.0, math.sqrt(w * h / math.max(1, n)) * s * 0.22));
    final glow = Paint();
    final dot = Paint();
    final dim = Paint()..color = const Color(0x22FFFFFF);
    for (var i = 0; i < pts.length; i++) {
      final p = pts[i];
      if (p == null) continue;
      final o = Offset(ox + (p.x - minX) * s, oy + (p.y - minY) * s);
      if (i * 3 + 2 >= rgb.length) {
        canvas.drawCircle(o, r * 0.6, dim);
        continue;
      }
      final cr = rgb[i * 3], cg = rgb[i * 3 + 1], cb = rgb[i * 3 + 2];
      if (cr + cg + cb < 6) {
        canvas.drawCircle(o, r * 0.6, dim);
        continue;
      }
      final c = Color.fromARGB(255, cr, cg, cb);
      canvas.drawCircle(o, r * 1.9, glow..color = c.withValues(alpha: 0.2));
      canvas.drawCircle(o, r, dot..color = c);
    }
  }

  @override
  bool shouldRepaint(_SignPainter old) => true;
}
