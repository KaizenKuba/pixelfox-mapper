import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import '../studio/studio_common.dart';
import 'planner_store.dart';

bool get _es => S.lang.value == 'es';

/// The library file lives on the PC; on the phone it is read-only.
bool get _desktop => PlannerStore.dir != null;

/// The component library: everything the planner can use. The installer
/// adds his own LEDs, boards, supplies and prices; edits to a default
/// item make it his own copy. Import / export as CSV for Excel.
class LibraryScreen extends StatefulWidget {
  final ComponentLibrary library;
  const LibraryScreen({super.key, required this.library});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> with LangAware {
  late ComponentLibrary _lib = widget.library;
  CompCat? _cat;
  String _q = '';

  List<Component> get _shown => [
        for (final c in _lib.items)
          if ((_cat == null || c.cat == _cat) &&
              (_q.isEmpty ||
                  '${c.name} ${c.brand} ${c.supplier} ${c.notes}'.toLowerCase().contains(_q.toLowerCase())))
            c
      ];

  Future<void> _set(ComponentLibrary lib) async {
    setState(() => _lib = lib);
    await PlannerStore.saveLibrary(lib);
  }

  Future<void> _edit(Component? c, {bool copy = false}) async {
    final base = c ??
        Component(
            id: _lib.freeId('mi-${(_cat ?? CompCat.led).id}'),
            cat: _cat ?? CompCat.led,
            name: tr('Nuevo producto', 'New item'),
            custom: true);
    final start = copy ? base.copyWith(id: _lib.freeId('${base.id}-copia'), name: '${base.name} (copia)') : base;
    final out = await showDialog<Component>(context: context, builder: (_) => ComponentEditor(start: start));
    if (out == null) return;
    await _set(_lib.upsert(out.copyWith(custom: true)));
  }

  Future<void> _delete(Component c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('¿Borrar "${c.name}"?', 'Delete "${c.name}"?')),
        content: Text(tr('Los planes que lo usan mostrarán un aviso.', 'Plans that use it will show a warning.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(S.of('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('Borrar', 'Delete'))),
        ],
      ),
    );
    if (ok == true) await _set(_lib.remove(c.id));
  }

  Future<void> _exportCsv() async {
    final loc = await getSaveLocation(
        suggestedName: 'Componentes-Pixel-Fox.csv',
        acceptedTypeGroups: [const XTypeGroup(label: 'CSV (Excel)', extensions: ['csv'])]);
    if (loc == null) return;
    final path = loc.path.toLowerCase().endsWith('.csv') ? loc.path : '${loc.path}.csv';
    await File(path).writeAsString(_lib.toCsv());
    _snack(tr('Guardado: $path', 'Saved: $path'));
  }

  Future<void> _importCsv() async {
    final f = await openFile(acceptedTypeGroups: [const XTypeGroup(label: 'CSV (Excel)', extensions: ['csv', 'txt'])]);
    if (f == null) return;
    try {
      final items = ComponentLibrary.fromCsv(await f.readAsString());
      var lib = _lib;
      for (final c in items) {
        lib = lib.upsert(c);
      }
      await _set(lib);
      _snack(tr('${items.length} productos importados o actualizados.', '${items.length} items imported or updated.'));
    } catch (e) {
      _snack('${S.of('error')}: $e');
    }
  }

  Future<void> _reset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('¿Volver a la lista original?', 'Back to the original list?')),
        content: Text(tr('Se borran tus productos y tus precios. Antes puedes exportar a CSV.',
            'Your own items and prices are removed. You can export to CSV first.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(S.of('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('Restaurar', 'Reset'))),
        ],
      ),
    );
    if (ok == true) await _set(defaultLibrary());
  }

  void _snack(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  String _specLine(Component c) {
    final keys = specKeys[c.cat] ?? const [];
    return [
      for (final k in keys)
        if (c.specs.containsKey(k.key)) '${_es ? k.es : k.en}: ${num2(c.spec(k.key), spanish: _es)}${k.unit.isEmpty ? '' : ' ${k.unit}'}'
    ].take(4).join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final shown = _shown;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) Navigator.of(context).pop(_lib);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('Biblioteca de componentes', 'Component library')),
          actions: [
            if (_desktop) ...[
            IconButton(tooltip: tr('Importar CSV (Excel)', 'Import CSV (Excel)'), icon: const Icon(Icons.file_upload_outlined), onPressed: _importCsv),
            IconButton(tooltip: tr('Exportar CSV (Excel)', 'Export CSV (Excel)'), icon: const Icon(Icons.file_download_outlined), onPressed: _exportCsv),
            IconButton(tooltip: tr('Volver a la lista original', 'Reset to original list'), icon: const Icon(Icons.restart_alt), onPressed: _reset),
            ],
            const SizedBox(width: 8),
          ],
        ),
        floatingActionButton: !_desktop ? null : FloatingActionButton.extended(
          onPressed: () => _edit(null),
          icon: const Icon(Icons.add),
          label: Text(tr('Agregar producto', 'Add item')),
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search), hintText: tr('Buscar…', 'Search…'), isDense: true),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: ChoiceChip(
                      label: Text('${tr('Todo', 'All')} (${_lib.items.length})'),
                      selected: _cat == null,
                      onSelected: (_) => setState(() => _cat = null)),
                ),
                for (final c in CompCat.values)
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: ChoiceChip(
                        label: Text('${c.label(_es)} (${_lib.ofCat(c).length})'),
                        selected: _cat == c,
                        onSelected: (_) => setState(() => _cat = c)),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              _desktop
                  ? tr('Tus cambios se guardan solos en ${PlannerStore.libraryPath}. Un producto con ★ es tuyo o lo cambiaste.',
                      'Changes save by themselves to ${PlannerStore.libraryPath}. ★ = your own or changed item.')
                  : tr('En el teléfono la biblioteca es solo para ver: edítala en el PC.', 'On the phone the library is view-only: edit it on the PC.'),
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 90),
              itemCount: shown.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final c = shown[i];
                final price = '${c.currency == 'USD' ? 'US\$ ${num2(c.price, spanish: _es)}' : money(c.price)}'
                    '${c.pack > 1 ? ' / ${num2(c.pack, spanish: _es)} ${c.unitOrDefault}' : ' / ${c.unitOrDefault}'}';
                return ListTile(
                  onTap: _desktop ? () => _edit(c) : null,
                  leading: Icon(_icon(c.cat), color: cs.primary),
                  title: Text('${c.custom ? '★ ' : ''}${c.name}'),
                  subtitle: Text([
                    '${c.cat.label(_es)} · ${c.supplier}',
                    if (_specLine(c).isNotEmpty) _specLine(c),
                    if (c.role.isNotEmpty) '${tr('Uso automático', 'Auto use')}: ${_roleLabel(c.role)}',
                  ].join('\n')),
                  isThreeLine: true,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(price, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                    if (_desktop) IconButton(tooltip: tr('Duplicar', 'Duplicate'), icon: const Icon(Icons.copy_outlined, size: 20), onPressed: () => _edit(c, copy: true)),
                    if (_desktop) IconButton(tooltip: tr('Borrar', 'Delete'), icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => _delete(c)),
                  ]),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}

