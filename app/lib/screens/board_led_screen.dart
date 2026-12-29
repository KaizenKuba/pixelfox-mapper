import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../wled/wled_client.dart';
import 'board_map_preview.dart';
import 'led_output_card.dart';

/// "Placa y LED" (Mamfred 28.12): everything about the board on one
/// screen. Each output (data pin) has its LED type and its pieces: strips
/// and LED matrices with their LED numbers ("gpio2: LED 1–90 strip, 91–200
/// matrix"). The map shows the pieces and they can be dragged. Also the
/// brightness limiter and the microphone pins.
class BoardLedScreen extends StatefulWidget {
  final WledClient wled;

  /// Shown inside the Studio ("Componentes"): no app bar of its own.
  final bool embedded;

  /// Called after the board confirmed a save, so the Studio reads the new
  /// map and keeps the show (Mamfred 29.12: go back and forth without
  /// losing work).
  final VoidCallback? onSaved;

  /// False while the Studio shows its Timeline: the screen stays alive (no
  /// lost edits) but stops asking the board and stops the order test.
  final bool active;

  /// Saving and restarting the board (true) or done (false): the Studio
  /// sends nothing to the board meanwhile.
  final ValueChanged<bool>? onBusy;

  const BoardLedScreen({
    super.key,
    required this.wled,
    this.embedded = false,
    this.onSaved,
    this.active = true,
    this.onBusy,
  });

  @override
  State<BoardLedScreen> createState() => _BoardLedScreenState();
}

class _BoardLedScreenState extends State<BoardLedScreen> with LangAware {
  static const layoutFile = '/pflayout.json';
  static const scanFile = '/pfscan.json';
  static const _maxBootTries = 10;
  static const _readBackTries = 3;

  BoardLayout? _layout;

  /// Bumped when pieces or outputs are added, removed or loaded, so the
  /// text fields start again from the right values.
  int _rev = 0;

  static const _emptyScan = '{"n":"empty","width":1,"height":1,"map":[-1]}';
  List<String?> _chipIds = [];
  MicSetup _mic = MicSetup.standard;
  MicSetup _micSaved = MicSetup.standard;

  /// The board's cfg.json as read: the relay settings are written back
  /// with the other Pixel Fox usermod settings it holds.
  Map<String, dynamic> _cfg = const {};
  RelaySetup _relays = RelaySetup.none;
  RelaySetup _relaysSaved = RelaySetup.none;

  /// The relay pins field could not be read as numbers.
  bool _relayTextBad = false;

  /// "Probar el orden en el letrero" is showing the test frame.
  bool _testing = false;

