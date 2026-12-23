import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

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

/// Phone: effects as animated tiles on the real sign (by group), and
/// "Mi show" = a simple list of effects with their seconds, sent to the
/// sign to play on its own in a loop.
class MyShowScreen extends StatefulWidget {
  final WledClient? wled;
  final EngineOpener openEngine;

  /// Sign to show instead of reading the board (tests, demo).
  final List<math.Point<double>?>? leds;

  const MyShowScreen({super.key, this.wled, this.openEngine = _openEngine, this.leds});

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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) {
          final p = _pieces[i];
          void set(ShowPiece n) {
            setSheet(() {});
            unawaited(_savePieces([..._pieces]..[i] = n));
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
                  Text(tileName(p.name), style: Theme.of(c).textTheme.titleLarge),
                  Text(
                    widget.wled == null || _boardId(p.name) == null
                        ? tr('Se guarda en Mi show.', 'Saved in My show.')
                        : tr(
                            'Lo ves en el letrero mientras lo cambias.',
                            'You see it on the sign while you change it.',
                          ),
                    style: Theme.of(c).textTheme.bodySmall,
                  ),
                  slider(tr('Velocidad', 'Speed'), p.speed, 0, (x) => p.copyWith(speed: x)),
                  slider(tr('Intensidad', 'Intensity'), p.amount, 0, (x) => p.copyWith(amount: x)),
                  slider(tr('Brillo', 'Brightness'), p.bright, minPieceBright, (x) => p.copyWith(bright: x)),
                  slider(tr('Cambio de color', 'Colour shift'), p.hue, 0, (x) => p.copyWith(hue: x)),
                  slider(tr('Tamaño', 'Size'), p.size, 0, (x) => p.copyWith(size: x)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Espejo', 'Mirror')),
                    value: p.mirror,
                    onChanged: (v) => set(p.copyWith(mirror: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Al revés', 'Reverse')),
                    value: p.reverse,
                    onChanged: (v) => set(p.copyWith(reverse: v)),
                  ),
                  TextButton(
                    onPressed: () => set(ShowPiece(p.fx, p.name, seconds: p.seconds)),
                    child: Text(tr('Volver a lo normal', 'Back to normal')),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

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
      await w.sendStudio(phoneShow(_pieces).encode(zoneLeds: counts), fx);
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
    if (_pieces.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          tr(
            'Mi show está vacío. En «Efectos» toca + en los efectos que quieras; aquí los ordenas y eliges '
                'cuántos segundos dura cada uno.',
            'My show is empty. In "Effects" tap + on the effects you want; here you put them in order and '
                'choose how many seconds each one lasts.',
          ),
          style: t.bodyLarge,
        ),
      );
    }
    return Column(
      children: [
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
                    child: DotPreview(leds: _leds, rgb: _rgbOf(p.name)),
                  ),
                  title: Text('${i + 1}. ${tileName(p.name)}'),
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
