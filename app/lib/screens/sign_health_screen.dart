import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../wled/wled_client.dart';

/// How often the screen reads the board again while it is open.
const _refreshEvery = Duration(seconds: 5);

/// "Salud del letrero": what is fine and what needs a look, in plain words,
/// refreshed while the screen is open, with a text report to send.
class SignHealthScreen extends StatefulWidget {
  final WledClient wled;
  final String name;

  const SignHealthScreen({super.key, required this.wled, required this.name});

  @override
  State<SignHealthScreen> createState() => _SignHealthScreenState();
}

class _SignHealthScreenState extends State<SignHealthScreen> with LangAware {
  SignHealth? _health;
  String? _error;
  Timer? _timer;
  bool _reading = false;

  bool get _es => S.lang.value == 'es';

  @override
  void initState() {
    super.initState();
    _read();
    _timer = Timer.periodic(_refreshEvery, (_) => _read());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    if (_reading) return;
    _reading = true;
    try {
      final info = await widget.wled.infoJson();
      if (!mounted) return;
      setState(() {
        _health = SignHealth.fromInfo(info);
        _error = null;
      });
    } on Exception {
      if (!mounted) return;
      // Old numbers are not shown (or copied) as if they were current.
      setState(() {
        _health = null;
        _error = tr('El letrero no responde. Revisa que esté encendido y que el teléfono esté en su Wi-Fi.',
            'The sign does not answer. Check it is on and the phone is on its Wi-Fi.');
      });
    } finally {
      _reading = false;
    }
  }

  Future<void> _copy() async {
    final h = _health;
    if (h == null) return;
    await Clipboard.setData(ClipboardData(text: h.report(es: _es, name: widget.name)));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('Informe copiado: pégalo en WhatsApp o un correo.', 'Report copied: paste it in a chat or an email.'))));
  }

  static ({IconData icon, Color color}) _look(HealthLevel l) => switch (l) {
        HealthLevel.ok => (icon: Icons.check_circle, color: const Color(0xFF2E9D4F)),
        HealthLevel.info => (icon: Icons.info, color: const Color(0xFF2F6FD6)),
        HealthLevel.warn => (icon: Icons.warning_amber_rounded, color: const Color(0xFFE0A000)),
        HealthLevel.bad => (icon: Icons.error, color: const Color(0xFFD33B3B)),
      };

  String _summary(HealthLevel l) => switch (l) {
        HealthLevel.ok || HealthLevel.info => tr('Todo bien', 'All good'),
        HealthLevel.warn => tr('Hay cosas para revisar', 'Some things to check'),
        HealthLevel.bad => tr('Necesita atención', 'Needs attention'),
      };

  @override
  Widget build(BuildContext context) {
    final h = _health;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Salud del letrero', 'Sign health')),
        actions: [
          IconButton(
            tooltip: tr('Copiar informe', 'Copy report'),
            icon: const Icon(Icons.copy_all),
            onPressed: h == null ? null : _copy,
          ),
        ],
      ),
      body: h == null && _error == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Card(
                    color: _look(HealthLevel.bad).color.withValues(alpha: 0.12),
                    child: ListTile(leading: Icon(_look(HealthLevel.bad).icon, color: _look(HealthLevel.bad).color), title: Text(_error!)),
                  ),
                if (h != null) ...[
                  ListTile(
                    leading: Icon(_look(h.worst).icon, color: _look(h.worst).color, size: 40),
                    title: Text(_summary(h.worst), style: Theme.of(context).textTheme.titleLarge),
                    subtitle: Text(widget.name),
                  ),
                  const Divider(),
                  for (final c in h.checks)
                    ListTile(
                      leading: Icon(_look(c.level).icon, color: _look(c.level).color),
                      title: Text(c.title(_es)),
                      subtitle: Text(c.detail(_es)),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    tr('Se actualiza cada 5 segundos mientras esta pantalla está abierta.',
                        'Updates every 5 seconds while this screen is open.'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
    );
  }
}
