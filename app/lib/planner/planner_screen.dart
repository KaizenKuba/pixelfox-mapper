import 'dart:math' as math;

import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:share_plus/share_plus.dart' as share;

import '../strings.dart';
import '../studio/studio_common.dart';
import '../wled/wled_client.dart';
import 'library_screen.dart';
import 'map_tab.dart';
import 'planner_store.dart';
import 'strip_draw_dialog.dart';
import 'svg_import.dart';

bool get _es => S.lang.value == 'es';

/// Below this width (phones) the planner packs its toolbar and layouts.
const double _narrowWidth = 700;

/// Hardware planner: the sign's groups → LEDs, power, controller,
/// shopping list, client quote (PDF) and assembly guide.
///
/// [onScanGroups] is set on the phone when a sign is connected: "Scan this
/// plan" opens the scan by groups with the plan's groups and LED counts.
class PlannerScreen extends StatefulWidget {
  final void Function(List<({String name, int count})> groups)? onScanGroups;

  /// Tab shown first (0 = sign ... 5 = map and night view).
  final int initialTab;

  /// The connected sign, to send the map made from the drawing.
  final WledClient? wled;
  const PlannerScreen({super.key, this.onScanGroups, this.initialTab = 0, this.wled});

  @override
  State<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends State<PlannerScreen> with LangAware, SingleTickerProviderStateMixin {
  ComponentLibrary _lib = defaultLibrary();
  CompanyProfile _co = const CompanyProfile();
  SignPlan _plan = SignPlan.example();
  PlanResult? _r;

  /// Night view picture for the quote (this session only).
  Uint8List? _preview;
  String? _path;
  String _saved = '';
  int _ver = 0; // bumps when rows are rebuilt from the plan
  bool _loading = true;
  late final TabController _tabs = TabController(length: 6, vsync: this, initialIndex: widget.initialTab);

  static const _planType = XTypeGroup(label: 'Pixel Fox Plan', extensions: ['pfplan']);

  bool get _desktop => !kIsWeb && !(Platform.isAndroid || Platform.isIOS);
  bool get _dirty => _plan.toJsonText() != _saved;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final lib = await PlannerStore.loadLibrary();
    final co = await PlannerStore.loadCompany();
    final last = await PlannerStore.loadLast();
    if (!mounted) return;
    setState(() {
      _lib = lib;
      _co = co;
      if (last != null) _plan = last;
      _saved = _plan.toJsonText();
      _loading = false;
      _ver++;
    });
    _recalc();
  }

  void _recalc() {
    setState(() => _r = planSign(_plan, _lib));
  }

  void _set(SignPlan p, {bool rebuild = false}) {
    _plan = p;
    if (rebuild) _ver++;
    _recalc();
    PlannerStore.saveLast(p);
  }

  void _setGroup(int i, PlanGroup g) {
    final gs = [..._plan.groups];
    gs[i] = g;
    _set(_plan.copyWith(groups: gs));
  }

  void _settings(Map<String, dynamic> change) => _set(_plan.copyWith(settings: _plan.settings.merged(change)));

