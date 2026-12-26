import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../wled/wled_client.dart';

/// "Matriz LED (pantalla)": a rectangular LED screen set up by numbers
/// instead of a camera scan. Width x height, where LED 1 is, rows or
/// columns, zig-zag, and the pin. Alone it takes the whole board; next to
/// a scanned sign it becomes one more output (other pin) with its own LED
/// group, so the Studio can play recordings only on the screen.
class MatrixScreen extends StatefulWidget {
  final WledClient wled;
  const MatrixScreen({super.key, required this.wled});

  @override
  State<MatrixScreen> createState() => _MatrixScreenState();
}

class _MatrixScreenState extends State<MatrixScreen> with LangAware {
  static const _settingsFile = '/pfmatrix.json';
  static const _maxBootTries = 10;

  final _w = TextEditingController(text: '25');
  final _h = TextEditingController(text: '30');
  MatrixStart _start = MatrixStart.topLeft;
  bool _vertical = false;
  bool _serpentine = true;
  int _pin = matrixPins.first;

  List<LedOutput>? _outs;
  LedMap? _signMap;
  bool _besideSign = false;
  bool _sending = false;
  String? _error;
  String? _done;

  MatrixLayout get _layout => MatrixLayout(
    int.tryParse(_w.text) ?? 0,
    int.tryParse(_h.text) ?? 0,
    start: _start,
    vertical: _vertical,
    serpentine: _serpentine,
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _w.dispose();
    _h.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final cfg = await widget.wled.config();
      final outs = ledOutputsFromCfg(cfg);
      LedMap? sign;
      try {
        final text = await widget.wled.ledmap();
        if (text != null) {
          final m = LedMap.fromWledJson(text);
          if (m.positions().isNotEmpty && m.height > 1) sign = m;
        }
      } catch (_) {}
      MatrixLayout? saved;
      var signOuts = outs;
      var beside = false;
      try {
        final b = await widget.wled.file(_settingsFile);
        if (b != null) {
          final j = jsonDecode(utf8.decode(b)) as Map<String, dynamic>;
          saved = MatrixLayout.fromJson(j);
          // A screen sent before: the board's outputs and map hold it too.
          // Take it back out, so a new send replaces it instead of adding
          // a second screen (and its pin does not count as the sign's).
          if (j['beside'] == true) {
            beside = true;
            final n = (j['signOutputs'] as num?)?.toInt() ?? outs.length;
            final leds = (j['signLeds'] as num?)?.toInt() ?? 0;
            signOuts = outs.take(n.clamp(0, outs.length)).toList();
            if (sign != null && leds > 0) sign = signPart(sign, leds);
          } else {
            // The screen alone: the map on the board is the screen, no sign.
            sign = null;
          }
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _outs = signOuts;
        _signMap = sign;
        _besideSign = beside && sign != null;
        // The screen's pin: its own output when it is beside the sign.
        final screenOut = beside && outs.length > signOuts.length ? outs[signOuts.length] : null;
        final pinFrom = screenOut ?? (outs.isNotEmpty ? outs.first : null);
        if (pinFrom != null && pinFrom.pins.isNotEmpty) _pin = pinFrom.pins.first;
        if (saved != null) {
          _w.text = '${saved.width}';
          _h.text = '${saved.height}';
          _start = saved.start;
          _vertical = saved.vertical;
          _serpentine = saved.serpentine;
        }
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '${tr('No pude leer el letrero', 'Could not read the sign')}: $e');
    }
  }

  void _setBeside(bool v) => setState(() {
    _besideSign = v;
    final used = {for (final o in _outs ?? const <LedOutput>[]) ...o.pins};
    if (v && used.contains(_pin)) _pin = matrixPins.firstWhere((p) => !used.contains(p), orElse: () => _pin);
    _done = null;
  });