String _roleLabel(String id) {
  final r = compRoles.where((r) => r.id == id).firstOrNull;
  return r == null ? id : (_es ? r.es : r.en);
}

IconData _icon(CompCat c) => switch (c) {
      CompCat.led => Icons.linear_scale,
      CompCat.neon => Icons.gesture,
      CompCat.module => Icons.grain,
      CompCat.controller => Icons.memory,
      CompCat.psu => Icons.power,
      CompCat.cable => Icons.cable,
      CompCat.protection => Icons.shield_outlined,
      CompCat.accessory => Icons.extension_outlined,
      CompCat.material => Icons.layers_outlined,
      CompCat.service => Icons.handyman_outlined,
    };

/// Edit one library item.
class ComponentEditor extends StatefulWidget {
  final Component start;
  const ComponentEditor({super.key, required this.start});

  @override
  State<ComponentEditor> createState() => _ComponentEditorState();
}

class _ComponentEditorState extends State<ComponentEditor> {
  late Component _c = widget.start;
  final _form = GlobalKey<FormState>();

  Widget _text(String label, String value, void Function(String) set, {int lines = 1, String? key}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextFormField(
          key: key == null ? null : ValueKey(key),
          initialValue: value,
          maxLines: lines,
          decoration: InputDecoration(labelText: label, isDense: true),
          onChanged: set,
        ),
      );