  void _snack(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  // ---------------------------------------------------------------- files

  Future<bool> _okToDrop() async {
    if (!_dirty || _saved.isEmpty && _plan.groups.isEmpty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('¿Descartar cambios?', 'Discard changes?')),
        content: Text(tr('El plan actual no está guardado.', 'The current plan is not saved.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.of('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Descartar', 'Discard'))),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _new() async {
    if (!await _okToDrop()) return;
    if (!mounted) return;
    final picked = await showDialog<_NewChoice>(context: context, builder: (_) => const _NewSignDialog());
    if (picked == null) return;
    _path = null;
    _saved = '';
    _preview = null;
    final plan = picked.template?.start(_plan.settings, es: _es) ??
        SignPlan(title: tr('Letrero nuevo', 'New sign'), settings: _plan.settings);
    _set(plan, rebuild: true);
  }

  Future<void> _open() async {
    if (!await _okToDrop()) return;
    final f = await openFile(acceptedTypeGroups: [_planType]);
    if (f == null) return;
    try {
      final p = SignPlan.fromJsonText(await f.readAsString());
      _path = f.path;
      _saved = p.toJsonText();
      _preview = null;
      _set(p, rebuild: true);
    } catch (e) {
      _snack('${S.of('error')}: $e');
    }
  }

  Future<void> _save({bool as = false}) async {
    var path = _path;
    if (path == null || as) {
      final loc = await getSaveLocation(
          suggestedName: '${_safe(_plan.title)}.pfplan', acceptedTypeGroups: [_planType]);
      if (loc == null) return;
      path = loc.path.endsWith('.pfplan') ? loc.path : '${loc.path}.pfplan';
    }
    await File(path).writeAsString(_plan.toJsonText());
    if (!mounted) return;
    setState(() {
      _path = path;
      _saved = _plan.toJsonText();
    });
    _snack(tr('Guardado: $path', 'Saved: $path'));
  }

  Future<void> _openLibrary() async {
    final lib = await Navigator.of(context)
        .push<ComponentLibrary>(MaterialPageRoute(builder: (_) => LibraryScreen(library: _lib)));
    if (lib != null) {
      _lib = lib;
      _ver++;
      _recalc();
    }
  }

  Future<void> _editCompany() async {
    final co = await showDialog<CompanyProfile>(context: context, builder: (_) => _CompanyDialog(start: _co));
    if (co == null) return;
    setState(() => _co = co);
    await PlannerStore.saveCompany(co);
  }

  Future<void> _importSvg() async {
    final f = await openFile(acceptedTypeGroups: [
      const XTypeGroup(label: 'SVG / DXF', extensions: ['svg', 'dxf']),
    ]);
    if (f == null) return;
    final isDxf = f.name.toLowerCase().endsWith('.dxf');
    SvgDesign d;
    try {
      d = await compute(_readDesign, (isDxf, await f.readAsBytes()));
    } catch (e) {
      _snack('${S.of('error')}: $e');
      return;
    }
    if (!mounted) return;
    final light = _plan.groups.isNotEmpty ? _plan.groups.last.componentId : 'led-ws2812b-5v-60';
    final res = await showDialog<SvgImportResult>(
      context: context,
      builder: (_) => SvgImportDialog(design: d, library: _lib, defaultLight: light),
    );
    if (res == null || res.groups.isEmpty) return;
    final groups = res.groups;
    var p = _plan;
    if (p.groups.length == SignPlan.example().groups.length && p.title == SignPlan.example().title) {
      // Replace the example sign with the real logo.
      p = p.copyWith(groups: const [], extras: const [], title: f.name.replaceAll(RegExp(r'\.(svg|dxf)$', caseSensitive: false), ''));
    }
    _set(p.copyWith(groups: [...p.groups, ...groups], extras: [...p.extras, ...res.extras]), rebuild: true);
    final kind = isDxf ? 'DXF' : 'SVG';
    final more = res.extras.isEmpty ? '' : tr(' + ${res.extras.length} materiales de referencia', ' + ${res.extras.length} reference materials');
    _snack(tr('${groups.length} grupos agregados desde el $kind$more.', '${groups.length} groups added from the $kind$more.'));
  }

  Future<PdfFonts> _fonts() async =>
      PdfFonts.fromBytes(await rootBundle.load('assets/fonts/Inter-400.ttf'), await rootBundle.load('assets/fonts/Inter-600.ttf'));

  Future<void> _exportPdf(String which) async {
    final r = _r;
    if (r == null) return;
    final f = await _fonts();
    final Uint8List bytes;
    final String name;
    switch (which) {
      case 'quote':
        bytes = await quotePdf(r, _co, f, es: _es, preview: _preview);
        name = '${tr('Cotizacion', 'Quote')} ${_safe(_plan.title)}.pdf';
      case 'buy':
        bytes = await shoppingPdf(r, _co, f, es: _es);
        name = '${tr('Lista de compra', 'Shopping list')} ${_safe(_plan.title)}.pdf';
      default:
        bytes = await guidePdf(r, _co, f, es: _es);
        name = '${tr('Guia de armado', 'Assembly guide')} ${_safe(_plan.title)}.pdf';
    }
    if (!_desktop) {
      await _shareFile(bytes, name, 'application/pdf');
      return;
    }
    final loc = await getSaveLocation(
        suggestedName: name, acceptedTypeGroups: [const XTypeGroup(label: 'PDF', extensions: ['pdf'])]);
    if (loc == null) return;
    final path = loc.path.toLowerCase().endsWith('.pdf') ? loc.path : '${loc.path}.pdf';
    await File(path).writeAsBytes(bytes);
    _snack(tr('PDF guardado: $path', 'PDF saved: $path'));
    try {
      if (Platform.isWindows) await Process.run('explorer', [path]);
    } catch (_) {}
  }

  /// Phones: the file goes to WhatsApp, mail, Drive... through the share
  /// sheet (a temp copy; Android cleans the cache folder).
  Future<void> _shareFile(Uint8List bytes, String name, String mime) async {
    Directory? dir;
    try {
      dir = await Directory.systemTemp.createTemp('pfshare');
      final path = '${dir.path}/$name';
      await File(path).writeAsBytes(bytes);
      if (!mounted) return;
      // iPad shows the sheet as a popover and needs a place to point at.
      final box = context.findRenderObject() as RenderBox?;
      final origin = box == null ? const Rect.fromLTWH(0, 0, 1, 1) : box.localToGlobal(Offset.zero) & box.size;
      await share.SharePlus.instance.share(share.ShareParams(
          files: [share.XFile(path, mimeType: mime)], subject: name, sharePositionOrigin: origin));
    } on Exception catch (e) {
      _snack('${S.of('error')}: $e');
    } finally {
      // iOS does not clean its temp folder and quotes hold client data. On
      // Android the target app may read the file after the sheet closes;
      // the system cleans the cache folder there.
      if (Platform.isIOS) {
        try {
          await dir?.delete(recursive: true);
        } on FileSystemException {
          // Nothing to do: the file stays until iOS removes the app's temp.
        }
      }
    }
  }

  Future<void> _sharePlan() =>
      _shareFile(utf8.encode(_plan.toJsonText()), '${_safe(_plan.title)}.pfplan', 'application/json');

  // ---------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final narrow = MediaQuery.sizeOf(context).width < _narrowWidth;
    final canScan = widget.onScanGroups != null && r != null && r.scanGroups().isNotEmpty;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (await _okToDrop() && context.mounted) {
          _saved = _plan.toJsonText();
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            '${narrow ? '' : '${tr('Planificador', 'Planner')} · '}${_plan.title.isEmpty ? tr('sin nombre', 'untitled') : _plan.title}${_dirty ? ' •' : ''}',
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(tooltip: tr('Nuevo', 'New'), icon: const Icon(Icons.note_add_outlined), onPressed: _new),
            IconButton(tooltip: tr('Abrir', 'Open'), icon: const Icon(Icons.folder_open_outlined), onPressed: _open),
            if (_desktop) ...[
              IconButton(tooltip: tr('Guardar', 'Save'), icon: const Icon(Icons.save_outlined), onPressed: () => _save()),
              IconButton(tooltip: tr('Guardar como…', 'Save as…'), icon: const Icon(Icons.save_as_outlined), onPressed: () => _save(as: true)),
            ],
            if (narrow)
              PopupMenuButton<String>(
                tooltip: tr('Más', 'More'),
                onSelected: (v) => switch (v) {
                  'lib' => _openLibrary(),
                  'company' => _editCompany(),
                  'share' => _sharePlan(),
                  _ => widget.onScanGroups?.call(r!.scanGroups()),
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'lib', child: Text(tr('Biblioteca', 'Library'))),
                  PopupMenuItem(value: 'company', child: Text(tr('Mi empresa', 'My company'))),
                  if (!_desktop) PopupMenuItem(value: 'share', child: Text(tr('Compartir plan (.pfplan)', 'Share plan (.pfplan)'))),
                  if (canScan) PopupMenuItem(value: 'scan', child: Text(tr('Escanear este plan', 'Scan this plan'))),
                ],
              )
            else ...[
              const VerticalDivider(width: 16, indent: 12, endIndent: 12),
              TextButton.icon(icon: const Icon(Icons.inventory_2_outlined), label: Text(tr('Biblioteca', 'Library')), onPressed: _openLibrary),
              TextButton.icon(icon: const Icon(Icons.business_outlined), label: Text(tr('Mi empresa', 'My company')), onPressed: _editCompany),
              if (!_desktop)
                IconButton(tooltip: tr('Compartir plan', 'Share plan'), icon: const Icon(Icons.share_outlined), onPressed: _sharePlan),
              if (canScan)
                TextButton.icon(
                  icon: const Icon(Icons.grid_view),
                  label: Text(tr('Escanear este plan', 'Scan this plan')),
                  onPressed: () => widget.onScanGroups!(r.scanGroups()),
                ),
            ],
            const SizedBox(width: 8),
          ],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: tr('1 · Letrero', '1 · Sign')),
              Tab(text: tr('2 · Resultado', '2 · Result')),
              Tab(text: tr('3 · Compras', '3 · Shopping')),
              Tab(text: tr('4 · Cotización', '4 · Quote')),
              Tab(text: tr('5 · Guía de armado', '5 · Assembly guide')),
              Tab(text: tr('6 · Mapa y vista de noche', '6 · Map and night view')),
            ],
          ),
        ),
        body: _loading || r == null
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                _summaryBar(r),
                Expanded(
                  child: TabBarView(controller: _tabs, children: [
                    _signTab(r),
                    _resultTab(r),
                    _buyTab(r),
                    _quoteTab(r),
                    _guideTab(r),
                    MapTab(
                      result: r,
                      wled: widget.wled,
                      onFacade: (v) => _set(_plan.copyWith(facade: v)),
                      onPreview: (png) => setState(() => _preview = png),
                    ),
                  ]),
                ),
              ]),
      ),
    );
  }

  Widget _summaryBar(PlanResult r) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    Widget tile(String label, String value, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: t.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
            Text(value, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: color)),
          ]),
        );
    final serious = r.warnings.where((w) => w.serious).length;
    final narrow = MediaQuery.sizeOf(context).width < _narrowWidth;
    final total = tile(tr('Total cliente', 'Client total'),
        money(r.total, currency: _plan.settings.currency, usdRate: _plan.settings.usdRate), color: cs.primary);
    return Material(
      color: cs.surfaceContainerLow,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          if (narrow) total,
          tile(tr('Píxeles', 'Pixels'), '${r.pixels}'),
          tile('LED', '${r.leds}'),
          tile(tr('Metros', 'Metres'), num2(r.metres, spanish: _es)),
          tile(tr('Potencia máx.', 'Max power'), '${r.maxWatts.round()} W'),
          tile(tr('Fuentes', 'Supplies'), r.psus.isEmpty ? '—' : r.psus.map((b) => '${b.count}×${b.psu.spec('watts').round()} W').join(' + ')),
          tile(tr('Controlador', 'Controller'), r.controller == null ? '—' : '${r.controllerCount}× ${r.controller!.brand.isEmpty ? r.controller!.name.split(' ').take(2).join(' ') : r.controller!.brand}'),
          tile(tr('Costo materiales', 'Parts cost'), money(r.partsCost)),
          if (!narrow) total,
          if (r.warnings.isNotEmpty)
            tile(tr('Avisos', 'Warnings'), '${r.warnings.length}', color: serious > 0 ? cs.error : Colors.orange),
        ]),
      ),
    );
  }

  // ---------------------------------------------------------- tab 1: sign

  Widget _numField(String label, double v, void Function(double) set,
          {String suffix = '', double width = 120, int decimals = 2, String? key}) =>
      SizedBox(
        width: width,
        child: TextFormField(
          key: ValueKey('${key ?? label}-$_ver'),
          initialValue: v == 0 ? '' : num2(v, decimals: decimals, spanish: _es),
          decoration: InputDecoration(labelText: label, suffixText: suffix, isDense: true),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (s) => set(parseNumber(s) ?? 0),
        ),
      );

  Widget _textField(String label, String v, void Function(String) set, {double? width, String? key, int lines = 1}) {
    final f = TextFormField(
      key: ValueKey('${key ?? label}-$_ver'),
      initialValue: v,
      maxLines: lines,
      decoration: InputDecoration(labelText: label, isDense: true),
      onChanged: set,
    );
    return width == null ? f : SizedBox(width: width, child: f);
  }

  Widget _section(String title, List<Widget> children, {Widget? trailing}) {
    final t = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(title, style: t.titleMedium)), ?trailing]),
          const SizedBox(height: 10),
          ...children,
        ]),
      ),
    );
  }

  Widget _signTab(PlanResult r) {
    final lights = [for (final c in _lib.items) if (c.cat.isLight) c];
    return ListView(padding: const EdgeInsets.all(16), children: [
      // The first thing a sign maker does: bring in the drawing. Kept at
      // the top, the button below the groups was off screen (Mamfred).
      if (_desktop)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilledButton.icon(
              key: const ValueKey('import-top'),
              icon: const Icon(Icons.draw_outlined),
              label: Text(tr('Importar mi diseño (SVG o DXF)', 'Import my design (SVG or DXF)')),
              onPressed: _importSvg,
            ),
            Text(tr('El archivo de Illustrator o Aspire. Reemplaza el letrero de ejemplo.',
                    'The Illustrator or Aspire file. Replaces the example sign.'),
                style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      _section(tr('Proyecto', 'Project'), [
        Wrap(spacing: 12, runSpacing: 12, children: [
          _textField(tr('Nombre del letrero', 'Sign name'), _plan.title, (v) => _set(_plan.copyWith(title: v)), width: 260),
          _textField(tr('Cliente', 'Client'), _plan.client, (v) => _set(_plan.copyWith(client: v)), width: 220),
          _textField(tr('Contacto', 'Contact'), _plan.clientContact, (v) => _set(_plan.copyWith(clientContact: v)), width: 220),
          _textField(tr('Lugar', 'Place'), _plan.location, (v) => _set(_plan.copyWith(location: v)), width: 200),
          _numField(tr('Ancho', 'Width'), _plan.widthCm, (v) => _set(_plan.copyWith(widthCm: v)), suffix: 'cm', decimals: 0),
          _numField(tr('Alto', 'Height'), _plan.heightCm, (v) => _set(_plan.copyWith(heightCm: v)), suffix: 'cm', decimals: 0),
        ]),
      ]),
      _section(
        tr('Grupos (en el orden del cable de datos)', 'Groups (in data cable order)'),
        [
          Text(
            tr('Un grupo = el logo, una letra, una línea de neón… El primero va conectado al controlador.',
                'A group = the logo, one letter, a neon line… The first one connects to the controller.'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < _plan.groups.length; i++) _groupRow(i, lights, r),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.add),
              label: Text(tr('Agregar grupo', 'Add group')),
              onPressed: () => _set(
                  _plan.copyWith(groups: [
                    ..._plan.groups,
                    PlanGroup(
                        name: '${tr('Grupo', 'Group')} ${_plan.groups.length + 1}',
                        componentId: _plan.groups.isNotEmpty ? _plan.groups.last.componentId : 'led-ws2812b-5v-60',
                        lengthM: 1),
                  ]),
                  rebuild: true),
            ),
            if (_desktop)
              OutlinedButton.icon(
                icon: const Icon(Icons.draw_outlined),
                label: Text(tr('Importar logo SVG o DXF (Illustrator / Aspire)', 'Import SVG or DXF logo (Illustrator / Aspire)')),
                onPressed: _importSvg,
              ),
          ]),
        ],
      ),
      _section(
        tr('Materiales y extras', 'Materials and extras'),
        [
          Text(tr('Cualquier producto de la biblioteca: PVC, acrílico, perfil, instalación, traslado…',
                  'Any library item: PVC, acrylic, profile, installation, transport…'),
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          for (var i = 0; i < _plan.extras.length; i++) _extraRow(i),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.add),
            label: Text(tr('Agregar extra', 'Add extra')),
            onPressed: () => _set(_plan.copyWith(extras: [..._plan.extras, const PlanExtra('mat-pvc-5mm', 1)]), rebuild: true),
          ),
        ],
      ),
      _section(tr('Electrónica', 'Electronics'), [
        Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 340,
            child: DropdownButtonFormField<String>(
              key: ValueKey('ctl-$_ver'),
              initialValue: _plan.settings.controllerId,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Controlador', 'Controller'), isDense: true),
              items: [
                DropdownMenuItem(value: '', child: Text(tr('Automático (el más barato que sirve)', 'Automatic (cheapest that fits)'))),
                for (final c in _lib.ofCat(CompCat.controller)) DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => _settings({'controllerId': v ?? ''}),
            ),
          ),
          _check(tr('Música (micrófono)', 'Music (mic)'), _plan.settings.needMic, (v) => _settings({'needMic': v})),
          _check(tr('Horario sin internet (reloj)', 'Offline schedule (clock)'), _plan.settings.needClock, (v) => _settings({'needClock': v})),
          _check(tr('Conectores entre grupos', 'Connectors between groups'), _plan.settings.connectors, (v) => _settings({'connectors': v})),
          _check(tr('Caja para el controlador', 'Controller box'), _plan.settings.enclosure, (v) => _settings({'enclosure': v})),
          _numField(tr('Relés extra (humo, focos)', 'Extra relays (smoke, lights)'), _plan.settings.extraRelays.toDouble(),
              (v) => _settings({'extraRelays': v.round()}), width: 200, decimals: 0),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 12, children: [
          _numField(tr('Brillo máx. WLED', 'WLED max brightness'), _plan.settings.brightness * 100,
              (v) => _settings({'brightness': v / 100}), suffix: '%', width: 170, decimals: 0),
          _numField(tr('Carga máx. de fuente', 'Max supply load'), _plan.settings.psuLoad * 100,
              (v) => _settings({'psuLoad': v / 100}), suffix: '%', width: 170, decimals: 0),
          _numField(tr('Fuente → inyección', 'Supply → feed'), _plan.settings.feedCableM,
              (v) => _settings({'feedCableM': v}), suffix: 'm', width: 160),
          _numField(tr('Controlador → 1er LED', 'Controller → 1st LED'), _plan.settings.dataCableM,
              (v) => _settings({'dataCableM': v}), suffix: 'm', width: 170),
          _numField(tr('Salto entre grupos', 'Jump between groups'), _plan.settings.jumpCableM,
              (v) => _settings({'jumpCableM': v}), suffix: 'm', width: 160),
          _numField(tr('Caída de voltaje máx.', 'Max voltage drop'), _plan.settings.maxDrop * 100,
              (v) => _settings({'maxDrop': v / 100}), suffix: '%', width: 170, decimals: 1),
        ]),
      ]),
    ]);
  }

  Widget _check(String label, bool v, void Function(bool) set) => Row(mainAxisSize: MainAxisSize.min, children: [
        Checkbox(value: v, onChanged: (x) => set(x ?? false)),
        Text(label),
      ]);

  Widget _groupRow(int i, List<Component> lights, PlanResult r) {
    final g = _plan.groups[i];
    final light = _lib.byId(g.componentId);
    final gr = i < r.groups.length ? r.groups[i] : null;
    final isModule = light?.cat == CompCat.module;
    final mode = isModule ? GroupMode.units : (g.mode == GroupMode.units ? GroupMode.outline : g.mode);
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
      decoration: BoxDecoration(border: Border.all(color: cs.outlineVariant), borderRadius: BorderRadius.circular(10)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        SizedBox(width: 26, child: Text('${i + 1}', style: t.titleSmall?.copyWith(color: cs.onSurfaceVariant))),
        Expanded(
          child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            _textField(tr('Nombre', 'Name'), g.name, (v) => _setGroup(i, g.copyWith(name: v)), width: 150, key: 'gn$i'),
            SizedBox(
              width: 300,
              child: DropdownButtonFormField<String>(
                key: ValueKey('gl$i-$_ver'),
                initialValue: light == null ? null : g.componentId,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('Luz', 'Light'), isDense: true),
                items: [for (final c in lights) DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis))],
                onChanged: (v) {
                  final nl = _lib.byId(v ?? '');
                  _setGroup(i, g.copyWith(componentId: v, mode: nl?.cat == CompCat.module ? GroupMode.units : (g.mode == GroupMode.units ? GroupMode.outline : g.mode)));
                  setState(() => _ver++);
                },
              ),
            ),
            if (!isModule)
              SegmentedButton<GroupMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: GroupMode.outline, label: Text(tr('Contorno', 'Outline'))),
                  ButtonSegment(value: GroupMode.fill, label: Text(tr('Relleno', 'Fill'))),
                ],
                selected: {mode},
                onSelectionChanged: (v) {
                  _setGroup(i, g.copyWith(mode: v.first));
                  setState(() => _ver++);
                },
              ),
            if (mode == GroupMode.outline)
              _numField(tr('Largo', 'Length'), g.lengthM, (v) => _setGroup(i, g.copyWith(lengthM: v)), suffix: 'm', key: 'glen$i', decimals: 3),
            if (mode == GroupMode.fill) ...[
              _numField(tr('Área', 'Area'), g.areaM2, (v) => _setGroup(i, g.copyWith(areaM2: v)), suffix: 'm²', key: 'garea$i', decimals: 4),
              _numField(tr('Columnas cada', 'Columns every'), g.spacingCm, (v) => _setGroup(i, g.copyWith(spacingCm: v)), suffix: 'cm', key: 'gsp$i', width: 110),
            ],
            if (mode == GroupMode.units)
              _numField(tr('Cantidad', 'Quantity'), g.units.toDouble(), (v) => _setGroup(i, g.copyWith(units: v.round())), key: 'gu$i', decimals: 0),
            _numField(tr('Copias', 'Copies'), g.copies.toDouble(), (v) => _setGroup(i, g.copyWith(copies: v.round().clamp(1, 999))),
                key: 'gc$i', width: 80, decimals: 0),
            if (light != null && !light.addressable)
              _check(tr('Con relé', 'On relay'), g.onRelay, (v) => _setGroup(i, g.copyWith(onRelay: v))),
            // Only strip with addressable pixels can be drawn LED by LED.
            if (light != null && !isModule && light.spec('pixelsPerM') > 0)
              OutlinedButton.icon(
                icon: Icon(g.hasStrip ? Icons.edit : Icons.draw, size: 18),
                label: Text(g.hasStrip ? tr('Cinta dibujada', 'Strip drawn') : tr('Dibujar la cinta', 'Draw the strip')),
                onPressed: () => _drawStrip(i, light),
              ),
            if (gr != null && gr.light != null)
              Text(
                gr.addressable
                    ? '${gr.pixels} px · ${gr.watts.round()} W · N° ${gr.firstPixel}–${gr.lastPixel}'
                    : '${tr('un color', 'one colour')} · ${gr.watts.round()} W',
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
          ]),
        ),
        Column(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: tr('Subir', 'Move up'),
            icon: const Icon(Icons.arrow_upward, size: 18),
            onPressed: i == 0 ? null : () => _move(i, -1),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: tr('Bajar', 'Move down'),
            icon: const Icon(Icons.arrow_downward, size: 18),
            onPressed: i == _plan.groups.length - 1 ? null : () => _move(i, 1),
          ),
        ]),
        IconButton(
          tooltip: tr('Borrar', 'Delete'),
          icon: const Icon(Icons.delete_outline),
          onPressed: () => _set(_plan.copyWith(groups: [..._plan.groups]..removeAt(i)), rebuild: true),
        ),
      ]),
    );
  }

  /// "Dibujar la cinta": strip drawn over the drawing decides the LEDs.
  Future<void> _drawStrip(int i, Component light) async {
    final g = _plan.groups[i];
    final out = await showDialog<PlanGroup>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StripDrawDialog(
        group: g,
        light: light,
        context: [
          for (var j = 0; j < _plan.groups.length; j++)
            if (j != i) ..._plan.groups[j].shape,
        ],
        signMm: Size(math.max(100, _plan.widthCm * 10), math.max(100, _plan.heightCm * 10)),
      ),
    );
    if (out == null || !mounted) return;
    _setGroup(i, out);
    setState(() => _ver++);
  }

  void _move(int i, int d) {
    final gs = [..._plan.groups];
    final g = gs.removeAt(i);
    gs.insert(i + d, g);
    _set(_plan.copyWith(groups: gs), rebuild: true);
  }

  Widget _extraRow(int i) {
    final e = _plan.extras[i];
    final c = _lib.byId(e.componentId);
    final all = [for (final x in _lib.items) if (!x.cat.isLight) x];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            key: ValueKey('ex$i-$_ver'),
            initialValue: c == null ? null : e.componentId,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Producto', 'Item'), isDense: true),
            items: [
              for (final x in all)
                DropdownMenuItem(value: x.id, child: Text('${x.cat.label(_es)} · ${x.name}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) {
              final xs = [..._plan.extras];
              xs[i] = PlanExtra(v ?? e.componentId, e.qty, notes: e.notes);
              _set(_plan.copyWith(extras: xs));
            },
          ),
        ),
        const SizedBox(width: 10),
        _numField(tr('Cantidad', 'Quantity'), e.qty, (v) {
          final xs = [..._plan.extras];
          xs[i] = PlanExtra(e.componentId, v, notes: e.notes);
          _set(_plan.copyWith(extras: xs));
        }, suffix: c?.unitOrDefault ?? '', key: 'exq$i', width: 130, decimals: 3),
        IconButton(
          icon: const Icon(Icons.delete_outline),
          onPressed: () => _set(_plan.copyWith(extras: [..._plan.extras]..removeAt(i)), rebuild: true),
        ),
      ]),
    );
  }

  // -------------------------------------------------------- tab 2: result

  Widget _resultTab(PlanResult r) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    Widget chip(String s, Color bg, {Color fg = Colors.white}) => Container(
          margin: const EdgeInsets.only(right: 6, bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
          child: Text(s, style: TextStyle(color: fg, fontSize: 12)),
        );
    final pins = outputPins(r.controller);
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (r.warnings.isNotEmpty)
        _section(tr('Avisos', 'Warnings'), [
          for (final w in r.warnings)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(w.serious ? Icons.error_outline : Icons.info_outline, color: w.serious ? cs.error : Colors.orange),
              title: Text(w.text(_es)),
            ),
        ]),
      _section(tr('Esquema', 'Diagram'), [
        if (r.controller != null) Text('${r.controllerCount} × ${r.controller!.name}', style: t.titleSmall),
        const SizedBox(height: 8),
        for (final o in r.outputs)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 190,
                child: chip('${tr('Salida', 'Output')} ${o.index + 1}${o.port < pins.length ? ' · ${pins[o.port]}' : ''} · ${o.volts.round()} V · ${o.pixels} px', cs.primary)),
            Expanded(
                child: Wrap(children: [
              for (var i = 0; i < o.pieces.length; i++)
                chip('${o.pieces[i].name} (${o.pieces[i].count})${i < o.pieces.length - 1 ? ' →' : ''}', cs.surfaceContainerHigh, fg: cs.onSurface),
            ])),
          ]),
        for (var b = 0; b < r.psus.length; b++)
          for (var u = 0; u < r.psus[b].count; u++)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 190, child: chip('${r.psus[b].psu.spec('watts').round()} W ${r.psus[b].volts.round()} V #${u + 1}', Colors.orange.shade700)),
              Expanded(
                child: Wrap(children: [
                  for (var i = 0; i < r.feeds.length; i++)
                    if (psuOf(r.feeds[i]).bank == b && psuOf(r.feeds[i]).unit == u)
                      chip(
                          '${tr('Iny.', 'Feed')} ${i + 1}: ${r.groups[r.feeds[i].groupIndex].group.name} · ${num2(r.feeds[i].amps, decimals: 1, spanish: _es)} A · ${tr('fusible', 'fuse')} ${num2(r.feeds[i].fuseAmps, decimals: 1, spanish: _es)} A',
                          Colors.orange.shade50,
                          fg: Colors.black87),
                ]),
              ),
            ]),
      ]),
      _section(tr('Energía', 'Energy'), [
        Text(tr(
            'Máximo ${r.maxWatts.round()} W (todo blanco). Con shows normales ~${r.avgWatts.round()} W → ${num2(r.kwhPerMonth, decimals: 1)} kWh al mes ≈ ${money(r.energyCostPerMonth)}.',
            'Max ${r.maxWatts.round()} W (all white). With normal shows ~${r.avgWatts.round()} W → ${num2(r.kwhPerMonth, decimals: 1, spanish: false)} kWh per month ≈ ${money(r.energyCostPerMonth)}.')),
        if (NeonComparison.of(r) case final neon?) ...[
          const SizedBox(height: 6),
          Text(
              tr('Argumento de venta: un neón de vidrio del mismo largo (${num2(neon.metres, decimals: 1)} m) gastaría ≈ ${money(neon.glassCostPerMonth)} al mes. Este letrero gasta ${neon.percentLess} % menos: el cliente ahorra ≈ ${money(neon.savingPerYear)} al año. Sale en la cotización.',
                  'Sales point: glass neon of the same length (${num2(neon.metres, decimals: 1, spanish: false)} m) would cost ≈ ${money(neon.glassCostPerMonth)} a month. This sign uses ${neon.percentLess} % less: the client saves ≈ ${money(neon.savingPerYear)} a year. It is printed on the quote.'),
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 10),
        Wrap(spacing: 12, runSpacing: 12, children: [
          _numField(tr('Horas al día', 'Hours a day'), _plan.settings.hoursPerDay, (v) => _settings({'hoursPerDay': v}), suffix: 'h', decimals: 1),
          _numField(tr('Uso promedio', 'Average use'), _plan.settings.avgLoad * 100, (v) => _settings({'avgLoad': v / 100}), suffix: '%', decimals: 0),
          _numField(tr('Precio kWh', 'kWh price'), _plan.settings.kwhPrice, (v) => _settings({'kwhPrice': v}), suffix: '\$', decimals: 0),
        ]),
      ]),
    ]);
  }

  // ------------------------------------------------------ tab 3: shopping

  Widget _buyTab(PlanResult r) {
    final t = Theme.of(context).textTheme;
    final s = _plan.settings;
    final by = r.bySupplier();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(child: Text('${tr('Costo total de materiales', 'Total parts cost')}: ${money(r.partsCost)}', style: t.titleMedium)),
        FilledButton.icon(
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(tr('Lista de compra PDF', 'Shopping list PDF')),
              onPressed: () => _exportPdf('buy')),
      ]),
      const SizedBox(height: 12),
      for (final sup in by.keys)
        _section(
          '$sup · ${money(by[sup]!.fold(0.0, (a, l) => a + l.costClp(s.usdRate, s.chargeFullPacks)))}',
          [
            for (final l in by[sup]!)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(l.comp.name),
                subtitle: Text('${tr('Usa', 'Uses')} ${num2(l.qty, spanish: _es)} ${l.comp.unitOrDefault}'
                    '${l.comp.pack > 1 ? ' → ${tr('comprar', 'buy')} ${l.packs} × ${num2(l.comp.pack, spanish: _es)}' : ''} · ${l.why}'),
                trailing: Text(money(l.costClp(s.usdRate, s.chargeFullPacks)), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              ),
          ],
        ),
      Text(tr('Para cambiar precios o agregar tus productos abre la Biblioteca.', 'To change prices or add your own items open the Library.'),
          style: t.bodySmall),
    ]);
  }

  // --------------------------------------------------------- tab 4: quote

  Widget _quoteTab(PlanResult r) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final s = _plan.settings;
    String m(double v) => money(v, currency: s.currency, usdRate: s.usdRate);
    final totals = r.sectionTotals(_es);
    final drawn = _plan.groups.any((g) => g.hasShape);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [
          Icon(_preview != null || drawn ? Icons.image_outlined : Icons.info_outline, size: 18, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _preview != null
                  ? tr('El PDF lleva la vista de noche de la pestaña 6.', 'The PDF shows the night view from tab 6.')
                  : drawn
                      ? tr('El PDF lleva el dibujo del letrero encendido. Para la foto de la fachada: pestaña 6, «Usar esta vista en la cotización».',
                          'The PDF shows the lit sign drawing. For the facade photo: tab 6, "Use this view in the quote".')
                      : tr('Importa el SVG del letrero para que el PDF muestre cómo se verá.',
                          'Import the SVG of the sign so the PDF shows how it will look.'),
              style: t.bodySmall,
            ),
          ),
          if (_preview != null) TextButton(onPressed: () => setState(() => _preview = null), child: Text(tr('Quitar', 'Remove'))),
        ]),
      ),
      _section(tr('Precio', 'Pricing'), [
        Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          _textField(tr('N° de cotización', 'Quote number'), _plan.quoteNumber, (v) => _set(_plan.copyWith(quoteNumber: v)), width: 150),
          _numField(tr('Margen sobre materiales', 'Margin on parts'), s.margin * 100, (v) => _settings({'margin': v / 100}), suffix: '%', width: 200, decimals: 0),
          _numField(tr('Valor hora', 'Hourly rate'), s.hourRate, (v) => _settings({'hourRate': v}), suffix: '\$', width: 140, decimals: 0),
          _numField(tr('Diseño (fijo)', 'Design (fixed)'), s.designFee, (v) => _settings({'designFee': v}), suffix: '\$', width: 150, decimals: 0),
          _numField(tr('IVA', 'Tax'), s.tax * 100, (v) => _settings({'tax': v / 100}), suffix: '%', width: 100, decimals: 1),
          _numField(tr('Validez', 'Valid for'), s.validityDays.toDouble(), (v) => _settings({'validityDays': v.round()}), suffix: tr('días', 'days'), width: 120, decimals: 0),
          _numField('US\$ → CLP', s.usdRate, (v) => _settings({'usdRate': v}), width: 120, decimals: 0),
          SizedBox(
            width: 140,
            child: DropdownButtonFormField<String>(
              initialValue: s.currency == 'USD' ? 'USD' : 'CLP',
              decoration: InputDecoration(labelText: tr('Moneda del PDF', 'PDF currency'), isDense: true),
              items: const [DropdownMenuItem(value: 'CLP', child: Text('CLP \$')), DropdownMenuItem(value: 'USD', child: Text('US\$'))],
              onChanged: (v) => _settings({'currency': v ?? 'CLP'}),
            ),
          ),
          _check(tr('Cobrar rollos completos', 'Charge whole rolls'), s.chargeFullPacks, (v) => _settings({'chargeFullPacks': v})),
          _check(tr('Detalle por producto en el PDF', 'Item detail in the PDF'), s.showDetail, (v) => _settings({'showDetail': v})),
        ]),
        const SizedBox(height: 12),
        Text(tr('Horas de trabajo', 'Work hours'), style: t.labelLarge),
        const SizedBox(height: 8),
        Wrap(spacing: 12, runSpacing: 12, children: [
          _numField(tr('Preparar', 'Setup'), s.hoursSetup, (v) => _settings({'hoursSetup': v}), suffix: 'h', decimals: 2),
          _numField(tr('Por metro de cinta', 'Per metre of strip'), s.hoursPerMetre, (v) => _settings({'hoursPerMetre': v}), suffix: 'h', width: 170, decimals: 2),
          _numField(tr('Por grupo (soldar)', 'Per group (solder)'), s.hoursPerGroup, (v) => _settings({'hoursPerGroup': v}), suffix: 'h', width: 170, decimals: 2),
          _numField(tr('Instalación', 'Installation'), s.hoursInstall, (v) => _settings({'hoursInstall': v}), suffix: 'h', decimals: 2),
        ]),
      ]),
      _section(tr('Resumen para el cliente', 'Client summary'), [
        for (final sec in QuoteSection.values)
          if ((totals[sec] ?? 0) > 0)
            Row(children: [Expanded(child: Text(sec.label(_es))), Text(m(totals[sec]!))]),
        const Divider(height: 20),
        Row(children: [Expanded(child: Text(tr('Neto', 'Net'))), Text(m(r.subtotal))]),
        Row(children: [Expanded(child: Text('${tr('IVA', 'Tax')} ${num2(s.tax * 100, decimals: 1, spanish: _es)} %')), Text(m(r.taxAmount))]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: Text('Total', style: t.titleLarge)),
          Text(m(r.total), style: t.titleLarge?.copyWith(color: cs.primary, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 8),
        Text(
            tr('Tu ganancia: ${money(r.profit)} (materiales ${money(r.partsCost)} → ${money(r.partsPrice)}, mano de obra ${num2(r.labourHours, decimals: 1)} h).',
                'Your profit: ${money(r.profit)} (parts ${money(r.partsCost)} → ${money(r.partsPrice)}, labour ${num2(r.labourHours, decimals: 1, spanish: false)} h).'),
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
      ]),
      Wrap(spacing: 10, runSpacing: 10, children: [
          FilledButton.icon(icon: const Icon(Icons.picture_as_pdf), label: Text(tr('Cotización PDF', 'Quote PDF')), onPressed: () => _exportPdf('quote')),
          OutlinedButton.icon(icon: const Icon(Icons.business_outlined), label: Text(tr('Logo y datos de mi empresa', 'My logo and company data')), onPressed: _editCompany),
        ]),
    ]);
  }

  // --------------------------------------------------------- tab 5: guide

  Widget _guideTab(PlanResult r) {
    final t = Theme.of(context).textTheme;
    final steps = buildGuide(r, es: _es);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
              icon: const Icon(Icons.picture_as_pdf_outlined), label: Text(tr('Guía de armado PDF', 'Assembly guide PDF')), onPressed: () => _exportPdf('guide')),
        ),
      for (final st in steps)
        _section(st.title, [
          for (final l in st.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('•  '), Expanded(child: Text(l))]),
            ),
          if (st.table.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingTextStyle: t.labelLarge,
                columns: [for (final h in st.tableHead) DataColumn(label: Text(h))],
                rows: [for (final row in st.table) DataRow(cells: [for (final c in row) DataCell(Text(c))])],
              ),
            ),
        ]),
    ]);
  }
}

