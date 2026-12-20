import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../signs/sign_book_store.dart';
import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../wled/wled_client.dart';
import 'sync_screen.dart';

/// What the panel knows about one sign right now.
class _Live {
  final bool online;
  final bool on;
  final HealthLevel health;
  const _Live({this.online = false, this.on = false, this.health = HealthLevel.ok});
}

/// "Mis letreros": every sign this phone or PC has connected to, with
/// whether it answers, is on, and its health. Tap one to open it; the
/// switch turns it on or off from here.
class SignsScreen extends StatefulWidget {
  const SignsScreen({super.key});

  @override
  State<SignsScreen> createState() => _SignsScreenState();
}

class _SignsScreenState extends State<SignsScreen> with LangAware {
  SignBook _book = const SignBook();
  final _live = <String, _Live>{};
  final _clients = <String, WledClient>{};
  bool _loading = true;
  int _round = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _clients.values) {
      c.close();
    }
    super.dispose();
  }

  WledClient _client(String host) => _clients.putIfAbsent(host, () => WledClient(host));

  Future<void> _load() async {
    final b = await SignBookStore.load();
    if (!mounted) return;
    setState(() {
      _book = b;
      _loading = false;
    });
    await _refresh();
  }

  /// Signs checked at the same time (a list can hold many signs that are
  /// on another network and only time out).
  static const _parallel = 6;

  Future<void> _refresh() async {
    final round = ++_round;
    final hosts = [for (final s in _book.signs) s.host];
    var next = 0;
    Future<void> worker() async {
      while (next < hosts.length && round == _round && mounted) {
        await _check(hosts[next++], round);
      }
    }

    await Future.wait([for (var i = 0; i < _parallel; i++) worker()]);
  }

  Future<void> _check(String host, int round) async {
    _Live live;
    try {
      final c = _client(host);
      final info = await c.infoJson();
      final p = await c.power();
      live = _Live(online: true, on: p.on, health: SignHealth.fromInfo(info).worst);
    } on Exception {
      // Includes timeouts: not on this network or switched off.
      live = const _Live();
    }
    if (!mounted || round != _round) return;
    setState(() => _live[host] = live);
  }

  Future<void> _power(String host, bool on) async {
    try {
      await _client(host).setPower(on);
      if (!mounted) return;
      setState(() => _live[host] = _Live(online: true, on: on, health: _live[host]?.health ?? HealthLevel.ok));
    } on Exception {
      if (!mounted) return;
      setState(() => _live[host] = const _Live());
    }
  }

  Future<void> _openSync() async {
    final online = [for (final s in _book.signs) if (_live[s.host]?.online ?? false) s];
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => SyncScreen(signs: online, client: _client)));
  }

  Future<void> _rename(SavedSign s) async {
    final name = await showDialog<String>(context: context, builder: (_) => _NameDialog(initial: s.name));
    if (name == null) return;
    final b = await SignBookStore.update((book) => book.rename(s.host, name));
    if (mounted) setState(() => _book = b);
  }

  Future<void> _forget(SavedSign s) async {
    final b = await SignBookStore.update((book) => book.forget(s.host));
    _clients.remove(s.host)?.close();
    if (mounted) {
      setState(() {
        _book = b;
        _live.remove(s.host);
      });
    }
  }

  Widget _status(String host) {
    final l = _live[host];
    if (l == null) return const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2));
    if (!l.online) return const Icon(Icons.cloud_off, color: Colors.grey);
    return switch (l.health) {
      HealthLevel.ok || HealthLevel.info => const Icon(Icons.check_circle, color: Color(0xFF2E9D4F)),
      HealthLevel.warn => const Icon(Icons.warning_amber_rounded, color: Color(0xFFE0A000)),
      HealthLevel.bad => const Icon(Icons.error, color: Color(0xFFD33B3B)),
    };
  }

  String _subtitle(SavedSign s) {
    final l = _live[s.host];
    final where = s.host;
    if (l == null) return where;
    if (!l.online) return tr('$where · no responde (otra red o apagado)', '$where · not answering (other network or off)');
    return tr('$where · ${l.on ? 'encendido' : 'apagado'}', '$where · ${l.on ? 'on' : 'off'}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Mis letreros', 'My signs')),
        actions: [
          IconButton(tooltip: tr('Sincronizar letreros', 'Sync signs'), icon: const Icon(Icons.sync), onPressed: _openSync),
          IconButton(tooltip: tr('Actualizar', 'Refresh'), icon: const Icon(Icons.refresh), onPressed: _refresh),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _book.signs.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                        tr('Aún no hay letreros. Cada letrero al que te conectas se guarda aquí solo.',
                            'No signs yet. Every sign you connect to is saved here by itself.'),
                        textAlign: TextAlign.center),
                  ),
                )
              : ListView(
                  children: [
                    for (final s in _book.signs)
                      ListTile(
                        leading: _status(s.host),
                        title: Text(s.name),
                        subtitle: Text(_subtitle(s)),
                        onTap: () => Navigator.pop(context, s.host),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          Switch(
                            value: _live[s.host]?.on ?? false,
                            onChanged: (_live[s.host]?.online ?? false) ? (v) => _power(s.host, v) : null,
                          ),
                          PopupMenuButton<String>(
                            onSelected: (v) => v == 'rename' ? _rename(s) : _forget(s),
                            itemBuilder: (_) => [
                              PopupMenuItem(value: 'rename', child: Text(tr('Cambiar nombre', 'Rename'))),
                              PopupMenuItem(value: 'forget', child: Text(tr('Quitar de la lista', 'Remove from list'))),
                            ],
                          ),
                        ]),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        tr('Solo responden los letreros de la red en la que está este teléfono o PC. Toca uno para abrirlo.',
                            'Only signs on the same network as this phone or PC answer. Tap one to open it.'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  final String initial;
  const _NameDialog({required this.initial});

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Nombre del letrero', 'Sign name')),
        content: TextField(controller: _ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, _ctrl.text), child: Text(tr('Guardar', 'Save'))),
        ],
      );
}
