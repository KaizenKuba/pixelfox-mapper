import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/engine.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../capture/screen_grab.dart';
import '../look.dart';
import '../main.dart' show fox;
import '../strings.dart';
import '../wled/effects.dart';
import '../wled/sign_loader.dart';
import '../screens/find_board_dialog.dart';
import '../screens/sign_health_screen.dart';
import '../wled/wled_client.dart';
import 'picture_import_dialog.dart';
import '../screens/board_led_screen.dart' show BoardLedScreen, micText;
import 'props.dart';
import 'screen_record_dialog.dart';
import 'studio_common.dart';
import 'timeline.dart';
import 'video_export_dialog.dart';
import 'video_record_dialog.dart';

/// Estudio Pixel Fox: show designer for the PC.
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

class _StudioScreenState extends State<StudioScreen>
    with SingleTickerProviderStateMixin, LangAware {
  PfEngine? _eng;
  String? _engError;
  StudioProject _p = StudioProject(
    name: 'Show',
    tracks: StudioProject.startTracks(),
  );
  String? _path;
  List<String> _fxNames = [];
  final Map<int, ui.Image> _fxThumbs = {};
  final Map<String, ui.Image> _imgThumbs = {};

  /// Strips of the designer presets (by preset id) and of the designer
  /// clips on the timeline (by clip id, with the settings they show).
  final Map<String, ui.Image> _presetThumbs = {};
  final Map<String, ui.Image> _designThumbs = {};
  final Map<String, String> _designThumbKeys = {};

  /// Library folder shown in the palette and its search text.
  String _folder = 'efectos';
  String _search = '';

  /// The installer's own picture library, kept on this PC between sessions
  /// (all imported pictures; a project only stores the ones it uses).
  final List<StudioImage> _library = [];
  ui.Image? _photo;
  List<int> _zoneCounts = const [0, 0, 0];

  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool _playing = false;
  int _pos = 0;
  Uint8List _rgb = Uint8List(0);

  /// Relays on at the playhead (bit k = relay k + 1), for the preview.
  int _outputs = 0;

  String? _sel;
  final _trackScroll = ScrollController();
  final _paletteScroll = ScrollController();
  // Last palette tap, so the second tap of a double click adds nothing.
  String? _lastAddKey;
  DateTime _lastAddAt = DateTime(2000);
  static const _doubleClickGap = Duration(milliseconds: 500);

  /// Where Supr, Space, Ctrl+Z... go. Taken back from the search box when a
  /// block is added or picked, so Supr deletes the block and not letters
  /// of the search (Mamfred 30.12).
  final _keysFocus = FocusNode(debugLabel: 'studio keys');
  double _pps = 30;
  final List<String> _undo = [], _redo = [];
  String _saved = '';

  /// What "saved" compares: the timeline, the pictures and the name.
  String get _dirtyText =>
      '${_stateText()}|${_p.images.map((i) => '${i.id}.${_picRev[i.id] ?? 0}').join(',')}|${_p.name}';
  bool get _dirty => _dirtyText != _saved;
  String _state = '';
  bool _music = true;
  bool _live = false;

  /// Id of the clip playing on the sign as its own PF effect ("Probar en el
  /// letrero"), or null.
  String? _tryingId;
  Timer? _tryTimer;

  /// The board's microphone while an effect is tried on the sign.
  String? _tryMic;
  Timer? _tryMicTimer;

  /// The board's effect list (names -> numbers), read once per sign.
  List<WledEffect>? _boardEffects;
  // One change at a time to the board: a busy ESP32 with a big sign hung
  // under a stream of requests (Mamfred 29.12). A change made while one is
  // on its way is sent right after it, only the newest one.
  static const _tryDelay = Duration(milliseconds: 250);
  bool _trySending = false;
  bool _tryPending = false;

  /// Componentes is saving to the board and restarting it.
  bool _componentsBusy = false;

  /// The "Probar" change on its way to the board: stop, send and leaving
  /// wait for it, so it can never land after the show and replace it.
  Future<void>? _tryFlight;
  bool _micReading = false;
  int _lastLive = 0;
  String? _busy;

  /// "Componentes" (the board's strips, matrices and microphone) is shown
  /// instead of the timeline. Both stay alive, so switching keeps the work
  /// (Mamfred 29.12). [_componentsOpened]: built the first time it opens.
  bool _components = false;
  bool _componentsOpened = false;

  /// Editing LED groups (right panel = groups, clicks on the sign pick LEDs).
  bool _groupMode = false;
  String? _selGroup;
  _GroupTool _gtool = _GroupTool.part;
  final List<Offset> _lasso = [];

  /// Snap grid: '0.1' s, '1' s or 'beat' (the show's BPM).
  String _snap = '0.1';

  /// Copied clip (Ctrl+C / Ctrl+V).
  StudioClip? _clipboard;

  /// Starred library items: "fx:PF Fire", "preset:ID", "img:ID".
  final Set<String> _favs = {};

  /// The board the Studio talks to: the start screen's, or another one
  /// found from the Studio ("Conectar", Mamfred 28.12).
  late WledClient? _board = widget.wled;
  WledClient? get _wled => _board;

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
      await _loadSources();
      await _loadMyDesigns();
      await _loadFavs();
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

  /// File-name part of a picture's name: safe characters only, and short,
  /// so a downloaded video's long title does not break the Windows path.
  static String _safeName(String s) {
    final safe = s.replaceAll(RegExp(r'[^A-Za-z0-9 _\-áéíóúñÁÉÍÓÚÑ]'), '_');
    return safe.length > _maxFileName ? safe.substring(0, _maxFileName) : safe;
  }

  static const _maxFileName = 60;

  Future<void> _loadLibrary() async {
    try {
      final dir = _libraryDir;
      if (!dir.existsSync()) return;
      final files =
          dir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.toLowerCase().endsWith('.png'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      for (final f in files) {
        final file = f.path
            .split(RegExp(r'[\\/]'))
            .last
            .replaceAll(RegExp(r'\.png$', caseSensitive: false), '');
        final cut = file.indexOf('__');
        if (cut < 0) continue;
        final im = StudioImage.decode(
          file.substring(0, cut),
          file.substring(cut + 2),
          await f.readAsBytes(),
        );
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
      await File(
        '${dir.path}${Platform.pathSeparator}${im.id}__${_safeName(im.name)}.png',
      ).writeAsBytes(im.png());
      if (!_library.any((l) => l.id == im.id)) _library.add(im);
    } catch (e) {
      _snack('${S.of('error')}: $e');
    }
  }

  /// Picture files and how they are used, so the right panel can change
  /// the mode later (Mamfred 28.12). Kept in Biblioteca/fuentes.
  final Map<String, PictureMode> _picModes = {};

  /// How many times each picture was made again (so the show counts as
  /// changed and asks before closing).
  final Map<String, int> _picRev = {};

  static Directory get _sourcesDir =>
      Directory('${_libraryDir.path}${Platform.pathSeparator}fuentes');

  static File _sourceFile(String id, String ext) =>
      File('${_sourcesDir.path}${Platform.pathSeparator}$id.$ext');

  Future<void> _saveSource(String id, Uint8List file, PictureMode mode) async {
    try {
      await _sourcesDir.create(recursive: true);
      await _sourceFile(id, 'src').writeAsBytes(file);
      await _sourceFile(id, 'json').writeAsString(jsonEncode(mode.toJson()));
      _picModes[id] = mode;
    } on FileSystemException catch (e) {
      _snack('${S.of('error')}: $e');
    }
  }

  Future<void> _loadSources() async {
    final dir = _sourcesDir;
    if (!dir.existsSync()) return;
    try {
      for (final f in dir.listSync().whereType<File>().where(
        (f) => f.path.endsWith('.json'),
      )) {
        try {
          final id = f.uri.pathSegments.last.replaceAll('.json', '');
          final j = jsonDecode(await f.readAsString());
          if (j is Map<String, dynamic>)
            _picModes[id] = PictureMode.fromJson(j);
        } on Object {
          // A broken file: that picture just has no mode to change.
        }
      }
    } on FileSystemException {
      // No folder to read: no picture modes, the Studio still opens.
    }
  }

  /// "Cómo se usa la imagen" in the right panel: the picture is made again
  /// from its file, for every block that uses it.
  Future<void> _changePicture(String id, PictureMode mode) async {
    final old = [
      ..._p.images,
      ..._library,
    ].where((i) => i.id == id).firstOrNull;
    if (old == null) return;
    final Uint8List file;
    try {
      file = await _sourceFile(id, 'src').readAsBytes();
    } on FileSystemException {
      _snack(
        tr(
          'No encuentro el archivo de esta imagen.',
          'The file of this picture is missing.',
        ),
      );
      return;
    }
    final im = makePicture(id, old.name, file, mode, _p.map);
    if (im == null) {
      _snack(tr('No se pudo leer la imagen.', 'Could not read the picture.'));
      return;
    }
    final pi = _p.images.indexWhere((i) => i.id == id);
    if (pi >= 0) _p.images[pi] = im;
    final li = _library.indexWhere((i) => i.id == id);
    if (li >= 0) _library.removeAt(li);
    await _saveToLibrary(im);
    await _saveSource(id, file, mode);
    _picRev[id] = (_picRev[id] ?? 0) + 1;
    await _imageThumb(im);
    // One still frame, or the moving picture's frames.
    for (final c in _p.clips.where(
      (c) => c.kind == ClipKind.image && c.imageId == id,
    )) {
      c.overSign = false;
    }
    _commit();
  }

  /// Pictures taken out of the palette, kept so that Ctrl+Z can bring back
  /// the clips that used them.
  final Map<String, StudioImage> _removedImages = {};

  /// "Quitar" on a picture or recording: off the disk (My pictures) and out
  /// of this show. Clips that use it go too, after asking (Ctrl+Z undoes).
  Future<void> _removeFromLibrary(StudioImage im) async {
    final used = _p.clips
        .where((c) => c.kind == ClipKind.image && c.imageId == im.id)
        .length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('¿Borrar "${im.name}"?', 'Delete "${im.name}"?')),
        content: Text(
          used == 0
              ? tr(
                  'Se borra de Mis imágenes.',
                  'It is deleted from My pictures.',
                )
              : tr(
                  'Se borra de Mis imágenes y se quitan los $used bloques del show que la usan '
                      '(Ctrl+Z los devuelve).',
                  'It is deleted from My pictures and the $used blocks of the show that use it are removed '
                      '(Ctrl+Z brings them back).',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(S.of('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Borrar', 'Delete')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final failed = _deleteLibraryFiles(im.id);
    _removedImages[im.id] = im;
    setState(() {
      _library.removeWhere((l) => l.id == im.id);
      _p.images.removeWhere((l) => l.id == im.id);
      _p.clips.removeWhere(
        (c) => c.kind == ClipKind.image && c.imageId == im.id,
      );
      if (_p.clips.every((c) => c.id != _sel)) _sel = null;
    });
    _commit();
    if (failed != null) _snack('${S.of('error')}: $failed');
  }

  /// Deletes every file of picture [id] in My pictures; the error text, or
  /// null when all went well.
  String? _deleteLibraryFiles(String id) {
    try {
      final dir = _libraryDir;
      if (!dir.existsSync()) return null;
      for (final f in dir.listSync().whereType<File>()) {
        final name = f.path.split(RegExp(r'[\\/]')).last;
        if (name.startsWith('${id}__')) f.deleteSync();
      }
      return null;
    } catch (e) {
      return '$e';
    }
  }

  /// Pictures shown in the palette: this show's own plus the library.
  List<StudioImage> get _allImages => [
    ..._p.images,
    for (final l in _library)
      if (_p.image(l.id) == null) l,
  ];

  // ------------------------------------------------------------ my designs

  /// %APPDATA%\PixelFox\MisEfectos.json (next to the picture library).
  static File get _myDesignsFile => File(
    '${_libraryDir.parent.path}${Platform.pathSeparator}MisEfectos.json',
  );

  Future<void> _loadMyDesigns() async {
    try {
      final f = _myDesignsFile;
      if (!f.existsSync()) return;
      final list = jsonDecode(await f.readAsString()) as List;
      myDesigns.value = [
        for (final j in list)
          if (j is Map) DesignPreset.fromJson(j.cast<String, dynamic>()),
      ];
    } catch (_) {}
  }

  Future<void> _writeMyDesigns() async {
    try {
      final f = _myDesignsFile;
      await f.parent.create(recursive: true);
      await f.writeAsString(
        const JsonEncoder.withIndent(' ')
            .convert([for (final d in myDesigns.value) d.toJson()]),
      );
    } catch (e) {
      _snack('${S.of('error')}: $e');
    }
  }

  Future<void> _saveDesign(StudioClip c) async {
    final ctl = TextEditingController(
      text: designLabel(c) == tr('Diseño', 'Design') ? '' : designLabel(c),
    );
    final name = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('Guardar como mi efecto', 'Save as my effect')),
        content: TextField(
          controller: ctl,
          autofocus: true,
          decoration: InputDecoration(labelText: tr('Nombre', 'Name')),
          onSubmitted: (v) => Navigator.pop(d, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: Text(S.of('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, ctl.text),
            child: Text(tr('Guardar', 'Save')),
          ),
        ],
      ),
    );
    final n = name?.trim() ?? '';
    if (n.isEmpty) return;
    final id = 'm-${DateTime.now().millisecondsSinceEpoch}';
    final preset = DesignPreset.fromClip(c, id, n);
    myDesigns.value = [...myDesigns.value, preset];
    c.name = id;
    await _writeMyDesigns();
    await _presetThumb(preset);
    _commit();
    setState(() => _folder = 'mis');
    _snack(tr('Guardado en Mis efectos: "$n".', 'Saved in My effects: "$n".'));
  }

  static File get _favsFile =>
      File('${_libraryDir.parent.path}${Platform.pathSeparator}Favoritos.json');

  Future<void> _loadFavs() async {
    try {
      final f = _favsFile;
      if (!f.existsSync()) return;
      _favs.addAll([
        for (final v in jsonDecode(await f.readAsString()) as List) '$v',
      ]);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _toggleFav(String key) async {
    setState(() => _favs.contains(key) ? _favs.remove(key) : _favs.add(key));
    try {
      final f = _favsFile;
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(_favs.toList()));
    } catch (_) {}
  }

  Future<void> _removeDesign(DesignPreset d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          tr(
            '¿Quitar "${d.es}" de Mis efectos?',
            'Remove "${d.es}" from My effects?',
          ),
        ),
        content: Text(
          tr(
            'Los shows que ya lo usan lo conservan.',
            'Shows that already use it keep it.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(S.of('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Quitar', 'Remove')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    myDesigns.value = [
      for (final x in myDesigns.value)
        if (x.id != d.id) x,
    ];
    await _writeMyDesigns();
    setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    _trackScroll.dispose();
    _paletteScroll.dispose();
    _keysFocus.dispose();
    _tryTimer?.cancel();
    _tryMicTimer?.cancel();
    if (_live) _wled?.release();
    if (_tryingId != null) {
      _tryingId = null;
      _tryPending = false;
      final w = _wled, f = _tryFlight;
      if (f == null) {
        w?.playStudioShow().ignore();
      } else {
        f.then((_) => w?.playStudioShow()).ignore();
      }
    }
    // A board connected from the Studio is the Studio's own.
    if (!identical(_board, widget.wled)) _board?.close();
    super.dispose();
  }

  /// A small show to start from, so the timeline is not empty.
  void _example(StudioProject p) {
    int fx(String name) => math.max(0, _fxNames.indexOf(name));
    final all = p.tracks.indexWhere(
      (t) => !t.outputs && t.zone == Zone.all && t.group == null,
    );
    if (all < 0 || _fxNames.isEmpty) return;
    p.clips.addAll([
      StudioClip(
        id: 'e1',
        track: all,
        startMs: 0,
        durMs: 10000,
        fx: fx('PF Neon on'),
        name: 'PF Neon on',
        fadeOutMs: 800,
      ),
      StudioClip(
        id: 'e2',
        track: all,
        startMs: 10000,
        durMs: 10000,
        fx: fx('PF Fire'),
        name: 'PF Fire',
        fadeInMs: 800,
        fadeOutMs: 800,
      ),
    ]);
  }

  // ------------------------------------------------------------ sign map

  /// Reads the map (and the board's groups) from the sign. With
  /// [refreshGroups] the groups that came from the board (ids "scan…") are
  /// replaced by the board's current ones, so tracks follow a new layout
  /// from "Placa y LED" or another board; the user's own groups stay.
  Future<void> _loadSign({bool refreshGroups = false}) async {
    setState(() => _busy = tr('Leyendo el letrero...', 'Reading the sign...'));
    try {
      SignMap? map;
      if (_wled != null) map = await _signFromBoard(_wled!);
      map ??= await _demoSign();
      _p.map = map;
      if (_wled != null && (refreshGroups || _p.groups.isEmpty)) {
        // Nothing read (a board still restarting) keeps the groups the show
        // has; read groups replace them without breaking the tracks.
        final g = await groupsFromBoard(_wled!);
        if (g.isNotEmpty) {
          final rename = mergeBoardGroups(_p, g);
          // scan ids are positions: a removed piece's id may now name
          // another piece, so it is dropped, not kept.
          final sel = _selGroup;
          _selGroup = sel == null
              ? null
              : rename[sel] ?? (sel.startsWith('scan') ? null : sel);
          // Old undo steps hold the old pieces' LED numbers, and a copied
          // block its old track number: both could land on the wrong piece.
          _undo.clear();
          _redo.clear();
          _clipboard = null;
          _state = _stateText();
          _snack(
            tr(
              '${g.length} grupos del escaneo por grupos: úsalos en las pistas.',
              '${g.length} groups from the scan by parts: use them on the tracks.',
            ),
          );
        }
      }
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
    final map = await signFromBoard(w);
    if (map == null) {
      _snack(
        tr(
          'El letrero no tiene mapa: escanéalo con el teléfono primero.',
          'The sign has no map: scan it with the phone first.',
        ),
      );
    }
    return map;
  }

  Future<SignMap> _demoSign() async {
    final j = jsonDecode(
      await rootBundle.loadString('assets/fox_map.json'),
    ) as Map<String, dynamic>;
    final leds = [
      for (final p in j['leds'] as List)
        math.Point((p[0] as num).toDouble(), (p[1] as num).toDouble()),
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
    e.layout(map.leds, textFrom: map.textFrom);
    _zoneCounts = e.zoneCounts();
    _ledParts = e.parts();
    _ledZones = e.zones();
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

  /// LEDs drawn as the rows of the strips (spread along the strip).
  List<int> _stripRows() {
    final e = _eng!;
    final zones = e.zones();
    final lit = [
      for (var i = 0; i < e.ledCount; i++)
        if (zones[i] != 255) i,
    ];
    if (lit.isEmpty) return const [];
    const rows = 24;
    return [for (var r = 0; r < rows; r++) lit[(r * lit.length) ~/ rows]];
  }

  /// One clip alone as a colour strip (rows = LEDs along the strip,
  /// columns = time), like the clips on the timeline. Leaves the engine
  /// with that clip loaded: call _reload() after.
  Future<ui.Image?> _strip(
    StudioClip clip, {
    int ms = 6000,
    int cols = 72,
  }) async {
    final e = _eng!;
    final pick = _stripRows();
    if (pick.isEmpty) return null;
    final rows = pick.length;
    final c = clip.copy()
      ..track = 0
      ..startMs = 0
      ..durMs = ms;
    if (c.kind == ClipKind.design) {
      // Show the look itself, not the way in / out.
      c.fadeInMs = 0;
      c.fadeOutMs = 0;
    }
    final p = StudioProject(tracks: [StudioTrack('t', Zone.all)], clips: [c]);
    e.loadShow(p.encode(zoneLeds: _zoneCounts));
    final px = Uint8List(rows * cols * 4);
    for (var col = 0; col < cols; col++) {
      final rgb = e.render(col * ms ~/ cols);
      for (var r = 0; r < rows; r++) {
        final i = pick[r], o = (r * cols + col) * 4;
        px[o] = rgb[i * 3];
        px[o + 1] = rgb[i * 3 + 1];
        px[o + 2] = rgb[i * 3 + 2];
        px[o + 3] = 255;
      }
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      px,
      cols,
      rows,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  Future<void> _makeThumbs() async {
    _fxThumbs.clear();
    if (_stripRows().isEmpty) return;
    _eng!.audio(on: true, volume: 0.6, bands: List.filled(16, 150));
    for (var fx = 0; fx < _fxNames.length; fx++) {
      final im = await _strip(
        StudioClip(
          id: 't',
          track: 0,
          startMs: 0,
          durMs: 6000,
          fx: fx,
          name: _fxNames[fx],
        ),
      );
      if (im != null) _fxThumbs[fx] = im;
      if (fx % 6 == 5 && mounted) setState(() {});
    }
    for (final d in [...designPresets, ...myDesigns.value]) {
      await _presetThumb(d, reload: false);
    }
    if (mounted) setState(() {});
  }

  Future<void> _presetThumb(DesignPreset d, {bool reload = true}) async {
    if (_eng == null) return;
    final c = StudioClip(id: 't', track: 0, startMs: 0, durMs: 6000);
    d.applyTo(c);
    final im = await _strip(c);
    if (im != null) _presetThumbs[d.id] = im;
    if (reload) _reload();
  }

  /// Strips of the designer clips on the timeline, made again when their
  /// settings change.
  Future<void> _refreshDesignThumbs() async {
    if (_eng == null || _stripRows().isEmpty) return;
    var changed = false;
    for (final c in _p.clips) {
      if (c.kind != ClipKind.design || c.design == null) continue;
      final key = jsonEncode({...c.toJson(), 'start': 0, 'track': 0, 'id': ''});
      if (_designThumbKeys[c.id] == key) continue;
      _designThumbKeys[c.id] = key;
      final im = await _strip(c, ms: math.max(500, c.durMs), cols: 96);
      if (im != null) _designThumbs[c.id] = im;
      changed = true;
    }
    if (changed) {
      _eng!.loadShow(_p.encode(zoneLeds: _zoneCounts));
      if (mounted) setState(() {});
    }
  }

  Future<void> _imageThumb(StudioImage im) async {
    final codec = await ui.instantiateImageCodec(im.png());
    _imgThumbs[im.id] = (await codec.getNextFrame()).image;
  }

  // ------------------------------------------------------------ playback

  void _reload() {
    _queueTry();
    final e = _eng;
    if (e == null || _p.map == null) return;
    e.loadShow(_p.encode(zoneLeds: _zoneCounts));
    _render();
    if (mounted) setState(() {});
    _refreshDesignThumbs();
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
          b < 4
              ? bass
              : (90 + 80 * math.sin(_pos / (180.0 + b * 37) + b)).round().clamp(
                  0,
                  255,
                ),
      ];
      e.audio(
        on: true,
        volume: 0.35 + 0.4 * math.exp(-beat * 4),
        bands: bands,
        peak: beat < 0.06,
      );
    } else {
      e.audio(on: false);
    }
    _rgb = e.render(_pos);
    _outputs = e.outputs;
    if (_live && _wled != null) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - _lastLive >= 33) {
        _lastLive = now;
        _wled!.stream(e.render(_pos, led: true));
      }
    }
  }

  /// Exports the show as a video. Frames come from the same player as the
  /// preview; live sending to the sign is paused meanwhile.
  Future<void> _exportVideo() async {
    final map = _p.map;
    if (_eng == null || map == null) {
      _snack(
        tr(
          'Primero carga un letrero (o el demo).',
          'Load a sign (or the demo) first.',
        ),
      );
      return;
    }
    if (_playing) _play();
    final keepPos = _pos;
    final keepLive = _live;
    _live = false;
    try {
      await exportShowVideo(
        context,
        map: map,
        lengthMs: _length,
        name: _p.name,
        frameAt: (ms) {
          _pos = ms % _length;
          _render();
          return _rgb;
        },
      );
    } finally {
      _live = keepLive;
      _pos = keepPos;
      _render();
      if (mounted) setState(() {});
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

  /// "Probar en el letrero": the selected PF effect plays on the sign with
  /// its own microphone, and every change is sent at once. Stopping plays
  /// the saved show again.
  Future<void> _toggleTry(StudioClip c) async {
    final w = _wled;
    if (w == null) return;
    if (_componentsBusy && _tryingId != c.id) {
      _snack(
        tr(
          'La placa se está reiniciando (Componentes): espera unos segundos.',
          'The board is restarting (Componentes): wait a few seconds.',
        ),
      );
      return;
    }
    if (_tryingId == c.id) {
      await _stopTry();
      return;
    }
    try {
      _boardEffects ??= await w.effects();
      if (!mounted) return;
      if (_live) {
        w.release();
        _live = false;
      }
      setState(() {
        _tryingId = c.id;
        _tryMic = null;
      });
      _tryMicTimer?.cancel();
      _tryMicTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _readTryMic(),
      );
      await _sendTry();
    } catch (e) {
      _tryMicTimer?.cancel();
      if (!mounted) return;
      setState(() => _tryingId = null);
      _snack('${S.of('error')}: $e');
    }
  }

  /// Shows what the board's microphone hears while trying, so a sign that
  /// stays dark tells at once if the mic gets no sound (Mamfred 28.12).
  Future<void> _readTryMic() async {
    final w = _wled;
    if (w == null || _tryingId == null || _micReading || _trySending) return;
    _micReading = true;
    try {
      final u = (await w.infoJson())['u'] as Map?;
      if (!mounted || _tryingId == null) return;
      setState(
        () => _tryMic = micText(
          u?['Pixel Fox mic'] as List?,
          u?['Pixel Fox sound in effects'] as List?,
        ),
      );
    } on Exception {
      // Busy board: next tick.
    } finally {
      _micReading = false;
    }
  }

  Future<void> _stopTry() async {
    _tryTimer?.cancel();
    _tryMicTimer?.cancel();
    _tryPending = false;
    if (mounted) {
      setState(() => _tryingId = null);
    } else {
      _tryingId = null;
    }
    await _tryFlight;
    // "Probar" started again meanwhile: leave its effect on the sign.
    if (_tryingId != null) return;
    try {
      await _wled?.playStudioShow();
    } catch (e) {
      _snack('${S.of('error')}: $e');
    }
  }

  void _queueTry() {
    if (_tryingId == null) return;
    _tryTimer?.cancel();
    _tryTimer = Timer(_tryDelay, _sendTry);
  }

  Future<void> _sendTry() async {
    final w = _wled;
    final c = _p.clips.where((x) => x.id == _tryingId).firstOrNull;
    if (w == null) return;
    if (c == null) {
      // The block was deleted (or undone away) while it played on the sign.
      await _stopTry();
      return;
    }
    final fx = _boardEffects?.where((e) => e.name == c.name).firstOrNull;
    if (fx == null) {
      _tryMicTimer?.cancel();
      if (!mounted) return;
      setState(() => _tryingId = null);
      _snack(
        tr(
          'Este letrero no tiene "${c.name}": actualiza su firmware.',
          'This sign has no "${c.name}": update its firmware.',
        ),
      );
      return;
    }
    final seg = tryOnSignSegment(c, fx.id);
    if (seg == null) return;
    if (_trySending) {
      _tryPending = true;
      return;
    }
    _trySending = true;
    final flight = w
        .setSegment(seg)
        .catchError((Object e) => _snack('${S.of('error')}: $e'));
    _tryFlight = flight;
    try {
      await flight;
    } finally {
      _trySending = false;
      if (identical(_tryFlight, flight)) _tryFlight = null;
    }
    if (!mounted) return;
    if (_tryPending && _tryingId != null) {
      _tryPending = false;
      await _sendTry();
    }
  }

  Future<void> _toggleLive() async {
    final w = _wled;
    if (w == null) return;
    if (_componentsBusy && !_live) {
      _snack(
        tr(
          'La placa se está reiniciando (Componentes): espera unos segundos.',
          'The board is restarting (Componentes): wait a few seconds.',
        ),
      );
      return;
    }
    if (_tryingId != null) await _stopTry();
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
    'groups': [for (final g in _p.groups) g.toJson()],
    'tail': _p.tailMs,
    'bpm': _p.bpm,
  });

  void _applyState(String s) {
    final j = jsonDecode(s) as Map<String, dynamic>;
    _p.tracks
      ..clear()
      ..addAll([
        for (final t in j['tracks'] as List)
          StudioTrack.fromJson(t as Map<String, dynamic>),
      ]);
    _p.clips
      ..clear()
      ..addAll([
        for (final c in j['clips'] as List)
          StudioClip.fromJson(c as Map<String, dynamic>),
      ]);
    _p.groups
      ..clear()
      ..addAll([
        for (final g in j['groups'] as List? ?? const [])
          StudioGroup.fromJson(g as Map<String, dynamic>),
      ]);
    _p.tailMs = (j['tail'] as num?)?.toInt() ?? 0;
    _p.bpm = (j['bpm'] as num?)?.toInt() ?? 120;
    if (_p.clips.every((c) => c.id != _sel)) _sel = null;
    if (_p.group(_selGroup) == null) _selGroup = null;
    _restoreRemovedImages();
  }

  /// After Ctrl+Z: a clip whose picture was deleted gets the picture back
  /// (also into My pictures).
  void _restoreRemovedImages() {
    for (final c in _p.clips) {
      final id = c.imageId;
      if (c.kind != ClipKind.image || id == null || _p.image(id) != null)
        continue;
      final im = _removedImages.remove(id);
      if (im == null) continue;
      _p.images.add(im);
      unawaited(_saveToLibrary(im));
    }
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

  void _add(PaletteItem item, int track, int ms, {int? durMs}) {
    // Relays go on the relay track (made when missing); light clips never do.
    if (item.kind == ClipKind.output) {
      track = _p.outputTrack();
    } else if (track >= 0 &&
        track < _p.tracks.length &&
        _p.tracks[track].outputs) {
      track = _p.tracks.indexWhere(
        (t) => !t.outputs && t.zone == Zone.all && t.group == null,
      );
      if (track < 0) track = _p.tracks.indexWhere((t) => !t.outputs);
      if (track < 0) return;
    }
    if (item.kind == ClipKind.image && _p.image(item.imageId) == null) {
      final lib = _library.where((l) => l.id == item.imageId);
      if (lib.isNotEmpty) _p.images.add(lib.first);
    }
    final out = item.kind == ClipKind.output;
    final c = StudioClip(
      id: _newId(),
      track: track,
      startMs: ms,
      durMs:
          durMs ?? (item.kind == ClipKind.image ? 10000 : (out ? 1000 : 8000)),
      kind: item.kind,
      fx: item.fx,
      name: item.name,
      imageId: item.imageId,
      fadeInMs: out ? 0 : 500,
      fadeOutMs: out ? 0 : 500,
      paint: item.kind == ClipKind.paint
          ? List<int>.filled(_p.map?.length ?? 0, 0)
          : null,
    );
    if (item.kind == ClipKind.design) {
      if (item.preset != null) {
        item.preset!.applyTo(c);
      } else {
        c.design = DesignParams(
          colors: [0xFFFF5A00, 0xFF2040FF],
          wave: DesignWave.sine,
          repeat: 20,
        );
        c.direction = ClipDirection.x;
        c.motion = ClipMotion.sawtooth;
        c.rate = 3;
        c.name = 'design';
      }
    }
    _p.clips.add(c);
    _sel = c.id;
    _keysFocus.requestFocus();
    _commit();
    if (c.kind == ClipKind.paint) {
      _seek(c.startMs + math.min(c.durMs ~/ 2, 1000));
      _snack(
        tr(
          'Pinta con el ratón sobre el letrero.',
          'Paint with the mouse on the sign.',
        ),
      );
    }
  }

  /// Tap in the palette: add at the end of the selected clip's track (or
  /// the whole-sign track).
  void _addAtEnd(PaletteItem item) {
    // A double click is two taps: add the effect once, not twice
    // (Mamfred adds with a double click, 30.12).
    final now = DateTime.now();
    final key = '${item.kind.name}:${item.fx}:${item.name}:${item.imageId}';
    if (key == _lastAddKey && now.difference(_lastAddAt) < _doubleClickGap)
      return;
    _lastAddKey = key;
    _lastAddAt = now;
    if (item.kind == ClipKind.output) {
      // A relay starts where the playhead is, over whatever plays there.
      _add(item, _p.outputTrack(), (_pos / 100).round() * 100);
      return;
    }
    var track =
        _selected?.track ??
        _p.tracks.indexWhere(
          (t) => t.zone == Zone.all && t.group == null && !t.outputs,
        );
    if (track < 0 || _p.tracks[track].outputs)
      track = _p.tracks.indexWhere((t) => !t.outputs);
    if (track < 0) track = 0;
    final end = _p.clips
        .where((c) => c.track == track)
        .fold(0, (m, c) => math.max(m, c.endMs));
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

  void _copy() {
    final c = _selected;
    if (c == null) return;
    _clipboard = c.copy();
    _snack(
      tr(
        'Bloque copiado: Ctrl+V lo pega en la posición del cursor.',
        'Block copied: Ctrl+V pastes it at the playhead.',
      ),
    );
  }

  void _paste() {
    final c = _clipboard;
    if (c == null) return;
    var track = _selected?.track ?? c.track;
    if (track >= _p.tracks.length) track = 0;
    if (c.kind == ClipKind.output) track = _p.outputTrack();
    if (c.kind != ClipKind.output && _p.tracks[track].outputs)
      track = c.track.clamp(0, _p.tracks.length - 1);
    final d = c.copy()
      ..id = _newId()
      ..track = track
      ..startMs = (_pos / 100).round() * 100;
    _p.clips.add(d);
    _sel = d.id;
    _commit();
  }

  int get _snapMs => switch (_snap) {
    '1' => 1000,
    'beat' => (60000 / _p.bpm).round(),
    _ => 100,
  };

  /// Second line of a track header: what it lights and how many LEDs.
  String _trackInfo(int t) {
    final tr0 = _p.tracks[t];
    if (tr0.outputs)
      return tr('Relés: humo, luces...', 'Relays: smoke, lights...');
    final g = _p.group(tr0.group);
    if (g != null) return '${tr('Grupo', 'Group')} · ${_p.groupCount(g)} LEDs';
    final n =
        '${_zoneCounts.length > tr0.zone.index ? _zoneCounts[tr0.zone.index] : 0} LEDs';
    return tr0.name == zoneLabel(tr0.zone) ? n : '${zoneLabel(tr0.zone)} · $n';
  }

  Color _trackColor(int t) {
    final tr0 = _p.tracks[t];
    if (tr0.outputs) return const Color(0xFF8E8E93);
    final g = _p.group(tr0.group);
    if (g != null) return Color(g.color);
    return switch (tr0.zone) {
      Zone.text => const Color(0xFFFF9F0A),
      Zone.logo => const Color(0xFFBF5AF2),
      Zone.all => fox,
    };
  }

  Future<void> _trackMenu(int t) async {
    final tr0 = _p.tracks[t];
    final name = TextEditingController(text: tr0.name);
    var zone = tr0.zone;
    // What the track lights: 'all' / 'logo' / 'text' / a group id.
    var target = tr0.group != null && _p.group(tr0.group) != null
        ? tr0.group!
        : zone.name;
    final r = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(tr('Pista', 'Track')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: InputDecoration(labelText: tr('Nombre', 'Name')),
              ),
              const SizedBox(height: 12),
              if (tr0.outputs)
                Text(
                  tr(
                    'Pista de relés: sus bloques encienden salidas en cualquier momento del show.',
                    'Relay track: its blocks switch outputs at any moment of the show.',
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: target,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: tr('Ilumina', 'Lights'),
                  ),
                  items: [
                    for (final z in Zone.values)
                      if (z == Zone.all || z == tr0.zone && tr0.group == null)
                        DropdownMenuItem(
                          value: z.name,
                          child: Text(zoneLabel(z)),
                        ),
                    for (final g in _p.groups)
                      DropdownMenuItem(
                        value: g.id,
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 5,
                              backgroundColor: Color(g.color),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                '${g.name} (${_p.groupCount(g)} LEDs)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  onChanged: (v) => set(() => target = v ?? target),
                ),
              if (!tr0.outputs && _p.groups.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tr(
                      'Crea grupos de LED (cada letra, una figura, un borde...) con el botón "Grupos" arriba o con el escaneo por grupos.',
                      'Make LED groups (each letter, a shape, an outline...) with the "Groups" button at the top or with the scan by groups.',
                    ),
                    style: Theme.of(c).textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'Las pistas de arriba se ven encima de las de abajo.',
                  'Upper tracks are drawn over the lower ones.',
                ),
                style: Theme.of(c).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, 'add'),
              child: Text(tr('Nueva pista', 'New track')),
            ),
            if (_p.tracks.where((x) => !x.outputs).length > 1 || tr0.outputs)
              TextButton(
                onPressed: () => Navigator.pop(c, 'del'),
                child: Text(tr('Borrar pista', 'Delete track')),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(c, 'ok'),
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
    if (r == null) return;
    if (r == 'ok') {
      tr0.name = name.text.trim().isEmpty ? tr0.name : name.text.trim();
      if (!tr0.outputs) {
        final z = Zone.values.where((z) => z.name == target);
        if (z.isNotEmpty) {
          tr0.zone = z.first;
          tr0.group = null;
        } else {
          tr0.zone = Zone.all;
          tr0.group = target;
          final g = _p.group(target);
          if (g != null &&
              (tr0.name.startsWith(tr('Pista', 'Track')) || tr0.name.isEmpty))
            tr0.name = g.name;
        }
      }
    } else if (r == 'add') {
      if (tr0.outputs) t = _p.firstLightTrack;
      _p.tracks.insert(
        t,
        StudioTrack(
          '${tr('Pista', 'Track')} ${_p.tracks.where((x) => !x.outputs).length + 1}',
          Zone.all,
        ),
      );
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

  static const _projectType = XTypeGroup(
    label: 'Pixel Fox Studio',
    extensions: ['pfstudio'],
  );

  Future<void> _new() async {
    if (!await _okToDrop()) return;
    final map = _p.map;
    setState(() {
      _p = StudioProject(
        name: 'Show',
        map: map,
        tracks: StudioProject.startTracks(),
      );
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
        content: Text(
          tr(
            'El show actual no está guardado.',
            'The current show is not saved.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(S.of('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Descartar', 'Discard')),
          ),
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
      // Shows from before v0.12 had relays on the light tracks: move them
      // to the relay track.
      if (p.clips.any(
        (c) => c.kind == ClipKind.output && !p.tracks[c.track].outputs,
      )) {
        final t = p.outputTrack();
        for (final c in p.clips) {
          if (c.kind == ClipKind.output) c.track = t;
        }
      }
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
        suggestedName: '${_p.name}.pfstudio',
        acceptedTypeGroups: [_projectType],
      );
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
    final f = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: 'PNG / BMP / JPG / GIF',
          extensions: ['png', 'bmp', 'jpg', 'jpeg', 'gif'],
        ),
      ],
    );
    if (f == null) return;
    final bytes = await f.readAsBytes();
    if (!mounted) return;
    final id = 'i${DateTime.now().microsecondsSinceEpoch}';
    final name = f.name.split('.').first;
    final isPicture = StudioImage.decode(id, name, bytes) != null;
    final got = isPicture
        ? await showPictureImportDialog(context, id, name, bytes, _p.map)
        : null;
    if (got == null) {
      if (isPicture) return; // cancelled
      _snack(tr('No se pudo leer la imagen.', 'Could not read the picture.'));
      return;
    }
    final im = got.image;
    await _saveToLibrary(im);
    await _saveSource(id, got.file, got.mode);
    await _imageThumb(im);
    setState(() {});
    _snack(
      tr(
        'Imagen guardada en Mis imágenes: arrástrala a una pista.',
        'Picture saved in My pictures: drag it onto a track.',
      ),
    );
  }

  /// "Grabar pantalla": records a part of the screen as a picture clip
  /// (rows = LEDs) and puts it on the timeline with the recorded length.
  Future<void> _recordScreen() => _addRecording(showScreenRecordDialog);

  /// "Abrir video": a part of a video file becomes a picture clip.
  Future<void> _openVideo() => _addRecording(showVideoRecordDialog);

  Future<void> _addRecording(
    Future<(StudioImage, int)?> Function(BuildContext, SignMap) record,
  ) async {
    final map = _p.map;
    if (map == null || map.length == 0) {
      _snack(
        tr(
          'Primero carga el letrero (su mapa) en el Estudio.',
          'Load the sign (its map) in the Studio first.',
        ),
      );
      return;
    }
    final rec = await record(context, map);
    if (rec == null || !mounted) return;
    final (im, ms) = rec;
    await _saveToLibrary(im);
    await _imageThumb(im);
    if (!mounted) return;
    // On a whole-sign track: the rows are all the LEDs of the sign.
    var track = _p.tracks.indexWhere(
      (t) => !t.outputs && t.zone == Zone.all && t.group == null,
    );
    if (track < 0) track = _p.tracks.indexWhere((t) => !t.outputs);
    if (track < 0) return;
    final end = _p.clips
        .where((c) => c.track == track)
        .fold(0, (m, c) => math.max(m, c.endMs));
    _add(
      PaletteItem(ClipKind.image, name: im.name, imageId: im.id),
      track,
      end,
      durMs: ms,
    );
    _snack(
      tr(
        'Grabación guardada en Mis imágenes y puesta en la línea de tiempo.',
        'Recording saved in My pictures and put on the timeline.',
      ),
    );
  }

  Future<void> _signSettings() async {
    final map = _p.map;
    if (map == null) return;
    var w = 0, h = 0;
    for (final p in map.leds) {
      if (p == null) continue;
      w = math.max(w, p.x.round() + 1);
      h = math.max(h, p.y.round() + 1);
    }
    final board = _wled;
    final pick = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Letrero', 'Sign')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              board == null
                  ? tr(
                      'Sin placa: el Estudio muestra un letrero de ejemplo.',
                      'No board: the Studio shows an example sign.',
                    )
                  : '${tr('Placa', 'Board')}: ${board.host}',
            ),
            Text(
              '${map.length} LEDs · ${tr('mapa', 'map')} $w×$h · ${_p.groups.length} ${tr('grupos', 'groups')}',
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'El Estudio lee el mapa de la placa al abrirse. Si cambiaste «Placa y LED», léelo otra vez.',
                'The Studio reads the board map when it opens. If you changed "Board and LEDs", read it again.',
              ),
              style: Theme.of(c).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, 'find'),
            child: Text(tr('Conectar a una placa…', 'Connect to a board…')),
          ),
          if (board != null)
            TextButton(
              onPressed: () => Navigator.pop(c, 'health'),
              child: Text(tr('Salud de la placa', 'Board health')),
            ),
          if (board != null)
            TextButton(
              onPressed: () => Navigator.pop(c, 'reload'),
              child: Text(
                tr('Leer el letrero otra vez', 'Read the sign again'),
              ),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (!mounted || pick == null) return;
    if (pick == 'health' && board != null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SignHealthScreen(wled: board, name: board.host),
        ),
      );
      return;
    }
    if (pick == 'find') {
      final host = await showFindBoardDialog(context);
      if (host == null || !mounted) return;
      // Stop "Probar en el letrero" and live view on the old board first.
      if (_tryingId != null) await _stopTry();
      if (!mounted) return;
      if (_live) _wled?.release();
      final old = _board;
      setState(() {
        _live = false;
        _board = WledClient(host);
        _boardEffects = null;
      });
      if (old != null && !identical(old, widget.wled)) old.close();
    }
    await _loadSign(refreshGroups: true);
  }

  Future<void> _send() async {
    final w = _wled;
    if (w == null) {
      _snack(
        tr(
          'Conecta el letrero en la pantalla de inicio primero.',
          'Connect the sign on the start screen first.',
        ),
      );
      return;
    }
    if (_p.clips.isEmpty) return;
    final bin = _p.encode(zoneLeds: _zoneCounts);
    if (bin.length > studioMaxShowBytes) {
      _snack(
        tr(
          'El show es muy grande (${bin.length ~/ 1024} KB, máx. 700 KB): usa imágenes más pequeñas.',
          'The show is too big (${bin.length ~/ 1024} KB, max 700 KB): use smaller pictures.',
        ),
      );
      return;
    }
    setState(
      () => _busy = tr('Enviando al letrero...', 'Sending to the sign...'),
    );
    try {
      if (_live) {
        w.release();
        _live = false;
      }
      _tryTimer?.cancel();
      _tryMicTimer?.cancel();
      _tryingId = null;
      _tryPending = false;
      await _tryFlight;
      var fx = ((await w.pixelFoxConfig())['studioFx'] as num?)?.toInt() ?? 255;
      if (fx == 255) {
        final list = await w.effects();
        fx = list
            .firstWhere(
              (e) => e.name == 'PF Studio show',
              orElse: () => list.first,
            )
            .id;
        if (list.every((e) => e.name != 'PF Studio show')) {
          throw Exception(
            tr(
              'el ESP32 necesita el firmware 0.9 o más nuevo',
              'the ESP32 needs firmware 0.9 or newer',
            ),
          );
        }
      }
      await w.sendStudio(bin, fx);
      if (!mounted) return;
      setState(
        () => _busy = tr('Revisando la placa...', 'Checking the board...'),
      );
      final text = await _afterSend(w, bin.length);
      if (mounted) _snack(text);
    } catch (e) {
      _snack('${S.of('error')}: $e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// After "Enviar al letrero": is the board still answering, and how much
  /// memory did it have left? Says it plainly instead of a sign that just
  /// stops (Mamfred 29.12, the fox and the tree on one board).
  Future<String> _afterSend(WledClient w, int bytes) async {
    // Watch the board for a while, not only the first answer: a board that
    // runs out of memory often stops a few seconds after the new show starts.
    BoardRecord? last;
    int? lowest;
    var lastOk = false, restarted = false;
    final start = DateTime.now();
    for (var i = 0; i < _afterSendTries && mounted; i++) {
      await Future<void>.delayed(_afterSendWait);
      try {
        final info = await w.infoJson();
        lastOk = true;
        final up = (info['uptime'] as num?)?.toInt();
        if (up != null && up < DateTime.now().difference(start).inSeconds)
          restarted = true;
        final r = BoardRecord.fromInfo(info);
        if (r != null) {
          last = r;
          lowest = lowest == null ? r.lowestKb : math.min(lowest, r.lowestKb);
        }
      } on Exception {
        // Busy or restarting: ask again.
        lastOk = false;
      }
    }
    final kb = (bytes + 1023) ~/ 1024;
    if (!lastOk && !restarted) {
      return tr(
        'La placa no responde después de enviar. Mira si las luces siguen moviéndose, desenchúfala 10 segundos '
            'y después abre «Letrero > Salud de la placa» y mándame una foto.',
        'The board does not answer after sending. Check whether the lights still move, unplug it for 10 seconds, '
            'then open "Sign > Board health" and send me a photo.',
      );
    }
    if (restarted) {
      return [
        tr(
          'La placa se reinició sola justo después de recibir el show.',
          'The board restarted by itself right after the show arrived.',
        ),
        ?last?.restartText(S.lang.value == 'es'),
        tr(
          'Abre «Letrero > Salud de la placa» y mándame una foto.',
          'Open "Sign > Board health" and send me a photo.',
        ),
      ].join(' ');
    }
    final done = tr(
      '¡Listo! El letrero reproduce el show solo ($kb KB).',
      'Done! The sign plays the show on its own ($kb KB).',
    );
    if (last == null || lowest == null) return done;
    return [
      done,
      tr(
        'Memoria de la placa: ${last.freeKb} KB (mínimo $lowest KB).',
        'Board memory: ${last.freeKb} KB (lowest $lowest KB).',
      ),
      if (lowest < _lowMemoryKb)
        tr(
          'Poca memoria: si el letrero se detiene, usa menos LED en esta placa o una ESP32-S3.',
          'Low memory: if the sign stops, use fewer LEDs on this board or an ESP32-S3.',
        ),
    ].join(' ');
  }

  static const _afterSendTries = 7;
  static const _afterSendWait = Duration(seconds: 2);
  static const _lowMemoryKb = 20;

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
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    final sel = _selected;
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final map = _p.map;
    Widget tool(String tip, IconData icon, VoidCallback? f) => IconButton(
      tooltip: tip,
      icon: Icon(icon, size: 20),
      onPressed: f,
      color: cs.onSurfaceVariant,
    );
    return CallbackShortcuts(
      // In "Componentes" the keys belong to its fields, never to a block
      // of the timeline that can't be seen.
      bindings: _components
          ? const <ShortcutActivator, VoidCallback>{}
          : {
              const SingleActivator(LogicalKeyboardKey.space): _play,
              const SingleActivator(LogicalKeyboardKey.delete): _delete,
              const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
                  _undoStep,
              const SingleActivator(LogicalKeyboardKey.keyY, control: true):
                  _redoStep,
              const SingleActivator(LogicalKeyboardKey.keyS, control: true):
                  _save,
              const SingleActivator(LogicalKeyboardKey.keyD, control: true):
                  _duplicate,
              const SingleActivator(LogicalKeyboardKey.keyC, control: true):
                  _copy,
              const SingleActivator(LogicalKeyboardKey.keyV, control: true):
                  _paste,
            },
      child: Focus(
        focusNode: _keysFocus,
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            toolbarHeight: 52,
            titleSpacing: 16,
            title: Row(
              children: [
                Text(
                  '$appName Estudio',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 14),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: [
                    ButtonSegment(
                      value: true,
                      icon: const Icon(Icons.memory, size: 18),
                      label: Text(tr('Componentes', 'Components')),
                      tooltip: tr(
                        'Cintas, matrices, micrófono y relés de la placa',
                        "The board's strips, matrices, microphone and relays",
                      ),
                    ),
                    ButtonSegment(
                      value: false,
                      icon: const Icon(Icons.view_timeline_outlined, size: 18),
                      label: Text(tr('Timeline', 'Timeline')),
                    ),
                  ],
                  selected: {_components},
                  onSelectionChanged: (v) => _showComponents(v.first),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    '${_p.name}.pfstudio${_dirty ? ' •' : ''}',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              PopupMenuButton<String>(
                tooltip: tr('Archivo', 'File'),
                icon: Icon(Icons.folder_outlined, color: cs.onSurfaceVariant),
                onSelected: (v) => switch (v) {
                  'new' => _new(),
                  'open' => _open(),
                  'save' => _save(),
                  'video' => _exportVideo(),
                  _ => _save(as: true),
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'new',
                    child: Text(tr('Nuevo show', 'New show')),
                  ),
                  PopupMenuItem(
                    value: 'open',
                    child: Text(tr('Abrir...', 'Open...')),
                  ),
                  PopupMenuItem(
                    value: 'save',
                    child: Text(tr('Guardar  (Ctrl+S)', 'Save  (Ctrl+S)')),
                  ),
                  PopupMenuItem(
                    value: 'saveas',
                    child: Text(tr('Guardar como...', 'Save as...')),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'video',
                    child: Text(
                      tr(
                        'Exportar video (GIF / MP4)...',
                        'Export video (GIF / MP4)...',
                      ),
                    ),
                  ),
                ],
              ),
              tool(
                tr('Deshacer (Ctrl+Z)', 'Undo (Ctrl+Z)'),
                Icons.undo,
                _undo.isEmpty ? null : _undoStep,
              ),
              tool(
                tr('Rehacer (Ctrl+Y)', 'Redo (Ctrl+Y)'),
                Icons.redo,
                _redo.isEmpty ? null : _redoStep,
              ),
              const SizedBox(width: 8),
              FilterChip(
                avatar: Icon(
                  Icons.workspaces_outline,
                  size: 16,
                  color: _groupMode ? Colors.white : cs.onSurfaceVariant,
                ),
                label: Text(
                  '${tr('Grupos', 'Groups')}${_p.groups.isEmpty ? '' : ' · ${_p.groups.length}'}',
                ),
                selected: _groupMode,
                showCheckmark: false,
                selectedColor: fox,
                labelStyle: TextStyle(color: _groupMode ? Colors.white : null),
                onSelected: (v) => setState(() {
                  _groupMode = v;
                  if (v && _selGroup == null && _p.groups.isNotEmpty)
                    _selGroup = _p.groups.first.id;
                }),
              ),
              const SizedBox(width: 8),
              if (map != null)
                Tooltip(
                  message: tr('Ajustes del letrero', 'Sign settings'),
                  child: ActionChip(
                    avatar: Icon(
                      Icons.circle,
                      size: 10,
                      color: _wled != null
                          ? const Color(0xFF34C759)
                          : cs.outline,
                    ),
                    label: Text(
                      _wled != null
                          ? '${tr('Letrero', 'Sign')} · ${map.length} LEDs'
                          : '${tr('Demo', 'Demo')} · ${map.length} LEDs',
                    ),
                    onPressed: _signSettings,
                  ),
                ),
              tool(
                dark
                    ? tr('Modo claro', 'Light mode')
                    : tr('Modo oscuro', 'Dark mode'),
                dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                () => setDark(!dark),
              ),
              TextButton(
                onPressed: () =>
                    S.lang.value = S.lang.value == 'es' ? 'en' : 'es',
                child: Text(S.lang.value.toUpperCase()),
              ),
              const SizedBox(width: 4),
              FilledButton.icon(
                icon: const Icon(Icons.send, size: 18),
                label: Text(tr('Enviar al letrero', 'Send to sign')),
                onPressed:
                    _busy != null ||
                        _components ||
                        _componentsBusy ||
                        _wled == null ||
                        _p.clips.isEmpty
                    ? null
                    : _send,
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: IndexedStack(
            index: _components ? 1 : 0,
            sizing: StackFit.expand,
            children: [
              Column(
                children: [
                  if (_busy != null)
                    const LinearProgressIndicator(minHeight: 2),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          width: 300,
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerLow,
                            border: Border(
                              right: BorderSide(color: cs.outlineVariant),
                            ),
                          ),
                          child: _palette(),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Expanded(child: _previewArea()),
                              _transport(),
                            ],
                          ),
                        ),
                        Container(
                          width: 320,
                          decoration: BoxDecoration(
                            color: cs.surface,
                            border: Border(
                              left: BorderSide(color: cs.outlineVariant),
                            ),
                          ),
                          child: _groupMode
                              ? _groupPanel()
                              : sel == null
                              ? _help()
                              : ClipPanel(
                                  key: ValueKey(sel.id),
                                  project: _p,
                                  clip: sel,
                                  onChanged: _reload,
                                  onCommit: _commit,
                                  onDelete: _delete,
                                  onDuplicate: _duplicate,
                                  onSaveDesign: () => _saveDesign(sel),
                                  onTryOnSign:
                                      _wled != null &&
                                          sel.kind == ClipKind.effect &&
                                          sel.name.startsWith('PF ')
                                      ? () => _toggleTry(sel)
                                      : null,
                                  tryingOnSign: _tryingId == sel.id,
                                  boardMic: _tryMic,
                                  pictureMode: sel.kind == ClipKind.image
                                      ? _picModes[sel.imageId]
                                      : null,
                                  pictureOverSign:
                                      _p.map?.leds.any((l) => l != null) ??
                                      false,
                                  onPictureMode: (m) =>
                                      _changePicture(sel.imageId ?? '', m),
                                ),
                        ),
                      ],
                    ),
                  ),
                  Container(height: 1, color: cs.outlineVariant),
                  // Many tracks scroll, so the library and the preview keep room.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: math.max(
                        220.0,
                        MediaQuery.sizeOf(context).height * 0.36,
                      ),
                    ),
                    // A bar that always shows, so it is clear more tracks
                    // are below (Mamfred 30.12).
                    child: Scrollbar(
                      controller: _trackScroll,
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                        controller: _trackScroll,
                        child: Timeline(
                          project: _p,
                          posMs: _pos,
                          pxPerSec: _pps,
                          selectedId: _sel,
                          fxThumbs: _fxThumbs,
                          imageThumbs: _imgThumbs,
                          designThumbs: _designThumbs,
                          onSelect: (id) => setState(() {
                            _sel = id;
                            if (id != null) _groupMode = false;
                            _keysFocus.requestFocus();
                          }),
                          onSeek: _seek,
                          onChanged: _reload,
                          onCommit: _commit,
                          onDrop: _add,
                          onTrackMenu: _trackMenu,
                          snapMs: _snapMs,
                          trackInfo: _trackInfo,
                          trackColor: _trackColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              _componentsOpened ? _componentsView() : const SizedBox.shrink(),
            ],
          ),
        ),
      ),
    );
  }

  /// "Componentes": the board's outputs, strips, matrices, microphone and
  /// relays, without leaving the Studio. After a confirmed save the new map
  /// is read; the tracks and blocks stay.
  Widget _componentsView() {
    final w = _wled;
    if (w == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                tr(
                  'Conecta una placa para ver y cambiar sus cintas, matrices y micrófono.',
                  'Connect a board to see and change its strips, matrices and microphone.',
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: _signSettings,
              icon: const Icon(Icons.wifi_find),
              label: Text(tr('Conectar a una placa…', 'Connect to a board…')),
            ),
          ],
        ),
      );
    }
    return BoardLedScreen(
      key: ValueKey('components-${w.host}'),
      wled: w,
      embedded: true,
      active: _components,
      onBusy: (b) {
        if (mounted) setState(() => _componentsBusy = b);
      },
      onSaved: () => _loadSign(refreshGroups: true),
    );
  }

  Future<void> _showComponents(bool on) async {
    if (on == _components) return;
    if (on) {
      // The board restarts when components are saved: stop sending to it.
      if (_tryingId != null) await _stopTry();
      if (_live) {
        _wled?.release();
        _live = false;
      }
      if (_playing) _play();
    }
    if (!mounted) return;
    setState(() {
      _components = on;
      _componentsOpened = _componentsOpened || on;
    });
  }

  Widget _help() {
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(tr('Cómo se usa', 'How to use it'), style: t.titleMedium),
        const SizedBox(height: 8),
        for (final line in [
          tr(
            '1. Arrastra un efecto, un color o una imagen desde la izquierda a una pista.',
            '1. Drag an effect, a colour or a picture from the left onto a track.',
          ),
          tr(
            '2. Mueve el bloque con el ratón; estira sus bordes para cambiar la duración.',
            '2. Move the block with the mouse; drag its edges to change the length.',
          ),
          tr(
            '3. Haz clic en un bloque para cambiar velocidad, colores, aparecer / desaparecer...',
            '3. Click a block to change speed, colours, fade in / out...',
          ),
          tr(
            '4. Cada pista ilumina un grupo de LED que tú eliges (clic en el nombre de la pista). Las pistas de arriba se ven encima.',
            '4. Each track lights an LED group you choose (click the track name). Upper tracks are drawn on top.',
          ),
          tr(
            '5. Espacio = reproducir / pausa. Supr = borrar. Ctrl+Z = deshacer.',
            '5. Space = play / pause. Delete = delete. Ctrl+Z = undo.',
          ),
          tr(
            '6. "Enviar al letrero": el ESP32 guarda el show y lo repite solo, también después de un corte de luz.',
            '6. "Send to sign": the ESP32 stores the show and loops it on its own, also after a power cut.',
          ),
          tr(
            'Imágenes PNG/BMP: cada fila = un LED en el orden de la cinta, cada columna = un momento. El programa ajusta el tamaño.',
            'PNG/BMP pictures: each row = one LED in strip order, each column = a moment. The size is adjusted for you.',
          ),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(line, style: t.bodyMedium),
          ),
      ],
    );
  }

  Widget _palette() {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    Widget item(
      PaletteItem it,
      Widget strip,
      String label, {
      String? fav,
      VoidCallback? onRemove,
      String? removeTip,
    }) {
      final starred = fav != null && _favs.contains(fav);
      final tile = Container(
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: cs.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: strip),
            SizedBox(
              height: 24,
              child: Row(
                children: [
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodySmall?.copyWith(fontSize: 11.5),
                    ),
                  ),
                  if (fav != null)
                    InkWell(
                      onTap: () => _toggleFav(fav),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(
                          starred
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          size: 16,
                          color: starred ? const Color(0xFFFFB800) : cs.outline,
                        ),
                      ),
                    ),
                  if (onRemove != null)
                    Tooltip(
                      message: removeTip ?? '',
                      child: InkWell(
                        onTap: onRemove,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(Icons.close, size: 14, color: cs.outline),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
      return Draggable<PaletteItem>(
        data: it,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: Material(
          color: Colors.transparent,
          child: Opacity(
            opacity: 0.9,
            child: SizedBox(width: 130, height: 62, child: tile),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => _addAtEnd(it),
          child: tile,
        ),
      );
    }

    final es = S.lang.value == 'es';
    final q = _search.trim().toLowerCase();
    bool match(String name) => q.isEmpty || name.toLowerCase().contains(q);
    Widget strip(ui.Image? im) => im == null
        ? const ColoredBox(color: Colors.black)
        : RawImage(image: im, fit: BoxFit.fill);

    Widget fxTile(int fx) => item(
      PaletteItem(ClipKind.effect, fx: fx, name: _fxNames[fx]),
      strip(_fxThumbs[fx]),
      '${effectLabel(_fxNames[fx])}${isSoundEffect(_fxNames[fx]) ? ' ♪' : ''}',
      fav: 'fx:${_fxNames[fx]}',
    );
    Widget presetTile(DesignPreset d, {bool mine = false}) => item(
      PaletteItem(ClipKind.design, name: d.id, preset: d),
      strip(_presetThumbs[d.id]),
      d.name(es),
      fav: 'preset:${d.id}',
      onRemove: mine ? () => _removeDesign(d) : null,
      removeTip: tr('Quitar de Mis efectos', 'Remove from My effects'),
    );
    Widget imageTile(StudioImage im) => item(
      PaletteItem(ClipKind.image, name: im.name, imageId: im.id),
      strip(_imgThumbs[im.id]),
      im.name,
      fav: 'img:${im.id}',
      onRemove: () => _removeFromLibrary(im),
      removeTip: tr('Borrar de Mis imágenes', 'Delete from My pictures'),
    );
    Widget relayTile() => item(
      const PaletteItem(ClipKind.output, fx: 0, name: 'Relay 1'),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFFFC400), Color(0xFFFF9500)],
          ),
        ),
      ),
      tr('Relé', 'Relay'),
    );
    final allPresets = [...designPresets, ...myDesigns.value];

    final folders = <(String, String, IconData, int)>[
      (
        'fav',
        tr('Favoritos', 'Favourites'),
        Icons.star_outline_rounded,
        _favs.length,
      ),
      (
        'pf',
        tr('Efectos Pixel Fox', 'Pixel Fox effects'),
        Icons.auto_awesome_outlined,
        _fxNames.length,
      ),
      (
        'sonido',
        tr('Música y sonido', 'Music and sound'),
        Icons.graphic_eq,
        _fxNames.where(isSoundEffect).length,
      ),
      (
        'colores',
        presetFolderName('colores', es),
        Icons.palette_outlined,
        designPresets.where((d) => d.folder == 'colores').length + 1,
      ),
      (
        'efectos',
        presetFolderName('efectos', es),
        Icons.waves_outlined,
        designPresets.where((d) => d.folder == 'efectos').length,
      ),
      (
        'ocasiones',
        presetFolderName('ocasiones', es),
        Icons.celebration_outlined,
        designPresets.where((d) => d.folder == 'ocasiones').length,
      ),
      (
        'mis',
        presetFolderName('mis', es),
        Icons.bookmark_outline,
        myDesigns.value.length,
      ),
      (
        'imagenes',
        tr('Mis imágenes', 'My pictures'),
        Icons.image_outlined,
        _allImages.length,
      ),
      (
        'mas',
        tr('Pintura y relés', 'Painting and relays'),
        Icons.power_outlined,
        2,
      ),
    ];

    final folderTiles = <Widget>[
      if (_folder == 'fav') ...[
        for (var fx = 0; fx < _fxNames.length; fx++)
          if (_favs.contains('fx:${_fxNames[fx]}') &&
              match(effectLabel(_fxNames[fx])))
            fxTile(fx),
        for (final d in allPresets)
          if (_favs.contains('preset:${d.id}') && match(d.name(es)))
            presetTile(d),
        for (final im in _allImages)
          if (_favs.contains('img:${im.id}') && match(im.name)) imageTile(im),
      ],
      if (_folder == 'pf')
        for (var fx = 0; fx < _fxNames.length; fx++)
          if (match(effectLabel(_fxNames[fx]))) fxTile(fx),
      if (_folder == 'sonido')
        for (var fx = 0; fx < _fxNames.length; fx++)
          if (isSoundEffect(_fxNames[fx]) && match(effectLabel(_fxNames[fx])))
            fxTile(fx),
      if (_folder == 'colores') ...[
        if (match(tr('Color fijo / degradado', 'Plain colour / gradient')))
          item(
            const PaletteItem(ClipKind.color, name: 'Color'),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFFF7A1E), Color(0xFF1E64FF)],
                ),
              ),
            ),
            tr('Color fijo / degradado', 'Plain colour / gradient'),
          ),
        for (final d in designPresets.where((d) => d.folder == 'colores'))
          if (match(d.name(es))) presetTile(d),
      ],
      if (_folder == 'efectos' || _folder == 'ocasiones')
        for (final d in designPresets.where((d) => d.folder == _folder))
          if (match(d.name(es))) presetTile(d),
      if (_folder == 'mis')
        for (final d in myDesigns.value)
          if (match(d.name(es))) presetTile(d, mine: true),
      if (_folder == 'imagenes')
        for (final im in _allImages)
          if (match(im.name)) imageTile(im),
      if (_folder == 'mas') ...[
        item(
          const PaletteItem(ClipKind.paint, name: 'Paint'),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFFFF2020),
                  Color(0xFF000000),
                  Color(0xFF20FF40),
                  Color(0xFF000000),
                  Color(0xFF2060FF),
                ],
                stops: [0.2, 0.3, 0.5, 0.7, 0.8],
              ),
            ),
          ),
          tr('Pintura a mano', 'Hand painting'),
        ),
        // One relay tile: the output is chosen on the right (Mamfred 30.12).
        relayTile(),
      ],
    ];

    // Searching looks in the whole library, not only in the open folder
    // (Mamfred 29.12).
    final tiles = q.isEmpty
        ? folderTiles
        : <Widget>[
            for (var fx = 0; fx < _fxNames.length; fx++)
              if (match(effectLabel(_fxNames[fx])) || match(_fxNames[fx]))
                fxTile(fx),
            for (final d in designPresets)
              if (match(d.name(es))) presetTile(d),
            for (final d in myDesigns.value)
              if (match(d.name(es))) presetTile(d, mine: true),
            for (final im in _allImages)
              if (match(im.name)) imageTile(im),
            if (match(tr('Pintura a mano', 'Hand painting')))
              item(
                const PaletteItem(ClipKind.paint, name: 'Paint'),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0xFFFF2020),
                        Color(0xFF000000),
                        Color(0xFF20FF40),
                        Color(0xFF000000),
                        Color(0xFF2060FF),
                      ],
                      stops: [0.2, 0.3, 0.5, 0.7, 0.8],
                    ),
                  ),
                ),
                tr('Pintura a mano', 'Hand painting'),
              ),
            if (match(tr('Color fijo / degradado', 'Plain colour / gradient')))
              item(
                const PaletteItem(ClipKind.color, name: 'Color'),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFFFF7A1E), Color(0xFF1E64FF)],
                    ),
                  ),
                ),
                tr('Color fijo / degradado', 'Plain colour / gradient'),
              ),
            if (match(tr('Relé', 'Relay'))) relayTile(),
          ];

    final hint = q.isNotEmpty
        ? tr(
            'Resultados en toda la biblioteca.',
            'Results from the whole library.',
          )
        : switch (_folder) {
            'fav' => tr(
              'Marca con ★ los efectos que más usas.',
              'Star ★ the effects you use most.',
            ),
            'sonido' => tr(
              'Estos efectos bailan con la música (micrófono del letrero). Además, cualquier bloque '
                  'puede reaccionar: selecciónalo y activa «🎤 Reacciona al sonido» a la derecha.',
              'These effects dance to the music (the sign\'s microphone). Any block can react too: select it '
                  'and switch on "🎤 Reacts to sound" on the right.',
            ),
            'mis' => tr(
              'Arrastra "Nuevo diseño" a una pista, ajústalo y pulsa "Guardar como mi efecto".',
              'Drag "New design" to a track, set it up and press "Save as my effect".',
            ),
            'mas' => tr(
              'Los relés van a su propia pista: ponlos en cualquier momento del show (humo, neblina, luces...). '
                  'La salida (Relé 1 a 8) se elige a la derecha.',
              'Relays go on their own track: put them at any moment of the show (smoke, fog, lights...). '
                  'The output (Relay 1 to 8) is chosen on the right.',
            ),
            _ => null,
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search, size: 18),
              hintText: tr('Buscar efectos', 'Search effects'),
            ),
            onChanged: (v) => setState(() => _search = v),
          ),
        ),
        // Folders, buttons and tiles scroll together, so on a laptop the
        // tiles never end up hidden under the folders (Mamfred 30.12).
        Expanded(
          child: Scrollbar(
            controller: _paletteScroll,
            child: CustomScrollView(
              controller: _paletteScroll,
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 12, 2),
                        child: Text(
                          tr('Biblioteca', 'Library'),
                          style: t.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      for (final (id, name, icon, count) in folders)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Material(
                            color: _folder == id
                                ? fox.withValues(alpha: 0.12)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(7),
                              onTap: () => setState(() => _folder = id),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3.5,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      icon,
                                      size: 17,
                                      color: _folder == id
                                          ? fox
                                          : cs.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        name,
                                        style: t.bodyMedium?.copyWith(
                                          color: _folder == id ? fox : null,
                                          fontWeight: _folder == id
                                              ? FontWeight.w600
                                              : null,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '$count',
                                      style: t.bodySmall?.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                        child: Row(
                          children: [
                            if (_folder != 'pf' &&
                                _folder != 'sonido' &&
                                _folder != 'imagenes' &&
                                _folder != 'mas')
                              Expanded(
                                child: Draggable<PaletteItem>(
                                  data: const PaletteItem(
                                    ClipKind.design,
                                    name: 'design',
                                  ),
                                  dragAnchorStrategy: pointerDragAnchorStrategy,
                                  feedback: Material(
                                    color: Colors.transparent,
                                    child: Chip(
                                      avatar: const Icon(
                                        Icons.auto_awesome,
                                        size: 16,
                                      ),
                                      label: Text(
                                        tr('Nuevo diseño', 'New design'),
                                      ),
                                    ),
                                  ),
                                  child: OutlinedButton.icon(
                                    icon: const Icon(Icons.add, size: 18),
                                    label: Text(
                                      tr('Nuevo diseño', 'New design'),
                                    ),
                                    onPressed: () => _addAtEnd(
                                      const PaletteItem(
                                        ClipKind.design,
                                        name: 'design',
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            // Three ways to add a picture, small and on one line so they
                            // don't cover the pictures below (Mamfred 30.12).
                            if (_folder == 'imagenes')
                              Expanded(
                                child: Row(
                                  children: [
                                    _smallButton(
                                      Icons.add_photo_alternate_outlined,
                                      tr('Imagen', 'Picture'),
                                      tr('Importar imagen', 'Import picture'),
                                      _importImage,
                                    ),
                                    if (ScreenGrabber.supported)
                                      _smallButton(
                                        Icons.fiber_manual_record,
                                        tr('Grabar', 'Record'),
                                        tr('Grabar pantalla', 'Record screen'),
                                        _recordScreen,
                                        color: Colors.red,
                                      ),
                                    if (Platform.isWindows || Platform.isLinux)
                                      _smallButton(
                                        Icons.movie_outlined,
                                        tr('Video', 'Video'),
                                        tr('Abrir video', 'Open video'),
                                        _openVideo,
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (hint != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                          child: Text(
                            hint,
                            style: t.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      Divider(height: 1, color: cs.outlineVariant),
                    ],
                  ),
                ),
                if (tiles.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        tr('Nada aquí todavía.', 'Nothing here yet.'),
                        style: t.bodySmall,
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.all(10),
                    sliver: SliverGrid.count(
                      crossAxisCount: 2,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 2.05,
                      children: tiles,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// A compact button of the side panel: icon, a short word and the full
  /// name as a tooltip.
  Widget _smallButton(
    IconData icon,
    String label,
    String tip,
    VoidCallback onPressed, {
    Color? color,
  }) => Expanded(
    child: Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Tooltip(
        message: tip,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            textStyle: const TextStyle(fontSize: 12),
          ),
          icon: Icon(icon, size: 16, color: color),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          onPressed: onPressed,
        ),
      ),
    ),
  );

  Widget _previewArea() {
    final map = _p.map;
    final c = _selected;
    final painting =
        !_groupMode && map != null && c != null && c.kind == ClipKind.paint;
    final group = _groupMode ? _p.group(_selGroup) : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF0A0A0C),
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(
              color: Color(0x22000000),
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: map == null
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(
                builder: (context, box) {
                  final size = Size(box.maxWidth, box.maxHeight);
                  final view = CustomPaint(
                    painter: _SignPainter(
                      map,
                      _rgb,
                      _photo,
                      brush:
                          painting && _tool == _PaintTool.brush ||
                              painting && _tool == _PaintTool.eraser
                          ? _hover
                          : null,
                      brushRadius: _brushSize,
                      groups: _groupMode ? _p.groups : null,
                      selGroup: group,
                      lasso: _lasso,
                    ),
                    child: const SizedBox.expand(),
                  );
                  Widget label(String text) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x99000000),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      text,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  );
                  final caption = Positioned(
                    left: 12,
                    top: 12,
                    child: label(
                      _groupMode
                          ? (group == null
                                ? tr(
                                    'Grupos: crea uno a la derecha',
                                    'Groups: make one on the right',
                                  )
                                : '${tr('Grupo', 'Group')} · ${group.name} · ${_p.groupCount(group)} LEDs')
                          : '${tr('Vista previa', 'Preview')}${c != null ? ' · ${_clipName(c)}' : ''}',
                    ),
                  );
                  if (_groupMode) {
                    return Stack(
                      children: [
                        Positioned.fill(
                          child: MouseRegion(
                            cursor: group == null
                                ? MouseCursor.defer
                                : SystemMouseCursors.precise,
                            child: GestureDetector(
                              onTapUp: group == null
                                  ? null
                                  : (d) => _groupTap(d.localPosition, size),
                              onPanStart:
                                  group == null || _gtool == _GroupTool.part
                                  ? null
                                  : (d) => setState(
                                      () => _lasso
                                        ..clear()
                                        ..add(d.localPosition),
                                    ),
                              onPanUpdate:
                                  group == null || _gtool == _GroupTool.part
                                  ? null
                                  : (d) => setState(
                                      () => _lasso.add(d.localPosition),
                                    ),
                              onPanEnd:
                                  group == null || _gtool == _GroupTool.part
                                  ? null
                                  : (_) => _groupLasso(size),
                              child: view,
                            ),
                          ),
                        ),
                        caption,
                      ],
                    );
                  }
                  if (!painting) {
                    return Stack(
                      children: [
                        Positioned.fill(child: view),
                        caption,
                      ],
                    );
                  }
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: MouseRegion(
                          cursor: SystemMouseCursors.precise,
                          onHover: (e) =>
                              setState(() => _hover = e.localPosition),
                          onExit: (_) => setState(() => _hover = null),
                          child: GestureDetector(
                            onPanStart: (d) => _paintAt(d.localPosition, size),
                            onPanUpdate: (d) {
                              _hover = d.localPosition;
                              _paintAt(d.localPosition, size);
                            },
                            onPanEnd: (_) => _commit(),
                            onTapUp: (d) {
                              _paintAt(d.localPosition, size);
                              _commit();
                            },
                            child: view,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 8,
                        right: 8,
                        top: 8,
                        child: Center(child: _paintBar(c)),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  String _clipName(StudioClip c) => switch (c.kind) {
    ClipKind.effect => effectLabel(c.name),
    ClipKind.image => _p.image(c.imageId)?.name ?? '?',
    ClipKind.color => tr('Color', 'Colour'),
    ClipKind.paint => tr('Pintura', 'Painting'),
    ClipKind.output => '${tr('Relé', 'Relay')} ${c.fx + 1}',
    ClipKind.design => designLabel(c),
  };

  // ------------------------------------------------------------ LED groups

  static bool _inGroup(StudioGroup g, int i) {
    var lo = 0, hi = g.leds.length - 1;
    while (lo <= hi) {
      final m = (lo + hi) >> 1;
      final v = g.leds[m];
      if (v == i) return true;
      if (v < i) {
        lo = m + 1;
      } else {
        hi = m - 1;
      }
    }
    return false;
  }

  void _newGroup() {
    final k = _p.groups.length;
    if (k >= studioMaxGroups) {
      _snack(
        tr(
          'Máximo $studioMaxGroups grupos.',
          'At most $studioMaxGroups groups.',
        ),
      );
      return;
    }
    final g = StudioGroup(
      'g${DateTime.now().microsecondsSinceEpoch}',
      '${tr('Grupo', 'Group')} ${k + 1}',
      const [],
      color: groupColors[k % groupColors.length],
    );
    _p.groups.add(g);
    _selGroup = g.id;
    _commit();
  }

  void _setGroupLeds(StudioGroup g, Iterable<int> leds) {
    g.leds = (leds.toSet().toList()..sort());
    _commit();
  }

  /// Click on the sign: the part (letter / shape) under the pointer is
  /// added to the group, or taken out when it is already in.
  void _groupTap(Offset at, Size size) {
    final g = _p.group(_selGroup), map = _p.map;
    if (g == null || map == null) return;
    final view = _SignView.of(map, _photo, size);
    if (view == null) return;
    var best = -1;
    var bestD = math.max(30.0, view.r * 4);
    for (var i = 0; i < view.pts.length; i++) {
      if (view.pts[i] == null || i >= _ledZones.length || _ledZones[i] == 255)
        continue;
      final d = (view.at(i) - at).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    if (best < 0) return;
    final set = g.leds.toSet();
    final List<int> pick;
    if (_gtool == _GroupTool.part &&
        best < _ledParts.length &&
        _ledParts[best] >= 0) {
      final part = _ledParts[best];
      pick = [
        for (var i = 0; i < _ledParts.length; i++)
          if (_ledParts[i] == part) i,
      ];
    } else {
      pick = [best];
    }
    final remove =
        _gtool == _GroupTool.erase ||
        (_gtool == _GroupTool.part && set.contains(best));
    if (remove) {
      set.removeAll(pick);
    } else {
      set.addAll(pick);
    }
    _setGroupLeds(g, set);
  }

  /// Lasso drawn on the sign: LEDs inside are added (or taken out with
  /// the eraser).
  void _groupLasso(Size size) {
    final g = _p.group(_selGroup), map = _p.map;
    final pts = List<Offset>.of(_lasso);
    setState(() => _lasso.clear());
    if (g == null || map == null || pts.length < 3) return;
    final view = _SignView.of(map, _photo, size);
    if (view == null) return;
    final path = Path()..addPolygon(pts, true);
    final inside = [
      for (var i = 0; i < view.pts.length; i++)
        if (view.pts[i] != null &&
            i < _ledZones.length &&
            _ledZones[i] != 255 &&
            path.contains(view.at(i)))
          i,
    ];
    final set = g.leds.toSet();
    if (_gtool == _GroupTool.erase) {
      set.removeAll(inside);
    } else {
      set.addAll(inside);
    }
    _setGroupLeds(g, set);
  }

  Widget _groupPanel() {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final g = _p.group(_selGroup);
    Widget toolBtn(_GroupTool tool, IconData icon, String label) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: ChoiceChip(
          showCheckmark: false,
          avatar: Icon(
            icon,
            size: 16,
            color: _gtool == tool ? Colors.white : cs.onSurfaceVariant,
          ),
          label: Text(label, overflow: TextOverflow.ellipsis),
          labelStyle: TextStyle(
            fontSize: 12,
            color: _gtool == tool ? Colors.white : null,
          ),
          selectedColor: fox,
          selected: _gtool == tool,
          onSelected: (_) => setState(() => _gtool = tool),
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Grupos de LEDs', 'LED groups'),
                style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              tooltip: tr('Cerrar', 'Close'),
              icon: const Icon(Icons.close, size: 20),
              onPressed: () => setState(() => _groupMode = false),
            ),
          ],
        ),
        Text(
          tr(
            'Un grupo es una parte del letrero (ojos, orejas, una letra...). Cada pista puede iluminar un grupo con su propio efecto.',
            'A group is a part of the sign (eyes, ears, a letter...). Each track can light one group with its own effect.',
          ),
          style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        for (final x in _p.groups)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Material(
              color: x.id == _selGroup
                  ? fox.withValues(alpha: 0.10)
                  : cs.surfaceContainer,
              borderRadius: BorderRadius.circular(9),
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: () => setState(() => _selGroup = x.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(radius: 6, backgroundColor: Color(x.color)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          x.name,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                      Text(
                        '${_p.groupCount(x)} LEDs',
                        style: t.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          icon: const Icon(Icons.add, size: 18),
          label: Text(tr('Nuevo grupo', 'New group')),
          onPressed: _newGroup,
        ),
        if (g != null) ...[
          const SizedBox(height: 18),
          Divider(color: cs.outlineVariant),
          const SizedBox(height: 10),
          TextFormField(
            key: ValueKey('name-${g.id}'),
            initialValue: g.name,
            decoration: InputDecoration(labelText: tr('Nombre', 'Name')),
            onFieldSubmitted: (v) {
              if (v.trim().isEmpty) return;
              g.name = v.trim();
              _commit();
            },
            onTapOutside: (_) {},
            onChanged: (v) {
              if (v.trim().isNotEmpty) g.name = v.trim();
            },
          ),
          const SizedBox(height: 12),
          Text(
            tr('Elegir LEDs sobre el letrero', 'Pick LEDs on the sign'),
            style: t.labelLarge,
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              toolBtn(
                _GroupTool.part,
                Icons.touch_app_outlined,
                tr('Pieza', 'Part'),
              ),
              toolBtn(_GroupTool.lasso, Icons.gesture, tr('Lazo', 'Lasso')),
              toolBtn(
                _GroupTool.erase,
                Icons.remove_circle_outline,
                tr('Quitar', 'Remove'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(switch (_gtool) {
            _GroupTool.part => tr(
              'Clic en una letra o forma: entra entera al grupo (otro clic la quita).',
              'Click a letter or shape: it joins the group whole (click again to take it out).',
            ),
            _GroupTool.lasso => tr(
              'Dibuja un lazo con el ratón alrededor de los LEDs.',
              'Draw a lasso around the LEDs with the mouse.',
            ),
            _GroupTool.erase => tr(
              'Clic o lazo: quita esos LEDs del grupo.',
              'Click or lasso: takes those LEDs out of the group.',
            ),
          }, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 12),
          TextFormField(
            key: ValueKey(
              'leds-${g.id}-${g.leds.length}-${g.leds.isEmpty ? 0 : g.leds.first}',
            ),
            initialValue: StudioGroup.rangesText(g.leds),
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: tr('Números de LED', 'LED numbers'),
              helperText: tr(
                'Ej.: 0-115, 200, 230-240 (Enter para aplicar)',
                'E.g. 0-115, 200, 230-240 (Enter to apply)',
              ),
            ),
            onFieldSubmitted: (v) => _setGroupLeds(
              g,
              StudioGroup.parseRanges(v, max: _p.map?.length),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final c in groupColors)
                InkWell(
                  onTap: () {
                    g.color = c;
                    _commit();
                  },
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: Color(c),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: g.color == c ? cs.onSurface : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.view_timeline_outlined, size: 18),
                  label: Text(
                    tr('Pista para este grupo', 'Track for this group'),
                  ),
                  onPressed: () => _trackForGroup(g),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              TextButton(
                onPressed: () => _setGroupLeds(g, const []),
                child: Text(tr('Vaciar', 'Clear')),
              ),
              const Spacer(),
              TextButton.icon(
                icon: Icon(Icons.delete_outline, size: 18, color: cs.error),
                label: Text(
                  tr('Borrar grupo', 'Delete group'),
                  style: TextStyle(color: cs.error),
                ),
                onPressed: () {
                  for (final tk in _p.tracks) {
                    if (tk.group == g.id) tk.group = null;
                  }
                  _p.groups.remove(g);
                  _selGroup = _p.groups.isEmpty ? null : _p.groups.first.id;
                  _commit();
                },
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// Adds a track on top that lights only [g].
  void _trackForGroup(StudioGroup g) {
    final existing = _p.tracks.indexWhere((t) => t.group == g.id);
    if (existing >= 0) {
      _snack(
        tr(
          'Ya hay una pista "${_p.tracks[existing].name}" para este grupo.',
          'There is already a track "${_p.tracks[existing].name}" for this group.',
        ),
      );
      return;
    }
    final at = _p.firstLightTrack;
    _p.tracks.insert(at, StudioTrack(g.name, Zone.all, group: g.id));
    for (final c in _p.clips) {
      if (c.track >= at) c.track++;
    }
    _commit();
    _snack(
      tr(
        'Pista "${g.name}" arriba: arrastra efectos a ella.',
        'Track "${g.name}" on top: drag effects onto it.',
      ),
    );
  }

  // ------------------------------------------------------------ hand painting

  _PaintTool _tool = _PaintTool.brush;
  int _brushColor = 0xFFFF2020;
  double _brushSize = 14;
  Offset? _hover;
  Int16List _ledParts = Int16List(0);
  Uint8List _ledZones = Uint8List(0);

  Widget _paintBar(StudioClip c) {
    Widget tool(_PaintTool t, IconData icon, String tip) => IconButton(
      tooltip: tip,
      isSelected: _tool == t,
      icon: Icon(icon),
      onPressed: () => setState(() => _tool = t),
    );
    return Material(
      color: const Color(0xEE231E1A),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 2,
          children: [
            tool(_PaintTool.brush, Icons.brush, tr('Pincel', 'Brush')),
            tool(
              _PaintTool.part,
              Icons.format_color_fill,
              tr(
                'Rellenar una parte (letra / forma)',
                'Fill one part (letter / shape)',
              ),
            ),
            tool(
              _PaintTool.eraser,
              Icons.cleaning_services_outlined,
              tr(
                'Borrador (deja ver las pistas de abajo)',
                'Eraser (shows the tracks below)',
              ),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: tr('Color del pincel', 'Brush colour'),
              child: InkWell(
                onTap: () async {
                  final v = await pickColor(context, _brushColor);
                  if (v != null) setState(() => _brushColor = v);
                },
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: Color(_brushColor),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.white54),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.circle, size: 10),
            SizedBox(
              width: 110,
              child: Slider(
                value: _brushSize,
                min: 4,
                max: 60,
                onChanged: (v) => setState(() => _brushSize = v),
              ),
            ),
            const Icon(Icons.circle, size: 20),
            const SizedBox(width: 6),
            TextButton.icon(
              icon: const Icon(Icons.format_paint, size: 18),
              label: Text(tr('Pintar todo', 'Fill all')),
              onPressed: () => _fillAll(c, _brushColor),
            ),
            TextButton.icon(
              icon: const Icon(Icons.layers_clear, size: 18),
              label: Text(tr('Borrar pintura', 'Clear')),
              onPressed: () => _fillAll(c, 0),
            ),
          ],
        ),
      ),
    );
  }

  /// LEDs this clip's track can show (its zone).
  bool _paintable(StudioClip c, int i) {
    if (i >= _ledZones.length || _ledZones[i] == 255) return false;
    final g = _p.group(_p.tracks[c.track].group);
    if (g != null) return _inGroup(g, i);
    return switch (_p.tracks[c.track].zone) {
      Zone.all => true,
      Zone.logo => _ledZones[i] == 0,
      Zone.text => _ledZones[i] == 1,
    };
  }

  List<int> _paintOf(StudioClip c) {
    final n = _p.map?.length ?? 0;
    final p = c.paint ?? <int>[];
    if (p.length < n) p.addAll(List<int>.filled(n - p.length, 0));
    c.paint = p;
    return p;
  }

  /// Painting is only seen while the clip plays: keep the playhead inside.
  void _showClip(StudioClip c) {
    if (_pos < c.startMs + c.fadeInMs || _pos >= c.endMs - c.fadeOutMs) {
      _pos = (c.startMs + c.durMs ~/ 2).clamp(0, _length);
    }
    if (_playing) _play();
  }

  void _fillAll(StudioClip c, int argb) {
    final p = _paintOf(c);
    for (var i = 0; i < p.length; i++) {
      if (_paintable(c, i)) p[i] = argb;
    }
    _showClip(c);
    _commit();
  }

  void _paintAt(Offset at, Size size) {
    final c = _selected, map = _p.map;
    if (c == null || map == null || c.kind != ClipKind.paint) return;
    final view = _SignView.of(map, _photo, size);
    if (view == null) return;
    final p = _paintOf(c);
    final value = _tool == _PaintTool.eraser
        ? 0
        : (0xFF000000 | (_brushColor & 0xFFFFFF));
    var changed = false;
    if (_tool == _PaintTool.part) {
      // Nearest LED under the pointer, then its whole part.
      var best = -1;
      var bestD = math.max(30.0, view.r * 4);
      for (var i = 0; i < view.pts.length; i++) {
        if (view.pts[i] == null || !_paintable(c, i)) continue;
        final d = (view.at(i) - at).distance;
        if (d < bestD) {
          bestD = d;
          best = i;
        }
      }
      if (best < 0 || best >= _ledParts.length) return;
      final part = _ledParts[best];
      for (var i = 0; i < p.length && i < _ledParts.length; i++) {
        if (_ledParts[i] == part && _paintable(c, i) && p[i] != value) {
          p[i] = value;
          changed = true;
        }
      }
    } else {
      final r = math.max(_brushSize, view.r * 1.2);
      for (var i = 0; i < view.pts.length && i < p.length; i++) {
        if (view.pts[i] == null || !_paintable(c, i)) continue;
        if ((view.at(i) - at).distance <= r && p[i] != value) {
          p[i] = value;
          changed = true;
        }
      }
    }
    if (!changed) {
      setState(() {});
      return;
    }
    _showClip(c);
    _reload();
  }

  Widget _transport() {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: Row(
        children: [
          IconButton.outlined(
            tooltip: tr('Al inicio', 'To start'),
            icon: const Icon(Icons.skip_previous, size: 18),
            onPressed: () => _seek(0),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            style: IconButton.styleFrom(
              backgroundColor: cs.onSurface,
              foregroundColor: cs.surface,
            ),
            tooltip: tr('Reproducir / pausa (Espacio)', 'Play / pause (Space)'),
            icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
            onPressed: _play,
          ),
          const SizedBox(width: 12),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: clock(_pos),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: ' / ${clock(_length)}',
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              ],
            ),
            style: const TextStyle(
              fontFeatures: [ui.FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilterChip(
                    avatar: const Icon(Icons.music_note, size: 16),
                    tooltip: tr(
                      'Solo para la vista previa en el PC: mueve los efectos con sonido '
                          '(carpeta «Música y sonido») como si sonara música a 120 BPM. '
                          'No reproduce audio y no cambia otros efectos. '
                          'En el letrero, esos efectos usan el micrófono.',
                      'Preview on the PC only: moves the sound effects '
                          '(folder "Music and sound") as if music played at 120 BPM. It plays no audio '
                          'and does not change other effects. On the sign these effects use the microphone.',
                    ),
                    label: Text(tr('Simular música', 'Simulate music')),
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
                      label: Text(
                        tr('En vivo en el letrero', 'Live on the sign'),
                      ),
                      selected: _live,
                      onSelected: (_) => _toggleLive(),
                    ),
                  const SizedBox(width: 8),
                  // Snap: where blocks stop when moved.
                  Tooltip(
                    message: tr(
                      'Imán: los bloques se pegan a la cuadrícula al moverlos',
                      'Snap: blocks stick to the grid when moved',
                    ),
                    child: DropdownButton<String>(
                      value: _snap,
                      underline: const SizedBox.shrink(),
                      borderRadius: BorderRadius.circular(9),
                      items: [
                        DropdownMenuItem(
                          value: '0.1',
                          child: Text(tr('Imán 0,1 s', 'Snap 0.1 s')),
                        ),
                        DropdownMenuItem(
                          value: '1',
                          child: Text(tr('Imán 1 s', 'Snap 1 s')),
                        ),
                        DropdownMenuItem(
                          value: 'beat',
                          child: Text(
                            tr(
                              'Imán al ritmo · ${_p.bpm} BPM',
                              'Snap to beat · ${_p.bpm} BPM',
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) async {
                        if (v == null) return;
                        setState(() => _snap = v);
                        if (v == 'beat') await _askBpm();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Relays used in the show: lit while they are on.
                  for (final k in {
                    for (final c in _p.clips)
                      if (c.kind == ClipKind.output) c.fx,
                  }.toList()..sort())
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Tooltip(
                        message: '${tr('Relé', 'Relay')} ${k + 1}',
                        child: Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: Icon(
                            Icons.power_settings_new,
                            size: 16,
                            color: (_outputs >> k) & 1 == 1
                                ? const Color(0xFFFF9500)
                                : cs.outline,
                          ),
                          label: Text('R${k + 1}'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Icon(Icons.zoom_out, size: 18, color: cs.onSurfaceVariant),
          SizedBox(
            width: 140,
            child: Slider(
              value: _pps,
              min: 6,
              max: 120,
              onChanged: (v) => setState(() => _pps = v),
            ),
          ),
          Icon(Icons.zoom_in, size: 18, color: cs.onSurfaceVariant),
        ],
      ),
    );
  }

  Future<void> _askBpm() async {
    final ctl = TextEditingController(text: '${_p.bpm}');
    final v = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Ritmo de la música', 'Music tempo')),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'BPM',
            helperText: tr(
              'Golpes por minuto (30–300)',
              'Beats per minute (30–300)',
            ),
          ),
          onSubmitted: (s) => Navigator.pop(c, int.tryParse(s.trim())),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(S.of('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, int.tryParse(ctl.text.trim())),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (v == null) return;
    _p.bpm = v.clamp(30, 300);
    _commit();
  }
}

enum _PaintTool { brush, part, eraser }

enum _GroupTool { part, lasso, erase }

/// Where the sign is drawn in the preview: LED positions on the screen.
class _SignView {
  final List<math.Point<double>?> pts;
  final double minX, minY, w, h, s, ox, oy, r;
  final bool usePhoto;

  _SignView(
    this.pts,
    this.minX,
    this.minY,
    this.w,
    this.h,
    this.s,
    this.ox,
    this.oy,
    this.r,
    this.usePhoto,
  );

  Offset at(int i) {
    final p = pts[i]!;
    return Offset(ox + (p.x - minX) * s, oy + (p.y - minY) * s);
  }

  static _SignView? of(SignMap map, ui.Image? photo, Size size) {
    final usePhoto = photo != null && map.photoLeds != null;
    final pts = usePhoto ? map.photoLeds! : map.leds;
    double minX, minY, maxX, maxY;
    if (usePhoto) {
      minX = 0;
      minY = 0;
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
    // LED size from the typical spacing.
    var n = 0;
    for (final p in pts) {
      if (p != null) n++;
    }
    final r = math.max(
      1.5,
      math.min(7.0, math.sqrt(w * h / math.max(1, n)) * s * 0.22),
    );
    return _SignView(pts, minX, minY, w, h, s, ox, oy, r, usePhoto);
  }
}

/// The sign: LEDs glowing in their colours, on the scan photo when there is one.
class _SignPainter extends CustomPainter {
  final SignMap map;
  final Uint8List rgb;
  final ui.Image? photo;
  final Offset? brush;
  final double brushRadius;

  /// Group editing: LEDs coloured by group, the chosen group bright.
  final List<StudioGroup>? groups;
  final StudioGroup? selGroup;
  final List<Offset> lasso;
  _SignPainter(
    this.map,
    this.rgb,
    this.photo, {
    this.brush,
    this.brushRadius = 0,
    this.groups,
    this.selGroup,
    this.lasso = const [],
  });

  @override
  void paint(Canvas canvas, Size size) {
    final v = _SignView.of(map, photo, size);
    if (v == null) return;
    if (v.usePhoto) {
      canvas.drawImageRect(
        photo!,
        Rect.fromLTWH(0, 0, v.w, v.h),
        Rect.fromLTWH(v.ox, v.oy, v.w * v.s, v.h * v.s),
        Paint()..color = Color(groups != null ? 0x88FFFFFF : 0x55FFFFFF),
      );
    }
    final r = v.r;
    final glow = Paint();
    final dot = Paint();
    final dim = Paint()..color = const Color(0x22FFFFFF);
    if (groups != null) {
      // Group editing: no show, just which LED is in which group.
      final owner = <int, int>{};
      for (final g in groups!) {
        if (g == selGroup) continue;
        for (final i in g.leds) {
          owner[i] = g.color;
        }
      }
      final mine = selGroup?.leds.toSet() ?? const <int>{};
      for (var i = 0; i < v.pts.length; i++) {
        if (v.pts[i] == null) continue;
        final o = v.at(i);
        if (mine.contains(i)) {
          final c = Color(selGroup!.color);
          canvas.drawCircle(
            o,
            r * 2.0,
            glow..color = c.withValues(alpha: 0.35),
          );
          canvas.drawCircle(o, r * 1.1, dot..color = c);
        } else if (owner.containsKey(i)) {
          canvas.drawCircle(
            o,
            r * 0.75,
            dot..color = Color(owner[i]!).withValues(alpha: 0.45),
          );
        } else {
          canvas.drawCircle(
            o,
            r * 0.6,
            Paint()..color = const Color(0x55FFFFFF),
          );
        }
      }
      if (lasso.length > 1) {
        final path = Path()..addPolygon(lasso, false);
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = Colors.white,
        );
        canvas.drawPath(
          Path()..addPolygon(lasso, true),
          Paint()..color = const Color(0x22FFFFFF),
        );
      }
      return;
    }
    for (var i = 0; i < v.pts.length; i++) {
      if (v.pts[i] == null) continue;
      final o = v.at(i);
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
    if (brush != null) {
      canvas.drawCircle(
        brush!,
        math.max(brushRadius, r * 1.2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white70,
      );
    }
  }

  @override
  bool shouldRepaint(_SignPainter old) => true;
}