String _safe(String s) => (s.isEmpty ? 'Letrero' : s).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

/// Company data and logo for the quote header.
class _CompanyDialog extends StatefulWidget {
  final CompanyProfile start;
  const _CompanyDialog({required this.start});

  @override
  State<_CompanyDialog> createState() => _CompanyDialogState();
}

class _CompanyDialogState extends State<_CompanyDialog> {
  late CompanyProfile _c = widget.start;

  Widget _f(String label, String v, CompanyProfile Function(String) set, {int lines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextFormField(
          initialValue: v,
          maxLines: lines,
          decoration: InputDecoration(labelText: label, isDense: true),
          onChanged: (x) => _c = set(x),
        ),
      );

  Future<void> _logo() async {
    final f = await openFile(acceptedTypeGroups: [const XTypeGroup(label: 'PNG / JPG', extensions: ['png', 'jpg', 'jpeg'])]);
    if (f == null) return;
    final bytes = await f.readAsBytes();
    if (bytes.length > 1500000) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Logo muy pesado (máx. 1,5 MB).', 'Logo too big (max 1.5 MB).'))));
      }
      return;
    }
    setState(() => _c = _c.copyWith(logoBase64: base64Encode(bytes)));
  }

  @override
  Widget build(BuildContext context) {
    Uint8List? logo;
    try {
      if (_c.logoBase64.isNotEmpty) logo = base64Decode(_c.logoBase64);
    } catch (_) {}
    return AlertDialog(
      title: Text(tr('Mi empresa (encabezado de la cotización)', 'My company (quote header)')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Container(
                width: 140,
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.outlineVariant), borderRadius: BorderRadius.circular(8)),
                child: logo == null ? Text(tr('Sin logo', 'No logo')) : Image.memory(logo, fit: BoxFit.contain),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(icon: const Icon(Icons.image_outlined), label: Text(tr('Elegir logo', 'Pick logo')), onPressed: _logo),
              if (logo != null)
                TextButton(onPressed: () => setState(() => _c = _c.copyWith(logoBase64: '')), child: Text(tr('Quitar', 'Remove'))),
            ]),
            const SizedBox(height: 12),
            _f(tr('Nombre', 'Name'), _c.name, (v) => _c.copyWith(name: v)),
            _f('RUT', _c.taxId, (v) => _c.copyWith(taxId: v)),
            _f(tr('Teléfono', 'Phone'), _c.phone, (v) => _c.copyWith(phone: v)),
            _f('Email', _c.email, (v) => _c.copyWith(email: v)),
            _f(tr('Dirección', 'Address'), _c.address, (v) => _c.copyWith(address: v)),
            _f('Web / Instagram', _c.web, (v) => _c.copyWith(web: v)),
            _f(tr('Condiciones (al final de la cotización)', 'Terms (end of the quote)'), _c.terms, (v) => _c.copyWith(terms: v), lines: 3),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(S.of('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(context, _c), child: Text(tr('Guardar', 'Save'))),
      ],
    );
  }
}

