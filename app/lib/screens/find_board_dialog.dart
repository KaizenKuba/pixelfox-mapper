import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../studio/studio_common.dart' show tr;
import '../wled/board_finder.dart';

/// "Buscar placas en la red": lists the WLED boards that answer on this
/// PC's network and returns the address of the one picked (or null).
/// Nothing on the board changes: it is only found.
Future<String?> showFindBoardDialog(BuildContext context, {Future<List<FoundBoard>> Function(void Function(FoundBoard))? find}) =>
    showDialog<String>(context: context, builder: (_) => _FindBoardDialog(find: find));

class _FindBoardDialog extends StatefulWidget {
  final Future<List<FoundBoard>> Function(void Function(FoundBoard))? find;
  const _FindBoardDialog({this.find});

  @override
  State<_FindBoardDialog> createState() => _FindBoardDialogState();
}

class _FindBoardDialogState extends State<_FindBoardDialog> {
  final List<FoundBoard> _boards = [];
  bool _searching = true;

  @override
  void initState() {
    super.initState();
    unawaited(_search());
  }

  Future<void> _search() async {
    setState(() {
      _boards.clear();
      _searching = true;
    });
    void add(FoundBoard b) {
      if (mounted) setState(() => _boards.add(b));
    }

    final find = widget.find ?? (f) => findBoards(onFound: f, cancelled: () => !mounted);
    try {
      await find(add);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(tr('Buscar placas en la red', 'Find boards on the network')),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Busca las placas en el Wi‑Fi de este PC. No cambia nada en la placa: '
                    'úsalo cuando la placa cambió de dirección (después de reiniciar o actualizar).',
                'Looks for the boards on this PC\'s Wi‑Fi. Nothing changes on the board: use it when the board got '
                    'a new address (after a restart or an update).',
              ),
              style: t.bodySmall,
            ),
            const SizedBox(height: 8),
            if (_searching) const LinearProgressIndicator(),
            for (final b in _boards)
              ListTile(
                leading: const Icon(Icons.memory),
                title: Text(b.name),
                subtitle: Text('${b.host} · ${b.leds} LED${b.version.isEmpty ? '' : ' · WLED ${b.version}'}'),
                onTap: () => Navigator.pop(context, b.host),
              ),
            if (!_searching && _boards.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  tr(
                    'No encontré ninguna placa. Revisa que la placa tenga corriente y que el PC esté en el mismo Wi‑Fi.',
                    'No board found. Check that the board has power and that the PC is on the same Wi‑Fi.',
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (!_searching) TextButton(onPressed: _search, child: Text(tr('Buscar otra vez', 'Search again'))),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cerrar', 'Close'))),
      ],
    );
  }
}
