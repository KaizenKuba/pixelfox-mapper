import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../strings.dart';
import '../wled/effects.dart';
import '../wled/wled_client.dart';

/// Pick a WLED effect and tune it. Changes show on the sign right away.
class EffectsScreen extends StatefulWidget {
  final WledClient wled;
  const EffectsScreen({super.key, required this.wled});

  @override
  State<EffectsScreen> createState() => _EffectsScreenState();
}

class _EffectsScreenState extends State<EffectsScreen> with LangAware {
  List<WledEffect>? _all;
  List<String> _palettes = const [];
  String? _error;
  bool _only2D = true;
  String _query = '';
  int? _fx;
  int _palette = 0;
  double _bri = 128, _speed = 128, _intensity = 128;
  int _color = 0;
  Timer? _debounce;

  static const _colors = <List<int>>[
    [255, 120, 30], [255, 0, 0], [255, 200, 0], [0, 255, 60],
    [0, 200, 255], [40, 60, 255], [200, 0, 255], [255, 255, 255],
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    // After sending a map WLED restarts, so try a few times.
    for (var i = 0; i < 6; i++) {
      try {
        final fx = await widget.wled.effects();
        List<String> pal = const [];
        try {
          pal = await widget.wled.palettes();
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          _all = fx;
          _palettes = pal;
        });
        return;
      } catch (e) {
        if (i == 5 && mounted) setState(() => _error = '$e');
        await Future<void>.delayed(const Duration(seconds: 3));
      }
    }
  }

  List<WledEffect> get _shown {
    final q = _query.toLowerCase();
    return (_all ?? const <WledEffect>[])
        .where((e) => (!_only2D || e.is2D) && (q.isEmpty || e.name.toLowerCase().contains(q)))
        .toList();
  }

  WledEffect? get _current => _all?.where((e) => e.id == _fx).firstOrNull;

  Future<void> _send({bool fx = false}) async {
    try {
      await widget.wled.setEffect(
        fx: fx ? _fx : null,
        speed: _speed.round(),
        intensity: _intensity.round(),
        brightness: _bri.round(),
        palette: _palette,
        color: _colors[_color],
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('${S.of('error')}: $e')));
      }
    }
  }

  void _sendSoon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), _send);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cur = _current;
    return Scaffold(
      appBar: AppBar(title: Text(S.of('effects'))),
      body: _all == null
          ? Center(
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
                    ))
          : Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search), hintText: S.of('search'), isDense: true),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilterChip(
                    label: const Text('2D'),
                    selected: _only2D,
                    onSelected: (v) => setState(() => _only2D = v),
                  ),
                ]),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final e in _shown)
                      ListTile(
                        dense: true,
                        selected: e.id == _fx,
                        title: Text(e.name),
                        trailing: Wrap(spacing: 6, children: [
                          if (e.is2D) const _Tag('2D'),
                          if (e.audio) const _Tag('♪'),
                        ]),
                        onTap: () {
                          setState(() => _fx = e.id);
                          _send(fx: true);
                        },
                      ),
                  ],
                ),
              ),
              Material(
                elevation: 6,
                color: Theme.of(context).colorScheme.surfaceContainer,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(cur?.name ?? S.of('pickFx'), style: t.titleMedium),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (var i = 0; i < _colors.length; i++)
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _color = i;
                                _palette = paletteForPickedColor(cur?.name ?? '', _palette, _palettes);
                              });
                              _send();
                            },
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: Color.fromARGB(255, _colors[i][0], _colors[i][1], _colors[i][2]),
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: i == _color ? Colors.white : Colors.transparent, width: 3),
                              ),
                            ),
                          ),
                      ]),
                      _slider(S.of('brightness'), _bri, (v) => _bri = v),
                      _slider(_lbl(cur?.speedLabel, 'speed'), _speed, (v) => _speed = v,
                          enabled: cur == null || cur.speedLabel != null),
                      _slider(_lbl(cur?.intensityLabel, 'intensity'), _intensity, (v) => _intensity = v,
                          enabled: cur == null || cur.intensityLabel != null),
                      if (_palettes.isNotEmpty)
                        DropdownButton<int>(
                          isExpanded: true,
                          value: _palette,
                          items: [
                            for (var i = 0; i < _palettes.length; i++)
                              DropdownMenuItem(value: i, child: Text('${S.of('palette')}: ${_palettes[i]}')),
                          ],
                          onChanged: (v) {
                            setState(() => _palette = v ?? 0);
                            _send();
                          },
                        ),
                    ]),
                  ),
                ),
              ),
            ]),
    );
  }

  static String _lbl(String? l, String key) => (l == null || l == '!') ? S.of(key) : l;

  Widget _slider(String label, double value, void Function(double) set, {bool enabled = true}) {
    return Row(children: [
      SizedBox(width: 96, child: Text(label, overflow: TextOverflow.ellipsis)),
      Expanded(
        child: Slider(
          value: value,
          max: 255,
          onChanged: enabled
              ? (v) {
                  setState(() => set(v));
                  _sendSoon();
                }
              : null,
        ),
      ),
    ]);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}

class _Tag extends StatelessWidget {
  final String text;
  const _Tag(this.text);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).colorScheme.primary),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(text, style: const TextStyle(fontSize: 11)),
      );
}
