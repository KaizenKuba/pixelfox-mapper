import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../file_out.dart';
import '../planner/planner_store.dart';
import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../wled/sign_loader.dart';
import '../wled/wled_client.dart';
import 'install_test_screen.dart';
import 'sign_health_screen.dart';

const _backupType = XTypeGroup(label: 'Pixel Fox', extensions: ['pfbackup']);

/// Install and care tools for one sign: the install test with its handover
/// report, the sign's sticker with QR codes, and a backup of everything on
/// the board in one file.
class SignCareScreen extends StatefulWidget {
  final WledClient wled;
  final WledInfo info;

  const SignCareScreen({super.key, required this.wled, required this.info});

  @override
  State<SignCareScreen> createState() => _SignCareScreenState();
}

class _SignCareScreenState extends State<SignCareScreen> with LangAware {
  late final _name = TextEditingController(text: widget.info.name);
  final _wifi = TextEditingController();
  final _wifiPass = TextEditingController();
  final _power = TextEditingController();
  bool _busy = false;
  String? _status;
  bool _keepSettings = false;

  bool get _es => S.lang.value == 'es';

  @override
  void initState() {
    super.initState();
    _loadWifi();
  }

  Future<void> _loadWifi() async {
    try {
      final w = await widget.wled.wifiNames();
      if (mounted && _wifi.text.isEmpty) _wifi.text = w.shop.isNotEmpty ? w.shop : w.hotspot;
    } on Exception {
      // The sticker works without it.
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _wifi, _wifiPass, _power]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(String what, Future<void> Function() job) async {
    setState(() {
      _busy = true;
      _status = what;
    });
    try {
      await job();
    } on Exception catch (e) {
      if (mounted) setState(() => _status = '${S.of('error')}: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<PdfFonts> _fonts() async =>
      PdfFonts.fromBytes(await rootBundle.load('assets/fonts/Inter-400.ttf'), await rootBundle.load('assets/fonts/Inter-600.ttf'));

  SignLabel _label() {
    final d = DateTime.now();
    return SignLabel(
      signName: _name.text.trim(),
      address: widget.wled.host,
      wifiName: _wifi.text.trim(),
      wifiPassword: _wifiPass.text.trim(),
      ledCount: widget.info.ledCount,
      power: _power.text.trim(),
      installed: '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}',
    );
  }

  Future<void> _savePdf(Uint8List bytes, String name) async {
    if (!mounted) return;
    final path = await saveOrShare(context, bytes, name, mime: 'application/pdf', extension: 'pdf');
    if (mounted) setState(() => _status = path == null ? null : tr('Guardado: $path', 'Saved: $path'));
  }

  Future<void> _test() async {
    if (_busy) return;
    setState(() => _busy = true);
    final List<StudioGroup> groups;
    try {
      groups = await groupsFromBoard(widget.wled);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final report = await Navigator.of(context).push<InstallReport>(MaterialPageRoute(
        builder: (_) => InstallTestScreen(wled: widget.wled, info: widget.info, groups: groups)));
    if (report == null || !mounted) return;
    await _run(tr('Creando el acta…', 'Making the report…'), () async {
      final pdf = await installReportPdf(report, _label(), await PlannerStore.loadCompany(), await _fonts(), es: _es);
      await _savePdf(pdf, '${tr('Acta', 'Report')} ${safeFileName(_name.text)}.pdf');
    });
  }

  Future<void> _sticker() => _run(tr('Creando la etiqueta…', 'Making the sticker…'), () async {
        final pdf = await signLabelPdf(_label(), await PlannerStore.loadCompany(), await _fonts(), es: _es);
        await _savePdf(pdf, '${tr('Etiqueta', 'Sticker')} ${safeFileName(_name.text)}.pdf');
      });

  Future<void> _backup() => _run(tr('Leyendo el letrero…', 'Reading the sign…'), () async {
        final w = widget.wled;
        final files = <String, Uint8List>{};
        for (final name in backupFileNames(await w.listFiles())) {
          final b = await w.file(name);
          if (b != null && b.isNotEmpty) files[name] = b;
        }
        if (files.isEmpty) throw Exception(tr('El letrero no entregó archivos', 'The sign gave no files'));
        final backup = SignBackup(
            signName: widget.info.name,
            firmware: widget.info.version,
            ledCount: widget.info.ledCount,
            created: DateTime.now(),
            files: files);
        if (!mounted) return;
        final d = DateTime.now();
        final name = '${safeFileName(widget.info.name)} ${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.pfbackup';
        final path = await saveOrShare(context, backup.encode(), name, mime: 'application/json', extension: 'pfbackup');
        if (mounted) {
          setState(() => _status = tr('Respaldo con ${files.length} archivos${path == null ? '' : ': $path'}',
              'Backup with ${files.length} files${path == null ? '' : ': $path'}'));
        }
      });

  Future<void> _restore() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _pickAndRestore();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickAndRestore() async {
    final f = await openFile(acceptedTypeGroups: [_backupType]);
    if (f == null) return;
    final SignBackup backup;
    try {
      backup = SignBackup.decode(await f.readAsBytes());
    } on FormatException catch (e) {
      if (mounted) setState(() => _status = '${S.of('error')}: ${e.message}');
      return;
    }
    if (!mounted) return;
    final names = backup.restoreOrder(settings: !_keepSettings);
    if (names.isEmpty) {
      setState(() => _status = tr('Este respaldo no tiene nada para restaurar.', 'This backup has nothing to restore.'));
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('¿Restaurar este respaldo?', 'Restore this backup?')),
        content: Text(tr(
            '“${backup.signName}”, ${backup.ledCount} LED, ${names.length} archivos. '
                'Se reemplaza lo que tiene este letrero y luego se reinicia.',
            '“${backup.signName}”, ${backup.ledCount} LEDs, ${names.length} files. '
                'What this sign has is replaced, then it restarts.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.of('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Restaurar', 'Restore'))),
        ],
      ),
    );
    if (go != true || !mounted) return;
    var sent = 0;
    try {
      for (final n in names) {
        if (mounted) setState(() => _status = tr('Enviando $n…', 'Sending $n…'));
        await widget.wled.uploadFile(backup.files[n]!, n);
        sent++;
      }
    } on Exception catch (e) {
      // Nothing is lost: the backup file is still there, so trying again
      // sends every file again.
      if (mounted) {
        setState(() => _status = tr(
            'Restauración incompleta ($sent de ${names.length} archivos): $e. Revisa la conexión y vuelve a restaurar.',
            'Restore incomplete ($sent of ${names.length} files): $e. Check the connection and restore again.'));
      }
      return;
    }
    // WLED restarts by itself after receiving cfg.json.
    if (!names.contains('/cfg.json')) await widget.wled.reboot();
    if (mounted) {
      setState(() => _status = tr('Listo: ${names.length} archivos. El letrero se está reiniciando; vuelve a conectar en unos segundos.',
          'Done: ${names.length} files. The sign is restarting; connect again in a few seconds.'));
    }
  }

  Widget _section(String title, String help, List<Widget> children) {
    final t = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: t.titleMedium),
          const SizedBox(height: 4),
          Text(help, style: t.bodySmall),
          const SizedBox(height: 12),
          ...children,
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Instalación y mantenimiento', 'Install and care'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(children: [
                if (_busy) const Padding(padding: EdgeInsets.only(right: 10), child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))),
                Expanded(child: Text(_status!)),
              ]),
            ),
          _section(
            tr('1. Prueba de instalación', '1. Install test'),
            tr('Enciende el letrero paso a paso: blanco, rojo, verde, azul y cada grupo con su primer LED verde y el último rojo. '
                    'Al final te da un acta en PDF para el cliente.',
                'Lights the sign step by step: white, red, green, blue and each group with its first LED green and the last red. '
                    'At the end you get a PDF report for the client.'),
            [
              FilledButton.icon(
                icon: const Icon(Icons.fact_check_outlined),
                label: Text(tr('Empezar la prueba', 'Start the test')),
                onPressed: _busy ? null : _test,
              ),
            ],
          ),
          _section(
            tr('2. Etiqueta del letrero (QR)', '2. Sign sticker (QR)'),
            tr('Una etiqueta de 10 × 7 cm para pegar dentro del letrero: un QR conecta al Wi-Fi y otro abre el control. '
                    'Lleva tu nombre y teléfono de “Mi empresa” (Planificador).',
                'A 10 × 7 cm sticker for inside the sign: one QR joins the Wi-Fi, the other opens the control. '
                    'It carries your name and phone from “My company” (Planner).'),
            [
              TextField(controller: _name, decoration: InputDecoration(labelText: tr('Nombre del letrero', 'Sign name'))),
              const SizedBox(height: 8),
              TextField(controller: _wifi, decoration: InputDecoration(labelText: tr('Wi-Fi del letrero', 'Sign Wi-Fi'))),
              const SizedBox(height: 8),
              TextField(
                controller: _wifiPass,
                decoration: InputDecoration(
                  labelText: tr('Clave del Wi-Fi (opcional)', 'Wi-Fi password (optional)'),
                  helperText: tr('Se imprime en la etiqueta. Déjala vacía si no quieres que se vea.',
                      'Printed on the sticker. Leave empty to keep it private.'),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _power,
                decoration: InputDecoration(labelText: tr('Fuente (ej.: 5 V 20 A)', 'Power supply (e.g. 5 V 20 A)')),
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.qr_code_2),
                label: Text(tr('Crear etiqueta PDF', 'Make sticker PDF')),
                onPressed: _busy ? null : _sticker,
              ),
            ],
          ),
          _section(
            tr('3. Respaldo en un archivo', '3. Backup in one file'),
            tr('Guarda todo lo del letrero (mapa, grupos, shows, efectos guardados, modo cliente, foto y ajustes) en un archivo .pfbackup. '
                    'Si la placa se daña, pones una nueva, restauras y queda igual. Las claves del Wi-Fi no se guardan.',
                'Saves everything on the sign (map, groups, shows, saved effects, client mode, photo and settings) in one .pfbackup file. '
                    'If the board breaks, fit a new one, restore and it is the same sign again. Wi-Fi passwords are not saved.'),
            [
              FilledButton.tonalIcon(
                icon: const Icon(Icons.save_alt),
                label: Text(tr('Guardar respaldo', 'Save backup')),
                onPressed: _busy ? null : _backup,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.settings_backup_restore),
                label: Text(tr('Restaurar respaldo…', 'Restore backup…')),
                onPressed: _busy ? null : _restore,
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _keepSettings,
                onChanged: _busy ? null : (v) => setState(() => _keepSettings = v ?? false),
                title: Text(tr('Mantener los ajustes de esta placa (nombre, pines, Wi-Fi)', 'Keep this board’s settings (name, pins, Wi-Fi)')),
              ),
            ],
          ),
          _section(
            tr('4. Salud del letrero', '4. Sign health'),
            tr('Revisa Wi-Fi, corriente, memoria, archivos, reinicios, velocidad, firmware y hora, y te dice qué hacer. '
                    'Puedes copiar el informe y enviarlo.',
                'Checks Wi-Fi, power, memory, storage, restarts, speed, firmware and clock, and says what to do. '
                    'You can copy the report and send it.'),
            [
              FilledButton.tonalIcon(
                icon: const Icon(Icons.monitor_heart_outlined),
                label: Text(tr('Ver la salud del letrero', 'See sign health')),
                onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => SignHealthScreen(wled: widget.wled, name: widget.info.name))),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
