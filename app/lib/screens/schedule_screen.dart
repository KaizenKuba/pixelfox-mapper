import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../wled/wled_client.dart';

const _dayLetters = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
const _dayLettersEn = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const _studioPreset = 199;
const _timelinePreset = 200;

/// Smart schedule: the sign turns itself on at sunset (or a fixed time)
/// with the chosen show and off at night. Saved in the board, so it works
/// without the phone.
class ScheduleScreen extends StatefulWidget {
  final WledClient wled;

  const ScheduleScreen({super.key, required this.wled});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> with LangAware {
  SignSchedule _s = const SignSchedule();
  Place _place = iquique;
  Map<int, String> _shows = const {};
  bool _loading = true;
  bool _loadFailed = false;

  /// The board's own coordinates, kept unless another city is picked.
  ({double lat, double lon})? _boardSpot;
  bool _busy = false;
  String? _status;

  bool get _es => S.lang.value == 'es';

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _retry() {
    setState(() {
      _loading = true;
      _loadFailed = false;
      _status = null;
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final cfg = await widget.wled.config();
      final presets = await widget.wled.presets().catchError((_) => <String, dynamic>{});
      final loaded = SignSchedule.fromCfg(cfg);
      final ntp = (cfg['if'] as Map?)?['ntp'] as Map?;
      final lat = (ntp?['lt'] as num?)?.toDouble();
      final lon = (ntp?['ln'] as num?)?.toDouble();
      if (!mounted) return;
      setState(() {
        _boardSpot = lat != null && lon != null && (lat != 0 || lon != 0) ? (lat: lat, lon: lon) : null;
        _s = loaded.enabled ? loaded : const SignSchedule(enabled: false);
        _place = _nearest(lat, lon);
        _shows = _showNames(presets);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
        _status = tr('No pude leer el letrero: $e', 'Could not read the sign: $e');
      });
    }
  }

  static Place _nearest(double? lat, double? lon) {
    if (lat == null || lon == null || (lat == 0 && lon == 0)) return iquique;
    Place best = iquique;
    var bestD = double.infinity;
    for (final p in chileanPlaces) {
      final d = (p.lat - lat) * (p.lat - lat) + (p.lon - lon) * (p.lon - lon);
      if (d < bestD) {
        bestD = d;
        best = p;
      }
    }
    return best;
  }

  Map<int, String> _showNames(Map<String, dynamic> presets) {
    final out = <int, String>{
      _timelinePreset: tr('Show del editor', 'Editor show'),
      _studioPreset: tr('Show del Estudio', 'Studio show'),
    };
    for (final e in presets.entries) {
      final id = int.tryParse(e.key) ?? 0;
      final v = e.value;
      if (id < 1 || id == offPresetId || v is! Map) continue;
      final n = '${v['n'] ?? ''}'.trim();
      if (n.isNotEmpty) out[id] = n;
    }
    return out;
  }

  String _hm(int minutes) => '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  String _sunsetText() {
    final now = DateTime.now();
    final utc = sunsetUtc(DateTime.utc(now.year, now.month, now.day), _place.lat, _place.lon);
    if (utc == null) return '-';
    final local = utc.add(now.timeZoneOffset);
    final on = local.add(Duration(minutes: _s.sunsetOffsetMin));
    final sunset = _hm(local.hour * 60 + local.minute);
    return _s.onAt == ScheduleStart.sunset
        ? tr('Hoy el sol se pone a las $sunset; el letrero se enciende a las ${_hm(on.hour * 60 + on.minute)}.',
            'Sunset today at $sunset; the sign turns on at ${_hm(on.hour * 60 + on.minute)}.')
        : tr('Hoy el sol se pone a las $sunset.', 'Sunset today at $sunset.');
  }

  Future<void> _pickTime(int current, void Function(int) set) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (t == null || !mounted) return;
    setState(() => set(t.hour * 60 + t.minute));
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_s.enabled && _s.days == 0) {
      setState(() => _status = tr('Elige al menos un día.', 'Pick at least one day.'));
      return;
    }
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final spot = _boardSpot;
      await widget.wled.saveSchedule(_s, spot == null ? _place : Place(_place.name, spot.lat, spot.lon));
      if (!mounted) return;
      setState(() => _status = _s.enabled
          ? tr('Horario guardado en el letrero. Funciona sin el teléfono.',
              'Schedule saved in the sign. It works without the phone.')
          : tr('Horario apagado.', 'Schedule off.'));
    } catch (e) {
      if (!mounted) return;
      setState(() => _status = tr('No se pudo guardar: $e', 'Could not save: $e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final letters = _es ? _dayLetters : _dayLettersEn;
    final shows = {..._shows};
    shows.putIfAbsent(_s.onPreset, () => tr('Preset ${_s.onPreset}', 'Preset ${_s.onPreset}'));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Horario inteligente', 'Smart schedule'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadFailed
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Padding(padding: const EdgeInsets.all(16), child: Text(_status ?? '')),
                    FilledButton.icon(
                      icon: const Icon(Icons.refresh),
                      label: Text(tr('Reintentar', 'Retry')),
                      onPressed: _retry,
                    ),
                  ]),
                )
              : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SwitchListTile(
                  title: Text(tr('Encender y apagar solo', 'Turn on and off by itself')),
                  subtitle: Text(tr('Se guarda en el letrero', 'Saved in the sign')),
                  value: _s.enabled,
                  onChanged: (v) => setState(() => _s = _s.copyWith(enabled: v)),
                ),
                if (_s.enabled) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<Place>(
                    initialValue: _place,
                    decoration: InputDecoration(labelText: tr('Ciudad (para la puesta de sol)', 'City (for sunset)')),
                    items: [for (final p in chileanPlaces) DropdownMenuItem(value: p, child: Text(p.name))],
                    onChanged: (p) => setState(() {
                      _place = p ?? _place;
                      _boardSpot = null;
                    }),
                  ),
                  const SizedBox(height: 16),
                  Text(tr('Encender', 'Turn on'), style: Theme.of(context).textTheme.titleMedium),
                  SegmentedButton<ScheduleStart>(
                    segments: [
                      ButtonSegment(
                          value: ScheduleStart.sunset,
                          icon: const Icon(Icons.wb_twilight),
                          label: Text(tr('Al atardecer', 'At sunset'))),
                      ButtonSegment(
                          value: ScheduleStart.time,
                          icon: const Icon(Icons.schedule),
                          label: Text(tr('A una hora', 'At a time'))),
                    ],
                    selected: {_s.onAt},
                    onSelectionChanged: (v) => setState(() => _s = _s.copyWith(onAt: v.first)),
                  ),
                  const SizedBox(height: 8),
                  if (_s.onAt == ScheduleStart.sunset)
                    Row(children: [
                      Expanded(
                        child: Slider(
                          min: -59,
                          max: 59,
                          divisions: 118,
                          value: _s.sunsetOffsetMin.toDouble().clamp(-59, 59),
                          label: '${_s.sunsetOffsetMin} min',
                          onChanged: (v) => setState(() => _s = _s.copyWith(sunsetOffsetMin: v.round())),
                        ),
                      ),
                      SizedBox(
                        width: 120,
                        child: Text(_s.sunsetOffsetMin == 0
                            ? tr('justo al atardecer', 'right at sunset')
                            : _s.sunsetOffsetMin > 0
                                ? tr('${_s.sunsetOffsetMin} min después', '${_s.sunsetOffsetMin} min after')
                                : tr('${-_s.sunsetOffsetMin} min antes', '${-_s.sunsetOffsetMin} min before')),
                      ),
                    ])
                  else
                    ListTile(
                      leading: const Icon(Icons.schedule),
                      title: Text(tr('Hora de encendido', 'On time')),
                      trailing: Text(_hm(_s.onMinutes), style: Theme.of(context).textTheme.titleLarge),
                      onTap: () => _pickTime(_s.onMinutes, (m) => _s = _s.copyWith(onMinutes: m)),
                    ),
                  Text(_sunsetText(), style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: _s.onPreset,
                    decoration: InputDecoration(labelText: tr('Qué se muestra', 'What it shows')),
                    items: [
                      for (final e in shows.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => setState(() => _s = _s.copyWith(onPreset: v ?? _s.onPreset)),
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    title: Text(tr('Apagar a una hora', 'Turn off at a time')),
                    value: _s.offEnabled,
                    onChanged: (v) => setState(() => _s = _s.copyWith(offEnabled: v)),
                  ),
                  if (_s.offEnabled)
                    ListTile(
                      leading: const Icon(Icons.bedtime_outlined),
                      title: Text(tr('Hora de apagado', 'Off time')),
                      trailing: Text(_hm(_s.offMinutes), style: Theme.of(context).textTheme.titleLarge),
                      onTap: () => _pickTime(_s.offMinutes, (m) => _s = _s.copyWith(offMinutes: m)),
                    ),
                  const SizedBox(height: 12),
                  Text(tr('Días', 'Days'), style: Theme.of(context).textTheme.titleMedium),
                  Wrap(spacing: 6, children: [
                    for (var i = 0; i < 7; i++)
                      FilterChip(
                        label: Text(letters[i]),
                        selected: _s.days & (1 << i) != 0,
                        onSelected: (v) => setState(() => _s = _s.copyWith(days: _s.days ^ (1 << i))),
                      ),
                  ]),
                ],
                const SizedBox(height: 20),
                FilledButton.icon(
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.save),
                  label: Text(tr('Guardar en el letrero', 'Save to the sign')),
                  onPressed: _busy ? null : _save,
                ),
                if (_status != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_status!)),
                const SizedBox(height: 12),
                Text(
                  tr('El letrero necesita la hora: la app se la envía cada vez que te conectas. '
                      'Si se queda sin luz, conéctate una vez con la app (o pon un reloj DS3231). '
                      'Este horario reemplaza los temporizadores que hubiera en WLED.',
                      'The sign needs the time: the app sends it every time you connect. '
                      'After a power cut, connect once with the app (or fit a DS3231 clock). '
                      'This schedule replaces any timers set in WLED.'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
    );
  }
}