/// What "Nuevo" starts from: an empty plan ([template] null) or a template.
class _NewChoice {
  final PlanTemplate? template;
  const _NewChoice(this.template);
}

/// Picks an empty sign or one of the ready templates.
class _NewSignDialog extends StatelessWidget {
  const _NewSignDialog();

  @override
  Widget build(BuildContext context) {
    final es = _es;
    return SimpleDialog(
      title: Text(tr('Letrero nuevo', 'New sign')),
      children: [
        _option(context, Icons.crop_square, tr('Vacío', 'Empty'),
            tr('Empieza de cero o importa tu SVG.', 'Start from scratch or import your SVG.'), const _NewChoice(null)),
        const Divider(),
        for (final t in planTemplates)
          _option(context, _icon(t.id), t.label(es), t.description(es), _NewChoice(t)),
      ],
    );
  }

  static IconData _icon(String id) => switch (id) {
        'letters' => Icons.text_fields,
        'lightbox' => Icons.wb_iridescent_outlined,
        'neon' => Icons.gesture,
        'pixels' => Icons.grid_on,
        'facade' => Icons.storefront_outlined,
        _ => Icons.lightbulb_outline,
      };

  Widget _option(BuildContext context, IconData icon, String title, String desc, _NewChoice choice) =>
      ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(desc),
        onTap: () => Navigator.of(context).pop(choice),
      );
}

/// Reads an SVG or DXF off the UI thread. Old AutoCAD DXF files are ANSI
/// (Windows-1252), not UTF-8, so those fall back to Latin-1.
SvgDesign _readDesign((bool, Uint8List) file) {
  final (isDxf, bytes) = file;
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    text = latin1.decode(bytes);
  }
  return isDxf ? readDxf(text) : readSvg(text);
}