  /// The screen alone replaces a scanned sign: ask first.
  Future<bool> _confirmReplace() async {
    if (_besideSign || _signMap == null) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('¿Cambiar el letrero por la pantalla?', 'Replace the sign with the screen?')),
        content: Text(
          tr(
            'La placa tiene un letrero escaneado. Si envías la pantalla sola, se borran su mapa y sus salidas. '
                'Para tener los dos, activa «Añadir junto al letrero escaneado».',
            'The board has a scanned sign. Sending the screen alone erases its map and outputs. '
                'To keep both, switch on "Add next to the scanned sign".',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancelar', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Sí, cambiar', 'Yes, replace'))),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _send() async {
    final outs = _outs;
    if (outs == null) return;
    if (!await _confirmReplace() || !mounted) return;
    final m = _layout;
    final problem = checkMatrix(m, _pin, outs, besideSign: _besideSign, en: S.lang.value != 'es');
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
      _done = null;
    });
    final w = widget.wled;
    try {
      final setup = matrixSetup(
        m,
        _pin,
        outs,
        sign: _besideSign ? _signMap : null,
        signName: tr('Letrero', 'Sign'),
        screenName: tr('Pantalla', 'Screen'),
      );
      await w.setConfig(ledOutputsCfg(setup.outputs));
      await w.uploadLedmap(setup.map.toWledJson());
      await w.setMatrix(setup.map.width, setup.map.height);
      await w.uploadFile(Uint8List.fromList(utf8.encode(setup.groupsJson())), '/pfgroups.json');
      final saved = {
        ...m.toJson(),
        'beside': _besideSign && _signMap != null,
        'signOutputs': outs.length,
        'signLeds': setup.firstLed,
      };
      await w.uploadFile(Uint8List.fromList(utf8.encode(jsonEncode(saved))), _settingsFile);
      if (!_besideSign) {
        // The old scan photo shows another sign: the Studio then draws dots.
        await w.uploadFile(Uint8List.fromList(utf8.encode('{"leds":[]}')), '/pfphoto.json');
        try {
          await w.setTextFrom(0);
        } catch (_) {}
      }
      await w.reboot();
      // When the board is back, stretch the segment over the new grid.
      var back = false;
      for (var i = 0; i < _maxBootTries && !back; i++) {
        await Future<void>.delayed(const Duration(seconds: 3));
        try {
          await w.fullSegment(setup.map.width, setup.map.height);
          back = true;
        } catch (_) {}
      }
      if (!mounted) return;
      if (!back) {
        setState(
          () => _error = tr(
            'Se envió, pero la placa no volvió después de reiniciar. Espera un momento, conecta otra vez y '
                'revisa en «Tipo de LED» que la pantalla esté ahí.',
            'Sent, but the board did not come back after restarting. Wait a moment, connect again and check '
                'in "LED type" that the screen is there.',
          ),
        );
        return;
      }
      setState(
        () => _done = _besideSign
            ? tr(
                'Listo: la pantalla es la salida ${setup.outputs.length} (pin $_pin), LED ${setup.firstLed + 1} '
                    'a ${setup.firstLed + m.count}. En el Estudio tiene su propia pista «Pantalla».',
                'Done: the screen is output ${setup.outputs.length} (pin $_pin), LEDs ${setup.firstLed + 1} '
                    'to ${setup.firstLed + m.count}. In the Studio it has its own "Screen" track.',
              )
            : tr(
                'Listo: ${m.count} LED en el pin $_pin. Ya puedes usar efectos, el Estudio y las grabaciones.',
                'Done: ${m.count} LEDs on pin $_pin. Effects, the Studio and recordings are ready.',
              ),
      );
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '${S.of('error')}: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _startLabel(MatrixStart s) => switch (s) {
    MatrixStart.topLeft => tr('Arriba izquierda', 'Top left'),
    MatrixStart.topRight => tr('Arriba derecha', 'Top right'),
    MatrixStart.bottomLeft => tr('Abajo izquierda', 'Bottom left'),
    MatrixStart.bottomRight => tr('Abajo derecha', 'Bottom right'),
  };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final m = _layout;
    final outs = _outs;
    final usedPins = {
      for (final o in outs ?? const <LedOutput>[])
        if (_besideSign) ...o.pins,
    };
    return Scaffold(
      appBar: AppBar(title: Text(tr('Matriz LED (pantalla)', 'LED matrix (screen)'))),
      body: outs == null && _error == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  tr(
                    'Para pantallas LED rectangulares (paneles, tubos en fila, cortinas): '
                        'en vez de escanear con la cámara, escribe el tamaño y cómo va el cable.',
                    'For rectangular LED screens (panels, tubes in a row, curtains): '
                        'instead of a camera scan, type the size and how the wire runs.',
                  ),
                  style: t.bodyMedium,
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: _number(_w, tr('Ancho (LED)', 'Width (LEDs)'))),
                    const SizedBox(width: 12),
                    Expanded(child: _number(_h, tr('Alto (LED)', 'Height (LEDs)'))),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  m.isValid
                      ? tr(
                          'Total: ${m.width} × ${m.height} = ${m.count} LED',
                          'Total: ${m.width} × ${m.height} = ${m.count} LEDs',
                        )
                      : tr(
                          'De 2 a ${MatrixLayout.maxSide} LED por lado.',
                          '2 to ${MatrixLayout.maxSide} LEDs per side.',
                        ),
                  style: t.bodySmall,
                ),
                if (m.isValid && m.count > matrixLedsPerOutput)
                  Text(
                    tr(
                      'Más de $matrixLedsPerOutput LED en un solo pin se mueve más lento. Funciona, pero los videos se ven mejor con menos.',
                      'More than $matrixLedsPerOutput LEDs on one pin move slower. It works, but videos look better with fewer.',
                    ),
                    style: t.bodySmall?.copyWith(color: cs.tertiary),
                  ),
                const SizedBox(height: 16),
                Text(
                  tr('¿Dónde está el LED 1 (donde entra el cable)?', 'Where is LED 1 (where the wire comes in)?'),
                  style: t.titleSmall,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final s in MatrixStart.values)
                      ChoiceChip(
                        label: Text(_startLabel(s)),
                        selected: _start == s,
                        onSelected: (_) => setState(() {
                          _start = s;
                          _done = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(tr('¿Cómo sigue el cable?', 'How does the wire go on?'), style: t.titleSmall),
                const SizedBox(height: 6),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: false, label: Text(tr('Por filas ↔', 'By rows ↔'))),
                    ButtonSegment(value: true, label: Text(tr('Por columnas ↕', 'By columns ↕'))),
                  ],
                  selected: {_vertical},
                  onSelectionChanged: (v) => setState(() {
                    _vertical = v.first;
                    _done = null;
                  }),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _serpentine,
                  onChanged: (v) => setState(() {
                    _serpentine = v;
                    _done = null;
                  }),
                  title: Text(tr('Zig-zag (serpentina)', 'Zig-zag (serpentine)')),
                  subtitle: Text(
                    tr(
                      'Cada fila vuelve por donde terminó la anterior. Apagado: todas empiezan del mismo lado.',
                      'Each row comes back where the last one ended. Off: all start on the same side.',
                    ),
                  ),
                ),
                if (m.isValid) ...[
                  const SizedBox(height: 8),
                  _MatrixPreview(m),
                  Text(
                    tr(
                      'Verde = LED 1, rojo = último. La línea sigue el cable.',
                      'Green = LED 1, red = last. The line follows the wire.',
                    ),
                    style: t.bodySmall,
                  ),
                ],
                const SizedBox(height: 16),
                if (_signMap != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _besideSign,
                    onChanged: _sending ? null : _setBeside,
                    title: Text(
                      tr(
                        'Añadir junto al letrero escaneado (otra salida)',
                        'Add next to the scanned sign (another output)',
                      ),
                    ),
                    subtitle: Text(
                      _besideSign
                          ? tr(
                              'El letrero sigue igual; la pantalla va en otro pin, con su propio grupo para el Estudio.',
                              'The sign stays as it is; the screen goes on another pin, with its own Studio group.',
                            )
                          : tr(
                              'Apagado: la pantalla usa toda la placa (el mapa del letrero se reemplaza).',
                              'Off: the screen uses the whole board (the sign map is replaced).',
                            ),
                    ),
                  ),
                Row(
                  children: [
                    Text(tr('Pin de datos (GPIO):', 'Data pin (GPIO):'), style: t.titleSmall),
                    const SizedBox(width: 12),
                    DropdownButton<int>(
                      value: _pin,
                      items: [
                        for (final p in {...matrixPins, _pin})
                          DropdownMenuItem(
                            value: p,
                            enabled: !usedPins.contains(p),
                            child: Text(usedPins.contains(p) ? '$p (${tr('letrero', 'sign')})' : '$p'),
                          ),
                      ],
                      onChanged: _sending ? null : (v) => setState(() => _pin = v ?? _pin),
                    ),
                  ],
                ),
                Text(
                  tr(
                    '14, 15 y 32 no aparecen: los usa el micrófono.',
                    '14, 15 and 32 are not listed: the microphone uses them.',
                  ),
                  style: t.bodySmall,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  icon: _sending
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send),
                  label: Text(tr('Enviar al letrero', 'Send to the sign')),
                  onPressed: _sending || outs == null || !m.isValid ? null : _send,
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(_error!, style: t.bodyMedium?.copyWith(color: cs.error)),
                  ),
                if (_done != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(_done!, style: t.bodyMedium?.copyWith(color: Colors.green.shade700)),
                  ),
              ],
            ),
    );
  }

  Widget _number(TextEditingController c, String label) => TextField(
    controller: c,
    keyboardType: TextInputType.number,
    decoration: InputDecoration(labelText: label),
    onChanged: (_) => setState(() => _done = null),
  );
}