  /// False on an ESP32-S3 and other chips: WLED reads an analog microphone
  /// only on the classic ESP32 (/json/info "arch" is then "esp32").
  bool _analogOk = true;
  String _micLevel = '';
  int? _selected;
  bool _sending = false;
  String? _error;
  String? _done;
  Timer? _micTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _micTimer = Timer.periodic(const Duration(seconds: 2), (_) => _readMic());
  }

  @override
  void didUpdateWidget(BoardLedScreen old) {
    super.didUpdateWidget(old);
    if (old.active && !widget.active && _testing) {
      widget.wled.release();
      setState(() => _testing = false);
    }
  }

  @override
  void dispose() {
    _micTimer?.cancel();
    if (_testing) widget.wled.release();
    super.dispose();
  }

  /// A board file, or null when the board doesn't have it. A failed read
  /// (timeout) throws: the screen must not start from empty files and
  /// then overwrite the board's real ones.
  Future<String?> _text(String path) async {
    final b = await widget.wled.file(path);
    return b == null ? null : utf8.decode(b, allowMalformed: true);
  }

  Future<void> _load() async {
    try {
      final cfg = await widget.wled.config();
      final outs = ledOutputsFromCfg(cfg);
      final ledmap = await widget.wled.ledmap();
      final loaded = loadBoardLayout(
        outputs: outs,
        layoutJson: await _text(layoutFile),
        matrixJson: await _text('/pfmatrix.json'),
        ledmapJson: ledmap,
        scanJson: await _text(scanFile),
        powerLimitMa: powerLimitFromCfg(cfg),
        stripName: tr('Cinta', 'Strip'),
        matrixName: tr('Matriz', 'Matrix'),
      );
      final mic = MicSetup.fromCfg(cfg);
      final relays = RelaySetup.fromCfg(cfg);
      if (!mounted) return;
      setState(() {
        // The limiter as the board has it now (it may differ from the file).
        _layout = loaded.copyWith(powerLimitMa: powerLimitFromCfg(cfg));
        _rev++;
        _chipIds = [for (final o in outs) chipFor(o.type, o.order)?.id];
        _mic = mic;
        _micSaved = mic;
        _cfg = cfg;
        _relays = relays;
        _relaysSaved = relays;
        _relayTextBad = false;
        _error = null;
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '${tr('No pude leer el letrero', 'Could not read the sign')}: $e');
    }
  }

  /// The board's own microphone check (/json/info, "Pixel Fox mic").
  bool _micReading = false;

  Future<void> _readMic() async {
    if (!widget.active || _micReading) return;
    _micReading = true;
    try {
      final info = await widget.wled.infoJson();
      final u = info['u'] as Map?;
      final m = u?['Pixel Fox mic'] as List?;
      final e = u?['Pixel Fox sound in effects'] as List?;
      final arch = info['arch'] as String?;
      if (!mounted) return;
      setState(() {
        _micLevel = micText(m, e);
        if (arch != null) _analogOk = arch == 'esp32';
      });
    } on Exception {
      // The board is busy (restarting): try again on the next tick.
    } finally {
      _micReading = false;
    }
  }

  void _setLayout(BoardLayout l) {
    setState(() {
      _layout = l;
      _done = null;
    });
    _retest();
  }

  void _setOutput(int i, BoardOutput o) {
    final l = _layout!;
    _setLayout(l.copyWith(outputs: [...l.outputs]..[i] = o));
  }

  void _setPiece(int out, int k, SignPiece p) {
    final o = _layout!.outputs[out];
    _setOutput(out, o.copyWith(pieces: [...o.pieces]..[k] = p));
  }

  /// A new piece goes to the right of everything on the map.
  void _addPiece(int out, PieceKind kind) {
    final l = _layout!;
    final x = l.size().w + (l.total == 0 ? 0 : 2);
    final n = l.ranges().length + 1;
    final p = kind == PieceKind.matrix
        ? SignPiece.matrix('${tr('Matriz', 'Matrix')} $n', const MatrixLayout(16, 16), x: x)
        : SignPiece.strip('${tr('Cinta', 'Strip')} $n', 30, x: x);
    final o = l.outputs[out];
    _setOutput(out, o.copyWith(pieces: [...o.pieces, p]));
    setState(() {
      _selected = _layout!.ranges().length - 1;
      _rev++;
    });
  }

  void _removePiece(int out, int k) {
    final o = _layout!.outputs[out];
    _setOutput(out, o.copyWith(pieces: [...o.pieces]..removeAt(k)));
    setState(() {
      _selected = null;
      _rev++;
    });
  }

  void _addOutput() {
    final l = _layout!;
    final used = {for (final o in l.outputs) ...o.led.pins, ..._mic.usedPins};
    final pin = matrixPins.firstWhere((p) => !used.contains(p), orElse: () => 2);
    final like = l.outputs.isNotEmpty ? l.outputs.first.led : const LedOutput(type: 22, order: 0, pins: [2], count: 0);
    final led = LedOutput(type: like.type, order: like.order, pins: [pin], count: 0);
    final x = l.size().w + (l.total == 0 ? 0 : 2);
    _setLayout(
      l.copyWith(
        outputs: [
          ...l.outputs,
          BoardOutput(led, [SignPiece.strip('${tr('Cinta', 'Strip')} ${l.ranges().length + 1}', 30, x: x)]),
        ],
      ),
    );
    setState(() {
      _chipIds = [..._chipIds, chipFor(led.type, led.order)?.id];
      _rev++;
    });
  }

  void _removeOutput(int i) {
    final l = _layout!;
    _setLayout(l.copyWith(outputs: [...l.outputs]..removeAt(i)));
    setState(() {
      _chipIds = [..._chipIds]..removeAt(i);
      _selected = null;
      _rev++;
    });
  }

  void _move(int range, int x, int y) {
    final r = _layout!.ranges()[range];
    _setPiece(r.output, r.piece, r.p.copyWith(x: x, y: y));
  }

  Future<void> _save() async {
    final l = _layout;
    if (l == null) return;
    final problem = checkLayout(l, en: S.lang.value == 'en') ?? _micProblem(l) ?? _relayProblem(l);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    if (_testing) widget.wled.release();
    setState(() {
      _testing = false;
      _sending = true;
      _error = null;
      _done = null;
    });
    widget.onBusy?.call(true);
    setState(() {});
    final w = widget.wled;
    try {
      final map = l.toLedMap();
      final mapText = map.toWledJson();
      final sendRelays = !_relays.sameAs(_relaysSaved);
      await w.setConfig(_mergeCfg([l.cfg(), if (_mic != _micSaved) _mic.toCfg(), if (sendRelays) _relays.toCfg(_cfg)]));
      await w.uploadLedmap(mapText);
      final sole = l.soleMatrix();
      await w.setMatrix(
        map.width,
        map.height,
        panel: sole != null && sole.width == map.width && sole.height == map.height ? sole.wledPanel() : null,
      );
      await _upload(l.groupsJson(), '/pfgroups.json');
      // The scanned shapes with today's LED numbers; none = an empty file,
      // so an old scan can't come back.
      await _upload(l.scanMap()?.toWledJson() ?? _emptyScan, scanFile);
      await _upload(l.toJson(mapHash: textHash(mapText)), layoutFile);
      if (!l.hasScan) {
        // No scanned sign: the old scan photo would show another sign.
        await _upload('{"leds":[]}', '/pfphoto.json');
      }
      await w.reboot();
      var back = false;
      for (var i = 0; i < _maxBootTries && !back; i++) {
        await Future<void>.delayed(const Duration(seconds: 3));
        try {
          await w.fullSegment(map.width, map.height);
          back = true;
        } on Exception {
          // Still restarting.
        }
      }
      // Read everything back: say plainly when the board did not keep it
      // (Mamfred 28.12: WLED showed another count, pin and matrix).
      final sentMic = _mic != _micSaved ? _mic : null;
      final sentRelays = sendRelays ? _relays : null;
      final wrong = back ? await _checkBoard(l, mapText, sentMic, sentRelays) : null;
      if (!mounted) return;
      setState(() {
        if (wrong != null && wrong.isEmpty && sentMic != null) _micSaved = sentMic;
        if (wrong != null && wrong.isEmpty && sentRelays != null) _relaysSaved = sentRelays;
        if (back && wrong == null) {
          _error = tr(
            'Se guardó, pero no pude leer la placa para revisarlo. Toca «Guardar en la placa» otra vez en un momento.',
            'Saved, but I could not read the board to check it. Tap "Save to the board" again in a moment.',
          );
        } else if (back && wrong!.isEmpty) {
          _done = tr(
            '✓ La placa confirmó lo guardado: ${_summary(l)}. En el Estudio cada parte tiene su propia pista.',
            '✓ The board confirmed what was saved: ${_summary(l)}. In the Studio every piece has its own track.',
          );
          widget.onSaved?.call();
        } else if (back) {
          _error = [
            tr('La placa NO quedó como lo guardaste:', 'The board did NOT keep what you saved:'),
            ...wrong!.map((w) => '• $w'),
            tr(
              'Toca «Guardar en la placa» otra vez. Si sigue igual, mándanos una captura de esta pantalla.',
              'Tap "Save to the board" again. If it stays the same, send us a screenshot of this screen.',
            ),
          ].join('\n');
        } else {
          _error = tr(
            'Se guardó, pero la placa no volvió después de reiniciar. Espera un momento y conecta otra vez.',
            'Saved, but the board did not come back after restarting. Wait a moment and connect again.',
          );
        }
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '${S.of('error')}: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
      widget.onBusy?.call(false);
    }
  }

  /// What the board has now compared with [l] (and [mic] when it was
  /// sent): empty = all kept, null = the board could not be read. Right
  /// after the restart a read can time out, so it is tried a few times.
  Future<List<String>?> _checkBoard(BoardLayout l, String mapText, MicSetup? mic, RelaySetup? relays) async {
    for (var i = 0; i < _readBackTries; i++) {
      try {
        final cfg = await widget.wled.config();
        if (mounted) _cfg = cfg;
        final map = await widget.wled.ledmap();
        final en = S.lang.value == 'en';
        return [
          ...boardMismatches(l, cfg, map, wantMap: mapText, en: en),
          if (mic != null && !mic.sameOnBoard(MicSetup.fromCfg(cfg)))
            tr('El micrófono no quedó como lo guardaste.', 'The microphone was not kept as you saved it.'),
          if (relays != null && !relays.sameAs(RelaySetup.fromCfg(cfg)))
            tr('Los relés no quedaron como los guardaste.', 'The relays were not kept as you saved them.'),
        ];
      } on Exception {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    return null;
  }

  /// "pin 2: 782 LED, matriz 23×34" for every output.
  static String _summary(BoardLayout l) => [
    for (final o in l.outputs)
      '${tr('pin', 'pin')} ${o.led.pins.isEmpty ? '-' : o.led.pins.first}: ${o.count} LED'
          '${o.pieces.where((p) => p.matrix != null).map((p) => ', ${tr('matriz', 'matrix')} ${p.matrix!.width}×${p.matrix!.height}${p.matrix!.vertical ? ' ${tr('por columnas', 'by columns')}' : ''}').join()}',
  ].join(' · ');

  /// Lights the real sign with the layout on screen (not saved yet): top
  /// row red, left column green, LED 1 white in every piece. If the red
  /// line is not on top of the real matrix, the corner or "by columns" is
  /// wrong (Mamfred's tree 28.12).
  Future<void> _toggleTest() async {
    final l = _layout;
    if (l == null) return;
    if (_testing) {
      widget.wled.release();
      setState(() => _testing = false);
      return;
    }
    // On before the first wait, so leaving the screen or saving meanwhile
    // turns it off (dispose and _save release when _testing is set).
    setState(() => _testing = true);
    try {
      await widget.wled.prepareLive();
      if (!mounted || !_testing) {
        widget.wled.release();
        return;
      }
      await widget.wled.show(orderTestFrame(l));
      if (!mounted || !_testing) widget.wled.release();
    } on Exception catch (e) {
      widget.wled.release();
      if (mounted) {
        setState(() {
          _testing = false;
          _error = '${S.of('error')}: $e';
        });
      }
    }
  }

  /// The test frame follows every change while it is on.
  void _retest() {
    final l = _layout;
    if (_testing && l != null) widget.wled.show(orderTestFrame(l)).ignore();
  }

  Future<void> _upload(String text, String path) => widget.wled.uploadFile(Uint8List.fromList(utf8.encode(text)), path);

  /// Joins cfg.json parts ("hw" from the layout, "um" from the microphone
  /// and the relays) without one replacing the other.
  static Map<String, dynamic> _mergeCfg(List<Map<String, dynamic>> parts) {
    final out = <String, dynamic>{};
    for (final p in parts) {
      for (final e in p.entries) {
        final old = out[e.key];
        out[e.key] = old is Map<String, dynamic> && e.value is Map<String, dynamic>
            ? _mergeCfg([old, e.value as Map<String, dynamic>])
            : e.value;
      }
    }
    return out;
  }

  String? _relayProblem(BoardLayout l) {
    if (_relayTextBad) {
      return tr(
        'Escribe los pines de los relés como números, por ejemplo: 25, 26',
        'Write the relay pins as numbers, e.g. 25, 26',
      );
    }
    final taken = {for (final o in l.outputs) ...o.led.pins, ..._mic.usedPins};
    // Relays the board already has are only checked against the LED and mic
    // pins (an ESP32-S3 can use GPIO 34-39 as outputs).
    final changed = !_relays.sameAs(_relaysSaved);
    return _relays.problem(taken: taken, en: S.lang.value == 'en', classicEsp32: changed && _analogOk);
  }

  String? _micProblem(BoardLayout l) {
    final pins = {for (final o in l.outputs) ...o.led.pins};
    final bad = _mic.problem(en: S.lang.value == 'en');
    if (bad != null) return bad;
    final clash = _mic.usedPins.where(pins.contains).toList();
    if (clash.isEmpty) return null;
    return tr(
      'El pin ${clash.first} es del micrófono: elige otro para los LED.',
      'Pin ${clash.first} is the microphone\'s: pick another one for the LEDs.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = _layout;
    final body = _body(l);
    if (widget.embedded) return Material(child: body);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Placa y LED', 'Board and LEDs'))),
      body: body,
    );
  }

  Widget _body(BoardLayout? l) {
    return _error != null && l == null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_error!, textAlign: TextAlign.center),
                ),
                FilledButton.icon(
                  onPressed: () {
                    setState(() => _error = null);
                    _load();
                  },
                  icon: const Icon(Icons.refresh),
                  label: Text(tr('Leer otra vez', 'Read again')),
                ),
              ],
            ),
          )
        : l == null
        ? const Center(child: CircularProgressIndicator())
        : LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= 1000;
              final editor = _editor(l);
              final map = _mapPanel(l, wide);
              if (!wide) {
                // The map stays out of the list, so dragging a piece
                // up or down moves it instead of scrolling.
                return Column(
                  children: [
                    Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: map),
                    Expanded(
                      child: ListView(padding: const EdgeInsets.all(16), children: editor),
                    ),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 520,
                    child: ListView(padding: const EdgeInsets.all(16), children: editor),
                  ),
                  Expanded(
                    child: Padding(padding: const EdgeInsets.all(16), child: map),
                  ),
                ],
              );
            },
          );
  }

  Widget _mapPanel(BoardLayout l, bool wide) {
    final t = Theme.of(context).textTheme;
    final over = l.overlaps();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
      children: [
        Text(tr('Mapa del letrero', 'Sign map'), style: t.titleMedium),
        Text(
          tr(
            'Cada color es una parte. El punto blanco es el LED 1 de la parte y la línea muestra el orden de los LED. '
                'Arrastra una parte para moverla.',
            'Each colour is one piece. The white dot is the piece\'s LED 1 and the line shows the LED order. '
                'Drag a piece to move it.',
          ),
          style: t.bodySmall,
        ),
        const SizedBox(height: 8),
        if (wide) Expanded(child: _preview(l)) else SizedBox(height: 220, child: _preview(l)),
        if (over > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr(
                '$over LED quedan encima de otros (rojo): mueve una parte.',
                '$over LEDs sit on top of others (red): move a piece.',
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
  }

  Widget _preview(BoardLayout l) =>
      BoardMapPreview(layout: l, selected: _selected, onSelect: (i) => setState(() => _selected = i), onMove: _move);

  List<Widget> _editor(BoardLayout l) {
    final t = Theme.of(context).textTheme;
    final en = S.lang.value == 'en';
    final ranges = l.ranges();
    return [
      Text(
        tr(
          'Todo lo de la placa en un lugar: qué LED tiene cada pin, si son cintas o matrices, el brillo y el micrófono. '
              'Al final toca «Guardar en la placa».',
          'Everything about the board in one place: which LEDs are on each pin, strips or matrices, brightness and '
              'microphone. Then tap "Save to the board".',
        ),
      ),
      const SizedBox(height: 12),
      for (var i = 0; i < l.outputs.length; i++)
        LedOutputCard(
          key: ValueKey('out$i-$_rev'),
          index: i,
          out: l.outputs[i].led,
          chipId: i < _chipIds.length ? _chipIds[i] : null,
          problem: checkOutput(l.outputs[i].led, chipFor(l.outputs[i].led.type, l.outputs[i].led.order), en: en),
          showCount: false,
          title: Row(
            children: [
              Expanded(
                child: Text('${tr('Salida', 'Output')} ${i + 1} · ${l.outputs[i].count} LED', style: t.titleMedium),
              ),
              if (l.outputs.length > 1)
                IconButton(
                  tooltip: tr('Quitar esta salida', 'Remove this output'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _removeOutput(i),
                ),
            ],
          ),
          onChanged: (o) => _setOutput(i, l.outputs[i].copyWith(led: o)),
          onChip: (id) => setState(() => _chipIds = [..._chipIds]..[i] = id),
          footer: _pieces(l, i, ranges),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          icon: const Icon(Icons.add),
          label: Text(tr('Otra salida (otro pin)', 'Another output (another pin)')),
          onPressed: _addOutput,
        ),
      ),
      const SizedBox(height: 8),
      _powerCard(l),
      _micCard(),
      _relayCard(),
      const SizedBox(height: 8),
      _testCard(),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          icon: _sending
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.save),
          label: Text(tr('Guardar en la placa', 'Save to the board')),
          onPressed: _sending ? null : _save,
        ),
      ),
      if (_done != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_done!)),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ),
      const SizedBox(height: 24),
    ];
  }

  Widget _pieces(BoardLayout l, int out, List<PieceRange> ranges) {
    final rows = <Widget>[];
    for (final r in ranges.where((r) => r.output == out)) {
      final idx = ranges.indexOf(r);
      rows.add(
        _PieceRow(
          key: ValueKey('p$out-${r.piece}-${r.p.kind.name}-$_rev'),
          range: r,
          colour: pieceColour(idx),
          selected: _selected == idx,
          inScan: r.p.shape != null,
          onTap: () => setState(() => _selected = idx),
          onChanged: (p) => _setPiece(out, r.piece, p),
          onRemove: () => _removePiece(out, r.piece),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...rows,
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.linear_scale, size: 18),
                label: Text(tr('+ Cinta', '+ Strip')),
                onPressed: () => _addPiece(out, PieceKind.strip),
              ),
              TextButton.icon(
                icon: const Icon(Icons.grid_on, size: 18),
                label: Text(tr('+ Matriz', '+ Matrix')),
                onPressed: () => _addPiece(out, PieceKind.matrix),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _testCard() {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('¿Está bien el orden de los LED?', 'Is the LED order right?'), style: t.titleMedium),
            const SizedBox(height: 4),
            Text(
              tr(
                'Prueba en el letrero: arriba debe verse ROJO, a la izquierda VERDE y el LED 1 en BLANCO. '
                    'Si no, cambia la esquina o «Por columnas» y después guarda.',
                'Test on the sign: the top must be RED, the left GREEN and LED 1 WHITE. '
                    'If not, change the corner or "By columns", then save.',
              ),
              style: t.bodySmall,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: Icon(_testing ? Icons.stop : Icons.lightbulb_outline),
              label: Text(
                _testing
                    ? tr('Dejar de probar', 'Stop the test')
                    : tr('Probar el orden en el letrero', 'Test the order on the sign'),
              ),
              onPressed: _sending ? null : _toggleTest,
            ),
          ],
        ),
      ),
    );
  }

  static String _amps(int ma) {
    final a = (ma / 1000).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    return S.lang.value == 'es' ? a.replaceAll('.', ',') : a;
  }

  Widget _powerCard(BoardLayout l) {
    final on = l.powerLimitMa > 0;
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: on,
              title: Text(tr('Limitador de brillo', 'Brightness limiter')),
              subtitle: Text(
                on
                    ? tr(
                        'Encendido: la placa baja el brillo para no pasar de ${_amps(l.powerLimitMa)} A.',
                        'On: the board lowers the brightness to stay under ${_amps(l.powerLimitMa)} A.',
                      )
                    : tr(
                        'Apagado: brillo completo. Usa una fuente del tamaño correcto (el Planificador la calcula).',
                        'Off: full brightness. Use a power supply of the right size (the Planner works it out).',
                      ),
              ),
              onChanged: (v) => _setLayout(l.copyWith(powerLimitMa: v ? 5000 : 0)),
            ),
            if (on)
              NumberField(
                label: tr('Fuente (A)', 'Supply (A)'),
                value: (l.powerLimitMa / 1000).round(),
                onChanged: (a) => _setLayout(l.copyWith(powerLimitMa: (a.clamp(1, 200)) * 1000)),
              ),
            if (!on)
              Text(
                tr(
                  'WLED viene con 0,85 A: por eso una placa nueva se ve muy tenue.',
                  'WLED comes with 0.85 A: that is why a new board looks very dim.',
                ),
                style: t.bodySmall,
              ),
          ],
        ),
      ),
    );
  }

  Widget _relayCard() {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Relés', 'Relays'), style: t.titleMedium),
            const SizedBox(height: 6),
            TextFormField(
              key: ValueKey('relays-$_rev'),
              initialValue: _relays.pinsText,
              decoration: InputDecoration(
                labelText: tr('Pines GPIO del relé 1, 2, 3…', 'GPIO pins of relay 1, 2, 3…'),
                hintText: tr(
                  'ej.: 25, 26 («-» = relé sin pin, vacío = sin relés)',
                  'e.g. 25, 26 ("-" = relay without a pin, empty = no relays)',
                ),
                errorText: _relayTextBad
                    ? tr('Solo números separados por comas', 'Numbers separated by commas only')
                    : null,
              ),
              onChanged: (v) => setState(() {
                final pins = RelaySetup.parsePins(v);
                _relayTextBad = pins == null;
                if (pins != null) _relays = RelaySetup(pins, activeLow: _relays.activeLow);
              }),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _relays.activeLow,
              title: Text(tr('El módulo se enciende con LOW', 'The module turns on with LOW')),
              subtitle: Text(
                tr(
                  'Márcalo si el relé queda encendido cuando el show lo apaga (muchos módulos chinos).',
                  'Tick it if the relay is on when the show switches it off (many cheap modules).',
                ),
              ),
              onChanged: (v) => setState(() => _relays = RelaySetup(_relays.pins, activeLow: v ?? false)),
            ),
            Text(
              tr(
                'En el Estudio, la pista «Salidas» enciende cada relé mientras dura su bloque. '
                    'Usa un módulo con optoacoplador, nunca un motor directo al pin.',
                'In the Studio the "Outputs" track switches each relay on while its block lasts. '
                    'Use a module with an optocoupler, never a motor straight on the pin.',
              ),
              style: t.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _micCard() {
    final t = Theme.of(context).textTheme;
    final names = [tr('SD (datos)', 'SD (data)'), 'WS', 'SCK'];
    final analog = _mic.kind == MicKind.analog;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Micrófono', 'Microphone'), style: t.titleMedium),
            const SizedBox(height: 6),
            SegmentedButton<MicKind>(
              segments: [
                ButtonSegment(value: MicKind.i2s, label: Text(tr('INMP441 (3 cables)', 'INMP441 (3 wires)'))),
                ButtonSegment(
                  value: MicKind.analog,
                  enabled: _analogOk || analog,
                  label: Text(tr('Analógico MAX4466 (1 cable)', 'Analog MAX4466 (1 wire)')),
                ),
              ],
              selected: {_mic.kind},
              onSelectionChanged: (v) => setState(() {
                _mic = _mic.copyWith(kind: v.first);
                _rev++;
              }),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: analog
                  ? [
                      NumberField(
                        key: ValueKey('mica-$_rev'),
                        label: tr('Pin (OUT)', 'Pin (OUT)'),
                        value: _mic.analogPin,
                        onChanged: (v) => setState(() => _mic = _mic.copyWith(analogPin: v)),
                      ),
                    ]
                  : [
                      for (var k = 0; k < 3; k++)
                        NumberField(
                          key: ValueKey('mic$k-$_rev'),
                          label: names[k],
                          value: _mic.i2sPins[k],
                          onChanged: (v) => setState(() => _mic = _mic.copyWith(i2sPins: [..._mic.i2sPins]..[k] = v)),
                        ),
                    ],
            ),
            if (!_analogOk && !analog)
              Text(
                tr(
                  'Esta placa no es una ESP32 clásica: el micrófono analógico no funciona en ella.',
                  'This board is not a classic ESP32: the analog microphone does not work on it.',
                ),
                style: t.bodySmall,
              ),
            if (analog)
              Text(
                tr(
                  'Solo en la ESP32 clásica, en los pines ${analogMicPins.join(', ')}. Al cambiar el tipo de '
                      'micrófono, desenchufa la placa un momento después de guardar.',
                  'Only on the classic ESP32, on pins ${analogMicPins.join(', ')}. After changing the microphone '
                      'type, unplug the board for a moment after saving.',
                ),
                style: t.bodySmall,
              ),
            const SizedBox(height: 6),
            Text(
              _micLevel.isEmpty ? tr('Leyendo el micrófono…', 'Reading the microphone…') : _micLevel,
              style: t.bodyMedium,
            ),
            Text(
              tr(
                'Habla o pon música cerca: el nivel debe subir. Si se queda en 0 %, revisa los cables o los pines.',
                'Talk or play music nearby: the level must go up. If it stays at 0 %, check the wires or the pins.',
              ),
              style: t.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// The board's microphone line as words: "Micrófono: 23 % · luz de los
/// efectos 40 %", or what is wrong. [mic] and [effects] are the
/// "Pixel Fox mic" and "Pixel Fox sound in effects" rows of /json/info.
String micText(List? mic, List? effects) {
  if (mic == null || mic.isEmpty) {
    return tr('Este firmware no informa el micrófono.', 'This firmware does not report the microphone.');
  }
  final level = mic.length > 1 ? mic[1] : null;
  if (level is! num) {
    final s = '${mic.first}';
    return s.contains('OFF')
        ? tr('El micrófono está apagado en la placa.', 'The microphone is off on the board.')
        : tr('Sin micrófono en este firmware.', 'No microphone in this firmware.');
  }
  final fx = effects != null && effects.isNotEmpty && effects.first is num
      ? ' · ${tr('luz de los efectos', 'effects light')} ${effects.first} %'
      : '';
  final quiet = level < 1 ? ' ${tr('(no oye nada)', '(hears nothing)')}' : '';
  return '${tr('Micrófono', 'Microphone')}: $level %$quiet$fx';
}

class _PieceRow extends StatelessWidget {
  final PieceRange range;
  final Color colour;
  final bool selected;
  final bool inScan;
  final VoidCallback onTap;
  final ValueChanged<SignPiece> onChanged;
  final VoidCallback onRemove;

  const _PieceRow({
    super.key,
    required this.range,
    required this.colour,
    required this.selected,
    required this.inScan,
    required this.onTap,
    required this.onChanged,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final p = range.p;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final m = p.matrix;
    return InkWell(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          border: Border.all(color: selected ? colour : cs.outlineVariant, width: selected ? 2 : 1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Icon(p.kind == PieceKind.matrix ? Icons.grid_on : Icons.linear_scale, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: TextFormField(
                    initialValue: p.name,
                    decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                    style: t.titleSmall,
                    onChanged: (s) => onChanged(p.copyWith(name: s.trim().isEmpty ? p.name : s.trim())),
                  ),
                ),
                Text(pieceRangeText(range), style: t.bodySmall),
                IconButton(
                  tooltip: tr('Quitar', 'Remove'),
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: onRemove,
                ),
              ],
            ),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: m == null
                  ? [
                      NumberField(
                        label: tr('LED', 'LEDs'),
                        value: p.ledCount,
                        onChanged: (v) => onChanged(p.copyWith(ledCount: v.clamp(0, boardMaxLeds))),
                      ),
                      if (inScan)
                        Text(tr('Forma del escaneo', 'Shape from the scan'), style: t.bodySmall)
                      else
                        FilterChip(
                          label: Text(tr('Vertical', 'Vertical')),
                          selected: p.vertical,
                          onSelected: (v) => onChanged(p.copyWith(vertical: v)),
                        ),
                    ]
                  : [
                      NumberField(
                        label: tr('Ancho', 'Width'),
                        value: m.width,
                        onChanged: (v) => onChanged(p.copyWith(matrix: _with(m, w: v))),
                      ),
                      NumberField(
                        label: tr('Alto', 'Height'),
                        value: m.height,
                        onChanged: (v) => onChanged(p.copyWith(matrix: _with(m, h: v))),
                      ),
                      DropdownButton<MatrixStart>(
                        value: m.start,
                        items: [
                          for (final s in MatrixStart.values)
                            DropdownMenuItem(value: s, child: Text(matrixStartName(s))),
                        ],
                        onChanged: (s) => onChanged(p.copyWith(matrix: _with(m, start: s))),
                      ),
                      FilterChip(
                        label: Text(tr('Por columnas', 'By columns')),
                        selected: m.vertical,
                        onSelected: (v) => onChanged(p.copyWith(matrix: _with(m, vertical: v))),
                      ),
                      FilterChip(
                        label: Text(tr('Zigzag', 'Zigzag')),
                        selected: m.serpentine,
                        onSelected: (v) => onChanged(p.copyWith(matrix: _with(m, serpentine: v))),
                      ),
                    ],
            ),
            if (m != null)
              Text(
                tr(
                  'Por columnas = los LED suben o bajan por cada tubo (como el árbol). Si la placa es una sola '
                      'matriz, «2D Configuration» de WLED muestra lo mismo (esquina, vertical, zigzag); con varias partes '
                      'muestra una cuadrícula simple. El orden real siempre va en el mapa de la placa.',
                  'By columns = the LEDs run up or down each tube (like the tree). When the board is one matrix, '
                      'WLED\'s "2D Configuration" shows the same (corner, vertical, zig-zag); with several parts it shows a '
                      'plain grid. The real order is always in the board map.',
                ),
                style: t.bodySmall,
              ),
          ],
        ),
      ),
    );
  }

  static MatrixLayout _with(MatrixLayout m, {int? w, int? h, MatrixStart? start, bool? vertical, bool? serpentine}) =>
      MatrixLayout(
        (w ?? m.width).clamp(1, MatrixLayout.maxSide),
        (h ?? m.height).clamp(1, MatrixLayout.maxSide),
        start: start ?? m.start,
        vertical: vertical ?? m.vertical,
        serpentine: serpentine ?? m.serpentine,
      );
}
