import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../wled/wled_client.dart';

const _colors = <int>[0xFFFFFF, 0xFF2020, 0xFFB000, 0x20E040, 0x20C8FF, 0xFF40C0];

/// Live text for pixel signs: type a text (or the time / date), pick a
/// colour and size, and it runs on the sign by itself. It can be saved as
/// a button for the client remote.
class LiveTextScreen extends StatefulWidget {
  final WledClient wled;

  const LiveTextScreen({super.key, required this.wled});

  @override
  State<LiveTextScreen> createState() => _LiveTextScreenState();
}

class _LiveTextScreenState extends State<LiveTextScreen> with LangAware {
  final _text = TextEditingController(text: 'ABIERTO');
  int _rgb = _colors.first;
  double _speed = 128;
  int _size = 3;
  bool _busy = false;
  String? _status;

  List<(String, String)> get _quick => [
        (tr('Hora', 'Time'), timeToken),
        (tr('Fecha', 'Date'), dateToken),
        ('ABIERTO', 'ABIERTO'),
        ('OFERTA -50%', 'OFERTA -50%'),
        ('Feliz Navidad', 'Feliz Navidad'),
        (tr('Bienvenidos', 'Welcome'), tr('Bienvenidos', 'Welcome')),
      ];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String get _preview {
    final t = _text.text.trim();
    if (t == timeToken) return tr('(la hora de la placa)', '(the board time)');
    if (t == dateToken) return tr('(la fecha de la placa)', '(the board date)');
    return signText(t);
  }

  Future<void> _send({bool save = false}) async {
    if (_busy) return;
    final text = _text.text.trim();
    if (signText(text).isEmpty) {
      setState(() => _status = tr('Escribe un texto.', 'Type a text.'));
      return;
    }
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final id = await widget.wled.showText(text,
          speed: _speed.round(), size: _size, rgb: _rgb, saveAs: save ? textPresetName(text) : null);
      if (!mounted) return;
      setState(() => _status = id == null
          ? tr('En el letrero.', 'On the sign.')
          : tr('Guardado como preset $id: aparece como botón en el modo cliente.',
              'Saved as preset $id: it shows as a button in client mode.'));
    } on TimeoutException {
      if (!mounted) return;
      setState(() => _status = tr('El letrero no responde. ¿Estás en su Wi-Fi?', 'The sign does not answer. Are you on its Wi-Fi?'));
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _status = tr('No se pudo: $e', 'Could not: $e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Texto en vivo', 'Live text'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            tr('Para letreros de píxeles (pantallas). En letras o logos de contorno el texto no se puede leer.',
                'For pixel signs (screens). On outline letters or logos the text cannot be read.'),
            style: t.bodySmall,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            maxLength: maxSignText,
            decoration: InputDecoration(labelText: tr('Texto', 'Text'), helperText: _preview),
            onChanged: (_) => setState(() {}),
          ),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final q in _quick)
              ActionChip(
                label: Text(q.$1),
                onPressed: () => setState(() => _text.text = q.$2),
              ),
          ]),
          const SizedBox(height: 16),
          Text(tr('Color', 'Colour'), style: t.titleSmall),
          const SizedBox(height: 6),
          Wrap(spacing: 10, children: [
            for (final c in _colors)
              InkWell(
                onTap: () => setState(() => _rgb = c),
                customBorder: const CircleBorder(),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Color(0xFF000000 | c),
                    shape: BoxShape.circle,
                    border: Border.all(width: _rgb == c ? 3 : 1, color: _rgb == c ? Colors.black : Colors.black26),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 16),
          Text(tr('Velocidad', 'Speed'), style: t.titleSmall),
          Slider(min: 0, max: 255, value: _speed, onChanged: (v) => setState(() => _speed = v)),
          Text(tr('Tamaño de letra', 'Letter size'), style: t.titleSmall),
          Slider(
            min: 1,
            max: textSizes.toDouble(),
            divisions: textSizes - 1,
            label: '$_size',
            value: _size.toDouble(),
            onChanged: (v) => setState(() => _size = v.round()),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.play_arrow),
            label: Text(tr('Mostrar en el letrero', 'Show on the sign')),
            onPressed: _busy ? null : _send,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.bookmark_add_outlined),
            label: Text(tr('Mostrar y guardar como botón', 'Show and save as a button')),
            onPressed: _busy ? null : () => _send(save: true),
          ),
          if (_status != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_status!)),
          const SizedBox(height: 12),
          Text(
            tr('Hora y Fecha las pone la placa sola (necesita la hora: la app se la envía al conectar). '
                'Los acentos y la ñ se muestran sin tilde.',
                'Time and Date are filled in by the board (it needs the time: the app sends it on connect). '
                'Accents are shown as plain letters.'),
            style: t.bodySmall,
          ),
        ],
      ),
    );
  }
}
