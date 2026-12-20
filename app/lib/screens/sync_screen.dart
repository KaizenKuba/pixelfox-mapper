import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../wled/wled_client.dart';

/// Make several signs play together: pick the leader and the signs that
/// copy it. Uses WLED's own sync, so it keeps working without the phone.
class SyncScreen extends StatefulWidget {
  /// Signs that answer right now.
  final List<SavedSign> signs;
  final WledClient Function(String host) client;

  const SyncScreen({super.key, required this.signs, required this.client});

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> with LangAware {
  String? _leader;
  final _followers = <String>{};
  bool _busy = true;
  String? _status;

  @override
  void initState() {
    super.initState();
    _read();
  }

  /// Shows how the signs are set up now.
  Future<void> _read() async {
    final roles = await Future.wait([
      for (final s in widget.signs)
        widget.client(s.host).config().then(syncRole).catchError((Object _) => SyncRole.alone),
    ]);
    if (!mounted) return;
    setState(() {
      _leader = null;
      _followers.clear();
      for (var i = 0; i < roles.length; i++) {
        final host = widget.signs[i].host;
        if (roles[i] == SyncRole.leader && _leader == null) _leader = host;
        // A second leader is shown as following; saving makes it so.
        if (roles[i] == SyncRole.follower || (roles[i] == SyncRole.leader && _leader != host)) _followers.add(host);
      }
      _busy = false;
    });
  }

  Future<void> _apply({bool separate = false}) async {
    if (_busy) return;
    final leader = separate ? null : _leader;
    if (!separate && (leader == null || _followers.difference({leader}).isEmpty)) {
      setState(() => _status = tr('Elige un líder y al menos un letrero que lo siga.', 'Pick a leader and at least one sign to follow it.'));
      return;
    }
    setState(() {
      _busy = true;
      _status = null;
    });
    final followers = {..._followers};
    final failed = <String>[];
    // Followers and signs leaving first, the leader last: never two leaders.
    final ordered = [for (final s in widget.signs) if (s.host != leader) s, ...widget.signs.where((s) => s.host == leader)];
    for (final s in ordered) {
      try {
        final c = widget.client(s.host);
        final cur = await c.config();
        final part = s.host == leader
            ? syncLeaderCfg(cur)
            : (!separate && followers.contains(s.host))
                ? syncFollowerCfg(cur)
                : syncAloneCfg(cur);
        if (part.isNotEmpty) await c.setConfig(part);
      } on Exception {
        failed.add(s.name);
      }
    }
    if (!mounted) return;
    // Show what the boards really hold now.
    await _read();
    if (!mounted) return;
    setState(() {
      _status = failed.isEmpty
          ? (separate
              ? tr('Cada letrero funciona solo otra vez.', 'Each sign runs on its own again.')
              : tr('Listo: lo que cambies en el líder se ve en todos.', 'Done: whatever you change on the leader shows on all.'))
          : tr('No respondieron: ${failed.join(', ')}', 'Did not answer: ${failed.join(', ')}');
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Sincronizar letreros', 'Sync signs'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            tr('Un letrero es el líder; los marcados copian su efecto, colores y brillo al instante. '
                'Todos deben estar en el mismo Wi-Fi del local.',
                'One sign leads; the ticked ones copy its effect, colours and brightness at once. '
                'All must be on the same shop Wi-Fi.'),
            style: t.bodySmall,
          ),
          const SizedBox(height: 8),
          if (widget.signs.length < 2)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(tr('Hacen falta al menos 2 letreros que respondan.', 'At least 2 signs that answer are needed.')),
            ),
          RadioGroup<String>(
            groupValue: _leader,
            onChanged: (v) => _busy
                ? null
                : setState(() {
              final old = _leader;
              if (old != null && old != v) _followers.add(old);
              _leader = v;
              if (v != null) _followers.remove(v);
              // Usually every other sign follows: tick them all to start.
              if (_followers.isEmpty) _followers.addAll([for (final s in widget.signs) if (s.host != v) s.host]);
            }),
            child: Column(children: [
              for (final s in widget.signs)
                ListTile(
                  leading: Radio<String>(value: s.host),
                  title: Text(s.name),
                  subtitle: Text(s.host == _leader ? tr('Líder', 'Leader') : s.host),
                  trailing: Checkbox(
                    value: _followers.contains(s.host),
                    onChanged: s.host == _leader || _busy
                        ? null
                        : (v) => setState(() => v == true ? _followers.add(s.host) : _followers.remove(s.host)),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(tr('Círculo = líder · casilla = lo sigue', 'Circle = leader · box = follows it'), style: t.bodySmall),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            icon: const Icon(Icons.sync),
            label: Text(tr('Sincronizar', 'Sync')),
            onPressed: _busy || widget.signs.length < 2 ? null : _apply,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.sync_disabled),
            label: Text(tr('Separar todos', 'Separate all')),
            onPressed: _busy ? null : () => _apply(separate: true),
          ),
          if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          if (_status != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_status!)),
        ],
      ),
    );
  }
}
