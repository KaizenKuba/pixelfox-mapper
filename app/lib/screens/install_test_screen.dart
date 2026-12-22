import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../studio/studio_common.dart' show tr;
import '../strings.dart';
import '../wled/wled_client.dart';

/// Walks the installer through the install test on the real sign: the app
/// lights each step, the installer answers OK or Falla (with a note). Pops
/// with the report when every step has an answer.
class InstallTestScreen extends StatefulWidget {
  final WledClient wled;
  final WledInfo info;
  final List<StudioGroup> groups;

  const InstallTestScreen({super.key, required this.wled, required this.info, required this.groups});

  @override
  State<InstallTestScreen> createState() => _InstallTestScreenState();
}

class _InstallTestScreenState extends State<InstallTestScreen> with LangAware {
  late final List<InstallStep> _steps = installSteps(widget.info.ledCount, widget.groups);
  final List<InstallResult?> _answers = [];
  final _note = TextEditingController();
  final Map<int, String> _drafts = {};
  int _at = 0;
  bool _busy = false;
  bool _done = false;
  String? _error;

  /// What the sign showed before the test, put back at the end.
  Map<String, dynamic> _before = const {};

  bool get _es => S.lang.value == 'es';

  @override
  void initState() {
    super.initState();
    _answers.addAll(List.filled(_steps.length, null));
    _start();
  }

  Future<void> _start() async {
    try {
      _before = await widget.wled.stateSnapshot();
      await widget.wled.prepareLive();
      await widget.wled.setPower(true);
      if (!mounted) return;
      await _light();
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _light() async {
    if (!mounted || _done) return;
    try {
      final step = _steps[_at];
      final colour = step.solidColour;
      // Whole-sign colours go through the normal settings, so they show
      // even when the live stream is blocked; only a group needs the
      // stream (single LEDs).
      if (colour != null) {
        await widget.wled.solidColour(colour.$1, colour.$2, colour.$3);
      } else {
        await widget.wled.show(step.frame(widget.info.ledCount));
      }
      if (mounted && _error != null) setState(() => _error = null);
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// One answer per tap: a double tap must not skip a step unseen.
  Future<void> _answer(bool ok) async {
    if (_busy || _done) return;
    _answers[_at] = InstallResult(_steps[_at], ok, note: _note.text.trim());
    if (_at == _steps.length - 1) {
      _finish();
      return;
    }
    await _go(_at + 1);
  }

  Future<void> _back() async {
    if (_at == 0 || _busy || _done) return;
    _drafts[_at] = _note.text;
    await _go(_at - 1);
  }

  Future<void> _go(int step) async {
    setState(() {
      _busy = true;
      _at = step;
      _note.text = _answers[step]?.note ?? _drafts[step] ?? '';
    });
    await _light();
    if (mounted) setState(() => _busy = false);
  }

  /// Back to what the sign showed before the test.
  void _restore() {
    unawaited(widget.wled.restoreState(_before).catchError((Object _) {}));
  }

  void _finish() {
    _done = true;
    _restore();
    Navigator.of(context).pop(InstallReport(
      signName: widget.info.name,
      firmware: widget.info.version,
      ledCount: widget.info.ledCount,
      date: DateTime.now(),
      results: [for (final a in _answers) a!],
    ));
  }

  @override
  void dispose() {
    if (!_done) _restore();
    _done = true;
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = _steps[_at];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Prueba de instalación', 'Install test'))),
      // Answer buttons stay in the same place on every step.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.close),
                label: Text(tr('Falla', 'Fail')),
                onPressed: _busy ? null : () => _answer(false),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.check),
                label: const Text('OK'),
                onPressed: _busy ? null : () => _answer(true),
              ),
            ),
          ]),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          LinearProgressIndicator(value: (_at + 1) / _steps.length),
          const SizedBox(height: 8),
          Text(tr('Paso ${_at + 1} de ${_steps.length}', 'Step ${_at + 1} of ${_steps.length}'), style: t.bodySmall),
          const SizedBox(height: 16),
          Text(s.title(es: _es), style: t.headlineSmall),
          const SizedBox(height: 10),
          Text(s.question(es: _es), style: t.bodyLarge),
          if (s.group != null) ...[
            const SizedBox(height: 8),
            Text(tr('${s.group!.leds.length} LED en este grupo', '${s.group!.leds.length} LEDs in this group'),
                style: t.bodySmall),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text('${S.of('error')}: $_error', style: TextStyle(color: Theme.of(context).colorScheme.error)),
            TextButton(onPressed: _light, child: Text(tr('Reintentar', 'Retry'))),
          ],
          const SizedBox(height: 20),
          TextField(
            controller: _note,
            decoration: InputDecoration(
              labelText: tr('Nota (opcional)', 'Note (optional)'),
              hintText: tr('Ej.: la letra X no enciende', 'E.g. letter X stays dark'),
            ),
          ),
          if (_at > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.arrow_back),
                label: Text(tr('Paso anterior', 'Previous step')),
                onPressed: _busy ? null : _back,
              ),
            ),
        ],
      ),
    );
  }
}