/// The matrix with its wiring: dots for the LEDs and a line through them
/// in strip order.
const _previewMaxHeight = 280.0;

class _MatrixPreview extends StatelessWidget {
  final MatrixLayout m;
  const _MatrixPreview(this.m);

  @override
  Widget build(BuildContext context) => Center(
    // Not taller than this, so the pin and "Enviar" stay in sight.
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: _previewMaxHeight),
      child: AspectRatio(
        aspectRatio: (m.width / m.height).clamp(0.4, 3.0),
        child: DecoratedBox(
          decoration: BoxDecoration(color: const Color(0xFF0A0A0C), borderRadius: BorderRadius.circular(10)),
          child: CustomPaint(painter: _MatrixPainter(m)),
        ),
      ),
    ),
  );
}

class _MatrixPainter extends CustomPainter {
  final MatrixLayout m;
  _MatrixPainter(this.m);

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 12.0;
    final cell = ((size.width - 2 * pad) / m.width).clamp(0.5, (size.height - 2 * pad) / m.height);
    final ox = (size.width - cell * m.width) / 2, oy = (size.height - cell * m.height) / 2;
    Offset at(int x, int y) => Offset(ox + (x + 0.5) * cell, oy + (y + 0.5) * cell);
    final cells = m.cells();
    final path = Path()..moveTo(at(cells.first.x, cells.first.y).dx, at(cells.first.x, cells.first.y).dy);
    for (final c in cells.skip(1)) {
      final p = at(c.x, c.y);
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0x88FF8A3D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (cell * 0.18).clamp(0.6, 2.5),
    );
    final dot = Paint()..color = const Color(0xFF8A8F98);
    final r = (cell * 0.22).clamp(0.4, 4.0);
    for (final c in cells) {
      canvas.drawCircle(at(c.x, c.y), r, dot);
    }
    final big = (cell * 0.42).clamp(2.5, 7.0);
    canvas.drawCircle(at(cells.first.x, cells.first.y), big, Paint()..color = const Color(0xFF2ECC71));
    canvas.drawCircle(at(cells.last.x, cells.last.y), big, Paint()..color = const Color(0xFFE74C3C));
  }

  @override
  bool shouldRepaint(_MatrixPainter old) => old.m.toJson().toString() != m.toJson().toString();
}
