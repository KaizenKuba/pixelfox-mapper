import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../wled/effects.dart';
import '../wled/wled_client.dart';

/// Bekonix-style show editor: a timeline of steps (effect + time + fade +
/// colours). Saved on the board as a WLED playlist, so the sign plays the
/// show alone, in a loop, also after a power cut.
class TimelineScreen extends StatefulWidget {
  final WledClient wled;
  const TimelineScreen({super.key, required this.wled});

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

const _colors = <List<int>>[
  [255, 120, 30], [255, 0, 0], [255, 200, 0], [0, 255, 60],
  [0, 200, 255], [40, 60, 255], [200, 0, 255], [255, 255, 255],
];

/// A soft colour per step, so the blocks on the timeline are easy to tell apart.
Color _stepColor(int i) => HSVColor.fromAHSV(1, (i * 47) % 360.0, 0.55, 0.85).toColor();

class _TimelineScreenState extends State<TimelineScreen> with LangAware {
  List<WledEffect>? _fx;
  List<String> _palettes = const [];
  Show _show = Show();
  int _savedSteps = 0;
  bool _atBoot = true;
  String? _error;
  double? _progress;
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    for (var i = 0; i < 6; i++) {
      try {
        final fx = await widget.wled.effects();
        List<String> pal = const [];
        try {
          pal = await widget.wled.palettes();
        } catch (_) {}
        Show? saved;
        try {
          saved = await widget.wled.loadShow();
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          _fx = fx;
          _palettes = pal;
          _savedSteps = saved?.steps.length ?? 0;
          _show = saved ?? _starter(fx);
          _fixIds();
          _name.text = _show.name;
        });
        return;
      } catch (e) {
        if (i == 5 && mounted) setState(() => _error = '$e');
        await Future<void>.delayed(const Duration(seconds: 3));
      }
    }
  }

  /// Effect ids can move between firmware builds: find each step's effect
  /// again by its name.
  void _fixIds() {
    final all = _fx ?? const <WledEffect>[];
    const renamed = {'PF Fox & text': 'PF Logo & text', 'PF Fox wink': 'PF Logo wink'};
    for (final s in _show.steps) {
      s.fxName = renamed[s.fxName] ?? s.fxName;
      final byName = all.where((e) => e.name == s.fxName).firstOrNull;
      if (byName != null) s.fx = byName.id;
    }
  }

  /// A first show from the Pixel Fox effects, to start editing from.
  Show _starter(List<WledEffect> fx) {
    ShowStep? step(String name, double sec, List<int> col) {
      final e = fx.where((x) => x.name == name).firstOrNull;
      return e == null ? null : ShowStep(fx: e.id, fxName: e.name, seconds: sec, color: col);
    }

    final steps = [
      step('PF Neon on', 8, _colors[0]),
      step('PF Shape chase', 10, _colors[4]),
      step('PF Fire', 12, _colors[1]),
      step('PF Logo & text', 10, _colors[6]),
      step('PF Plasma', 12, _colors[5]),
    ].whereType<ShowStep>().toList();
    if (steps.isEmpty && fx.isNotEmpty) {
      steps.add(ShowStep(fx: fx.first.id, fxName: fx.first.name));
    }
    return Show(steps: steps);
  }

  /// Ready-made seasonal shows (names in both languages, steps by effect name).
  static const _templates = <String, List<(String, double, int)>>{
    'tplPatrias': [
      ('PF Chile', 15, 1), ('PF Fireworks', 12, 7), ('PF Spell', 10, 0),
      ('PF Chile', 15, 1), ('PF Logo wink', 8, 0),
    ],
    'tplXmas': [
      ('PF Snow', 15, 7), ('PF Spell', 10, 1), ('PF Glitter', 10, 3),
      ('PF Logo wink', 8, 0), ('PF Snow', 12, 7), ('PF Rainbow parts', 10, 1),
    ],
    'tplNewYear': [
      ('PF Fireworks', 15, 7), ('PF Shockwave', 10, 2), ('PF Spell', 10, 2),
      ('PF Glitter', 10, 7), ('PF Fireworks', 12, 7),
    ],
    'tplHalloween': [
      ('PF Lightning', 12, 7), ('PF Glitch', 8, 6), ('PF Fire', 12, 0),
      ('PF Logo wink', 8, 0), ('PF Lightning', 10, 7),
    ],
    'tplLove': [
      ('PF Heartbeat', 12, 1), ('PF Spell', 10, 1), ('PF Rainbow parts', 8, 6),
      ('PF Heartbeat', 12, 1),
    ],
    'tplParty': [
      ('PF Music heart', 20, 1), ('PF Sound shapes', 30, 4), ('PF Glitch', 8, 6),
      ('PF Sound shapes', 30, 4),
    ],
  };

  void _useTemplate(String key) {
    final fx = _fx ?? const <WledEffect>[];
    final steps = <ShowStep>[];
    for (final (name, sec, col) in _templates[key]!) {
      final e = fx.where((x) => x.name == name).firstOrNull;
      if (e != null) steps.add(ShowStep(fx: e.id, fxName: e.name, seconds: sec, color: _colors[col]));
    }
    if (steps.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of('tplOld'))));
      return;
    }
    setState(() {
      _show.steps
        ..clear()
        ..addAll(steps);
      _name.text = S.of(key);
    });
  }

  Future<void> _save() async {
    _show.name = _name.text.trim().isEmpty ? 'Pixel Fox show' : _name.text.trim();
    setState(() => _progress = 0);
    try {
      await widget.wled.saveShow(_show,
          oldStepCount: _savedSteps,
          startAtBoot: _atBoot,
          onStep: (d, t) => mounted ? setState(() => _progress = d / t) : null);
      _savedSteps = _show.steps.length;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of('saved'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${S.of('error')}: $e')));
      }
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  Future<WledEffect?> _pickEffect() {
    return showModalBottomSheet<WledEffect>(
      context: context,
      isScrollControlled: true,
      builder: (c) => _EffectPicker(all: _fx ?? const []),
    );
  }

  Future<void> _add() async {
    if (_show.steps.length >= Show.maxSteps) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of('tooMany'))));
      return;
    }
    final e = await _pickEffect();
    if (e == null || !mounted) return;
    final step = ShowStep(fx: e.id, fxName: e.name, color: _colors[_show.steps.length % _colors.length]);
    setState(() => _show.steps.add(step));
    await _edit(_show.steps.length - 1);
  }

  Future<void> _edit(int i) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => _StepEditor(
        index: i,
        step: _show.steps[i],
        palettes: _palettes,
        effects: _fx ?? const [],
        wled: widget.wled,
        pickEffect: _pickEffect,
      ),
    );
    if (mounted) setState(() {});
  }

  String _time(double s) {
    final t = s.round();
    return t >= 60 ? '${t ~/ 60}:${(t % 60).toString().padLeft(2, '0')} min' : '$t s';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    if (_fx == null) {
      return Scaffold(
        appBar: AppBar(title: Text(S.of('showTitle'))),
        body: Center(
          child: _error == null
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(S.of('loadingFx')),
                ])
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('${S.of('error')}: $_error', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: Text(S.of('retry'))),
                  ]),
                ),
        ),
      );
    }
    final steps = _show.steps;
    final total = _show.totalSeconds;
    return Scaffold(
      appBar: AppBar(title: Text(S.of('showTitle')), actions: [
        PopupMenuButton<String>(
          tooltip: S.of('templates'),
          icon: const Icon(Icons.auto_awesome),
          enabled: _progress == null,
          onSelected: _useTemplate,
          itemBuilder: (c) => [
            for (final k in _templates.keys) PopupMenuItem(value: k, child: Text(S.of(k))),
          ],
        ),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _progress == null ? _add : null,
        icon: const Icon(Icons.add),
        label: Text(S.of('addStep')),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(
            controller: _name,
            decoration: InputDecoration(labelText: S.of('showName'), isDense: true),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(S.of('showHint'), style: t.bodySmall),
        ),
        // The timeline: one block per step, as wide as its time.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SizedBox(
            height: 44,
            child: steps.isEmpty
                ? DecoratedBox(
                    decoration: BoxDecoration(
                        border: Border.all(color: Theme.of(context).dividerColor),
                        borderRadius: BorderRadius.circular(6)))
                : Row(children: [
                    for (var i = 0; i < steps.length; i++)
                      Expanded(
                        flex: (steps[i].seconds * 10).round().clamp(1, 100000),
                        child: GestureDetector(
                          onTap: () => _edit(i),
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _stepColor(i),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text('${i + 1}',
                                maxLines: 1,
                                overflow: TextOverflow.clip,
                                style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ),
                  ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Text('${S.of('total')}: ${_time(total)} · ${steps.length} / ${Show.maxSteps}', style: t.bodySmall),
            const Spacer(),
            Text(S.of('atBoot'), style: t.bodySmall),
            Switch(value: _atBoot, onChanged: (v) => setState(() => _atBoot = v)),
          ]),
        ),
        const Divider(height: 1),
        Expanded(
          child: steps.isEmpty
              ? Center(child: Text(S.of('emptyShow')))
              : ReorderableListView.builder(
                  padding: const EdgeInsets.only(bottom: 140),
                  itemCount: steps.length,
                  onReorderItem: (from, to) => setState(() => steps.insert(to, steps.removeAt(from))),
                  itemBuilder: (c, i) {
                    final s = steps[i];
                    return ListTile(
                      key: ObjectKey(s),
                      leading: CircleAvatar(
                        backgroundColor: _stepColor(i),
                        foregroundColor: Colors.black87,
                        child: Text('${i + 1}'),
                      ),
                      title: Text(s.fxName),
                      subtitle: Text('${_time(s.seconds)} · ${S.of('fade')} ${s.fade.toStringAsFixed(1)} s'),
                      onTap: () => _edit(i),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) => setState(() {
                          if (v == 'dup' && steps.length < Show.maxSteps) steps.insert(i + 1, s.copy());
                          if (v == 'del') steps.removeAt(i);
                        }),
                        itemBuilder: (c) => [
                          PopupMenuItem(value: 'dup', child: Text(S.of('duplicate'))),
                          PopupMenuItem(value: 'del', child: Text(S.of('delete'))),
                        ],
                      ),
                    );
                  },
                ),
        ),
        Material(
          elevation: 6,
          color: Theme.of(context).colorScheme.surfaceContainer,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: _progress != null
                  ? Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(S.of('saving')),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: _progress),
                    ])
                  : SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.play_arrow),
                        label: Text(S.of('saveShow')),
                        onPressed: steps.isEmpty ? null : _save,
                      ),
                    ),
            ),
          ),
        ),
      ]),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }
}