  Widget _num(String label, double value, void Function(double) set, {String suffix = '', String? key}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextFormField(
          key: key == null ? null : ValueKey(key),
          initialValue: num2(value, decimals: 4, spanish: _es),
          decoration: InputDecoration(labelText: label, isDense: true, suffixText: suffix),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            final x = parseNumber(v ?? '');
            if (x == null && (v ?? '').trim().isNotEmpty) return tr('Número', 'Number');
            if (key != null && key.endsWith('-volts') && (x ?? 0) <= 0) return tr('Pon el voltaje', 'Enter the voltage');
            return null;
          },
          onChanged: (v) => set(parseNumber(v) ?? 0),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final keys = specKeys[_c.cat] ?? const [];
    final suppliers = {...defaultSuppliers, _c.supplier}.toList();
    return AlertDialog(
      title: Text(tr('Producto', 'Item')),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: DropdownButtonFormField<CompCat>(
                  initialValue: _c.cat,
                  decoration: InputDecoration(labelText: tr('Categoría', 'Category'), isDense: true),
                  items: [for (final c in CompCat.values) DropdownMenuItem(value: c, child: Text(c.label(_es)))],
                  onChanged: (v) => setState(() => _c = _c.copyWith(cat: v)),
                ),
              ),
              _text(tr('Nombre', 'Name'), _c.name, (v) => _c = _c.copyWith(name: v)),
              Row(children: [
                Expanded(child: _text(tr('Marca', 'Brand'), _c.brand, (v) => _c = _c.copyWith(brand: v))),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: DropdownButtonFormField<String>(
                      initialValue: _c.supplier,
                      decoration: InputDecoration(labelText: tr('Dónde se compra', 'Where to buy'), isDense: true),
                      items: [for (final s in suppliers) DropdownMenuItem(value: s, child: Text(s))],
                      onChanged: (v) => setState(() => _c = _c.copyWith(supplier: v)),
                    ),
                  ),
                ),
              ]),
              Row(children: [
                Expanded(flex: 2, child: _num(tr('Precio', 'Price'), _c.price, (v) => _c = _c.copyWith(price: v))),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: DropdownButtonFormField<String>(
                      initialValue: _c.currency == 'USD' ? 'USD' : 'CLP',
                      decoration: InputDecoration(labelText: tr('Moneda', 'Currency'), isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'CLP', child: Text('CLP \$')),
                        DropdownMenuItem(value: 'USD', child: Text('US\$')),
                      ],
                      onChanged: (v) => setState(() => _c = _c.copyWith(currency: v)),
                    ),
                  ),
                ),
              ]),
              Row(children: [
                Expanded(
                    child: _num(tr('Viene en (cantidad por compra)', 'Comes in (qty per purchase)'), _c.pack,
                        (v) => _c = _c.copyWith(pack: v <= 0 ? 1 : v))),
                const SizedBox(width: 10),
                Expanded(
                    child: _text(tr('Unidad', 'Unit'), _c.unitOrDefault, (v) => _c = _c.copyWith(unit: v),
                        key: 'unit-${_c.cat.id}')),
              ]),
              if (keys.isNotEmpty) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8, top: 4),
                    child: Text(tr('Datos técnicos (los usa el planificador)', 'Technical data (used by the planner)'),
                        style: Theme.of(context).textTheme.labelLarge),
                  ),
                ),
                for (final k in keys)
                  _num(_es ? k.es : k.en, _c.spec(k.key), (v) => _c = _c.copyWith(specs: {..._c.specs, k.key: v}),
                      suffix: k.unit, key: '${_c.cat.id}-${k.key}'),
              ],
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: DropdownButtonFormField<String>(
                  initialValue: compRoles.any((r) => r.id == _c.role) ? _c.role : '',
                  isExpanded: true,
                  decoration: InputDecoration(
                      labelText: tr('Uso automático en el plan', 'Automatic use in plans'),
                      helperText: tr('El planificador elige el más barato de cada uso.', 'The planner picks the cheapest of each use.'),
                      isDense: true),
                  items: [for (final r in compRoles) DropdownMenuItem(value: r.id, child: Text(_es ? r.es : r.en))],
                  onChanged: (v) => setState(() => _c = _c.copyWith(role: v ?? '')),
                ),
              ),
              _text(tr('Link de compra', 'Shop link'), _c.url, (v) => _c = _c.copyWith(url: v)),
              _text(tr('Notas', 'Notes'), _c.notes, (v) => _c = _c.copyWith(notes: v), lines: 2),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(S.of('cancel'))),
        FilledButton(
          onPressed: () {
            if (_form.currentState?.validate() != true) return;
            Navigator.pop(context, _c);
          },
          child: Text(tr('Guardar', 'Save')),
        ),
      ],
    );
  }
}