/// Searchable list of the board's effects, Pixel Fox effects first.
class _EffectPicker extends StatefulWidget {
  final List<WledEffect> all;
  const _EffectPicker({required this.all});

  @override
  State<_EffectPicker> createState() => _EffectPickerState();
}

class _EffectPickerState extends State<_EffectPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final list = widget.all.where((e) => q.isEmpty || e.name.toLowerCase().contains(q)).toList()
      ..sort((a, b) {
        final pa = a.name.startsWith('PF ') ? 0 : 1, pb = b.name.startsWith('PF ') ? 0 : 1;
        return pa != pb ? pa - pb : a.name.compareTo(b.name);
      });
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.8,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              autofocus: false,
              decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search), hintText: S.of('search'), isDense: true),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: ListView(children: [
              for (final e in list)
                ListTile(
                  dense: true,
                  title: Text(e.name),
                  trailing: Wrap(spacing: 6, children: [
                    if (e.is2D) const Text('2D'),
                    if (e.audio) const Text('♪'),
                  ]),
                  onTap: () => Navigator.pop(context, e),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Edits one step. Changes apply to the step object directly.
class _StepEditor extends StatefulWidget {
  final int index;
  final ShowStep step;
  final List<String> palettes;
  final List<WledEffect> effects;
  final WledClient wled;
  final Future<WledEffect?> Function() pickEffect;

  const _StepEditor({
    required this.index,
    required this.step,
    required this.palettes,
    required this.effects,
    required this.wled,
    required this.pickEffect,
  });

  @override
  State<_StepEditor> createState() => _StepEditorState();
}

class _StepEditorState extends State<_StepEditor> {
  ShowStep get s => widget.step;

  Future<void> _try() async {
    try {
      await widget.wled.previewStep(s);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${S.of('error')}: $e')));
      }
    }
  }

  Widget _slider(String label, double value, double min, double max, String shown, void Function(double) set,
      {int? divisions}) {
    return Row(children: [
      SizedBox(width: 92, child: Text(label, overflow: TextOverflow.ellipsis)),
      Expanded(
        child: Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: (v) => setState(() => set(v)),
        ),
      ),
      SizedBox(width: 48, child: Text(shown, textAlign: TextAlign.right)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final fx = widget.effects.where((e) => e.id == s.fx).firstOrNull;
    String lbl(String? l, String key) => (l == null || l == '!') ? S.of(key) : l;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${S.of('editStep')} ${widget.index + 1}', style: t.titleLarge),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.fxName),
              subtitle: Text(S.of('effect')),
              trailing: const Icon(Icons.swap_horiz),
              onTap: () async {
                final e = await widget.pickEffect();
                if (e != null) {
                  setState(() {
                    s.fx = e.id;
                    s.fxName = e.name;
                  });
                }
              },
            ),
            _slider(S.of('seconds'), s.seconds, 2, 300, '${s.seconds.round()} s', (v) => s.seconds = v.roundToDouble()),
            _slider(S.of('fade'), s.fade, 0, 5, '${s.fade.toStringAsFixed(1)} s',
                (v) => s.fade = (v * 2).round() / 2, divisions: 10),
            _slider(S.of('brightness'), s.brightness.toDouble(), 1, 255, '${s.brightness}',
                (v) => s.brightness = v.round()),
            _slider(lbl(fx?.speedLabel, 'speed'), s.speed.toDouble(), 0, 255, '${s.speed}',
                (v) => s.speed = v.round()),
            _slider(lbl(fx?.intensityLabel, 'intensity'), s.intensity.toDouble(), 0, 255, '${s.intensity}',
                (v) => s.intensity = v.round()),
            const SizedBox(height: 4),
            Text(S.of('color')),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in _colors)
                GestureDetector(
                  onTap: () => setState(() {
                    s.color = List.of(c);
                    s.palette = paletteForPickedColor(s.fxName, s.palette, widget.palettes);
                  }),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Color.fromARGB(255, c[0], c[1], c[2]),
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: _same(c, s.color) ? Colors.white : Colors.transparent, width: 3),
                    ),
                  ),
                ),
            ]),
            if (widget.palettes.isNotEmpty)
              DropdownButton<int>(
                isExpanded: true,
                value: s.palette.clamp(0, widget.palettes.length - 1),
                items: [
                  for (var i = 0; i < widget.palettes.length; i++)
                    DropdownMenuItem(value: i, child: Text('${S.of('palette')}: ${widget.palettes[i]}')),
                ],
                onChanged: (v) => setState(() => s.palette = v ?? 0),
              ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.visibility),
                  label: Text(S.of('tryStep')),
                  onPressed: _try,
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(onPressed: () => Navigator.pop(context), child: Text(S.of('done'))),
            ]),
          ]),
        ),
      ),
    );
  }

  static bool _same(List<int> a, List<int> b) =>
      a.length == b.length && a[0] == b[0] && a[1] == b[1] && a[2] == b[2];
}
