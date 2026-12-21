import 'dart:convert';

/// The component library of the hardware planner: everything an installer
/// can buy for a sign (LED strips, neon, controllers, power supplies,
/// cables, protection, modules, materials, services).
///
/// It ships with defaults (see `default_components.dart`), and the
/// installer adds his own items later (a new LED, a new board, his own
/// prices). The planner only reads the library: it picks items by
/// category, by `role` and by their `specs`, so any item the user adds
/// with the right category / role / specs is used automatically.

/// Categories of the library. The id is stored in files, never rename it.
enum CompCat {
  led('led', 'Cinta LED pixel', 'Pixel LED strip', 'm'),
  neon('neon', 'Neón flex', 'Neon flex', 'm'),
  module('module', 'Módulos / píxeles', 'Modules / pixels', 'unidad'),
  controller('controller', 'Controlador', 'Controller', 'unidad'),
  psu('psu', 'Fuente de poder', 'Power supply', 'unidad'),
  cable('cable', 'Cable', 'Cable', 'm'),
  protection('protection', 'Protección', 'Protection', 'unidad'),
  accessory('accessory', 'Módulos y accesorios', 'Modules and parts', 'unidad'),
  material('material', 'Material', 'Material', 'm²'),
  service('service', 'Servicio / mano de obra', 'Service / labour', 'hora');

  final String id;
  final String es;
  final String en;
  final String defaultUnit;
  const CompCat(this.id, this.es, this.en, this.defaultUnit);

  String label(bool spanish) => spanish ? es : en;

  static CompCat byId(String id) =>
      CompCat.values.firstWhere((c) => c.id == id, orElse: () => CompCat.accessory);

  /// Light sources: things a sign group is made of.
  bool get isLight => this == led || this == neon || this == module;
}

/// One number the planner understands, with its labels for the editor.
class SpecKey {
  final String key;
  final String es;
  final String en;
  final String unit;
  const SpecKey(this.key, this.es, this.en, [this.unit = '']);
}

/// Spec numbers per category (shown as fields in the item editor).
/// Flags (yes / no) are stored as 1 / 0.
const Map<CompCat, List<SpecKey>> specKeys = {
  CompCat.led: [
    SpecKey('volts', 'Voltaje', 'Voltage', 'V'),
    SpecKey('ledsPerM', 'LED por metro', 'LEDs per metre', '/m'),
    SpecKey('pixelsPerM', 'Píxeles (chips) por metro', 'Pixels (ICs) per metre', '/m'),
    SpecKey('wattsPerM', 'Consumo máximo', 'Max power', 'W/m'),
    SpecKey('maxRunM', 'Inyectar corriente cada', 'Inject power every', 'm'),
    SpecKey('widthMm', 'Ancho de la cinta', 'Strip width', 'mm'),
  ],
  CompCat.neon: [
    SpecKey('volts', 'Voltaje', 'Voltage', 'V'),
    SpecKey('ledsPerM', 'LED por metro', 'LEDs per metre', '/m'),
    SpecKey('pixelsPerM', 'Píxeles por metro (0 = un solo color)', 'Pixels per metre (0 = single colour)', '/m'),
    SpecKey('wattsPerM', 'Consumo máximo', 'Max power', 'W/m'),
    SpecKey('maxRunM', 'Inyectar corriente cada', 'Inject power every', 'm'),
    SpecKey('widthMm', 'Ancho de la cinta', 'Strip width', 'mm'),
  ],
  CompCat.module: [
    SpecKey('volts', 'Voltaje', 'Voltage', 'V'),
    SpecKey('pixelsPerUnit', 'Píxeles por unidad', 'Pixels per unit'),
    SpecKey('ledsPerUnit', 'LED por unidad', 'LEDs per unit'),
    SpecKey('wattsPerUnit', 'Consumo por unidad', 'Power per unit', 'W'),
    SpecKey('maxRunUnits', 'Inyectar corriente cada', 'Inject power every', 'unid.'),
  ],
  CompCat.controller: [
    SpecKey('outputs', 'Salidas de datos', 'Data outputs'),
    SpecKey('maxPixelsPerOutput', 'Píxeles máx. por salida', 'Max pixels per output'),
    SpecKey('inputVmin', 'Alimentación mín.', 'Supply min', 'V'),
    SpecKey('inputVmax', 'Alimentación máx.', 'Supply max', 'V'),
    SpecKey('maxAmps', 'Corriente máx. por la placa', 'Max current through board', 'A'),
    SpecKey('hasMic', 'Micrófono incluido (1 = sí)', 'Built-in mic (1 = yes)'),
    SpecKey('relays', 'Relés incluidos', 'Built-in relays'),
    SpecKey('levelShifter', 'Adaptador de nivel incluido (1 = sí)', 'Level shifter built in (1 = yes)'),
  ],
  CompCat.psu: [
    SpecKey('volts', 'Voltaje', 'Voltage', 'V'),
    SpecKey('watts', 'Potencia', 'Power', 'W'),
  ],
  CompCat.cable: [
    SpecKey('mm2', 'Sección', 'Cross-section', 'mm²'),
    SpecKey('maxAmps', 'Corriente máx.', 'Max current', 'A'),
    SpecKey('cores', 'Hilos', 'Cores'),
  ],
  CompCat.protection: [
    SpecKey('amps', 'Corriente', 'Current', 'A'),
  ],
  CompCat.accessory: [
    SpecKey('channels', 'Canales', 'Channels'),
    SpecKey('volts', 'Voltaje', 'Voltage', 'V'),
    SpecKey('amps', 'Corriente', 'Current', 'A'),
  ],
  CompCat.material: [],
  CompCat.service: [],
};

/// Roles: what the planner uses an item for. The planner picks the
/// cheapest item of a role, so a user item with the same role replaces
/// or competes with the default one.
class CompRole {
  final String id;
  final String es;
  final String en;
  const CompRole(this.id, this.es, this.en);
}

const List<CompRole> compRoles = [
  CompRole('', '— (ninguno, solo manual)', '— (none, manual only)'),
  CompRole('powerCable', 'Cable de poder (fuente → letrero)', 'Power cable (PSU → sign)'),
  CompRole('dataCable', 'Cable de datos / saltos entre letras', 'Data cable / jumps between letters'),
  CompRole('mainsCable', 'Cable 220 V con enchufe', 'Mains cable with plug'),
  CompRole('fuse', 'Fusible', 'Fuse'),
  CompRole('fuseHolder', 'Portafusible', 'Fuse holder'),
  CompRole('levelShifter', 'Adaptador de nivel 3,3 → 5 V', 'Level shifter 3.3 → 5 V'),
  CompRole('capacitor', 'Condensador 1000 µF', 'Capacitor 1000 µF'),
  CompRole('resistor', 'Resistencia de datos 330 Ω', 'Data resistor 330 Ω'),
  CompRole('connector', 'Conector 3 pines (par)', '3-pin connector (pair)'),
  CompRole('heatShrink', 'Termorretráctil', 'Heat shrink'),
  CompRole('mic', 'Micrófono', 'Microphone'),
  CompRole('rtc', 'Reloj (RTC)', 'Clock (RTC)'),
  CompRole('relay', 'Módulo de relés', 'Relay module'),
  CompRole('buck', 'Conversor a 5 V (para el ESP32)', 'Converter to 5 V (for the ESP32)'),
  CompRole('enclosure', 'Caja del controlador', 'Controller box'),
  CompRole('terminal', 'Borneras / regleta', 'Terminal block'),
];

/// Where the item is bought. Free text in files; these are the defaults.
const List<String> defaultSuppliers = ['Local', 'AliExpress', 'Otro'];

/// One item of the library.
class Component {
  final String id;
  final CompCat cat;
  final String name;
  final String brand;
  final String supplier;
  final String url;

  /// Price of one purchase unit (one pack), in [currency].
  final double price;
  final String currency;

  /// Unit the planner counts in (m, unidad, m², hora...).
  final String unit;

  /// How many [unit]s come in one purchase (a 5 m roll = 5).
  /// 1 = sold per unit / per metre.
  final double pack;

  final String role;
  final String notes;
  final Map<String, double> specs;

  /// True for items the user added or changed (they are kept when the
  /// defaults are updated in a new version).
  final bool custom;

  const Component({
    required this.id,
    required this.cat,
    required this.name,
    this.brand = '',
    this.supplier = 'Local',
    this.url = '',
    this.price = 0,
    this.currency = 'CLP',
    String? unit,
    this.pack = 1,
    this.role = '',
    this.notes = '',
    this.specs = const {},
    this.custom = false,
  }) : unit = unit ?? '';

  String get unitOrDefault => unit.isEmpty ? cat.defaultUnit : unit;

  double spec(String key, [double fallback = 0]) => specs[key] ?? fallback;
  bool flag(String key) => (specs[key] ?? 0) >= 0.5;

  /// Price of one [unit] (pack price / pack size).
  double get unitPrice => pack > 0 ? price / pack : price;

  /// For lights: can each pixel be set on its own colour?
  bool get addressable {
    if (cat == CompCat.module) return spec('pixelsPerUnit') > 0;
    return spec('pixelsPerM') > 0;
  }

  double get volts => spec('volts', 5);

  Component copyWith({
    String? id,
    CompCat? cat,
    String? name,
    String? brand,
    String? supplier,
    String? url,
    double? price,
    String? currency,
    String? unit,
    double? pack,
    String? role,
    String? notes,
    Map<String, double>? specs,
    bool? custom,
  }) =>
      Component(
        id: id ?? this.id,
        cat: cat ?? this.cat,
        name: name ?? this.name,
        brand: brand ?? this.brand,
        supplier: supplier ?? this.supplier,
        url: url ?? this.url,
        price: price ?? this.price,
        currency: currency ?? this.currency,
        unit: unit ?? this.unit,
        pack: pack ?? this.pack,
        role: role ?? this.role,
        notes: notes ?? this.notes,
        specs: specs ?? this.specs,
        custom: custom ?? this.custom,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'cat': cat.id,
        'name': name,
        if (brand.isNotEmpty) 'brand': brand,
        'supplier': supplier,
        if (url.isNotEmpty) 'url': url,
        'price': price,
        'currency': currency,
        if (unit.isNotEmpty) 'unit': unit,
        'pack': pack,
        if (role.isNotEmpty) 'role': role,
        if (notes.isNotEmpty) 'notes': notes,
        if (specs.isNotEmpty) 'specs': specs,
        if (custom) 'custom': true,
      };

  factory Component.fromJson(Map<String, dynamic> j) => Component(
        id: '${j['id']}',
        cat: CompCat.byId('${j['cat'] ?? ''}'),
        name: '${j['name'] ?? ''}',
        brand: '${j['brand'] ?? ''}',
        supplier: '${j['supplier'] ?? 'Local'}',
        url: '${j['url'] ?? ''}',
        price: _num(j['price']),
        currency: '${j['currency'] ?? 'CLP'}',
        unit: '${j['unit'] ?? ''}',
        pack: _num(j['pack'], 1),
        role: '${j['role'] ?? ''}',
        notes: '${j['notes'] ?? ''}',
        specs: {
          for (final e in ((j['specs'] as Map?) ?? const {}).entries) '${e.key}': _num(e.value),
        },
        custom: j['custom'] == true,
      );
}

double _num(Object? v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  if (v is String) return parseNumber(v) ?? fallback;
  return fallback;
}

/// Reads "1.234,5", "1234.5", "1 234,5", "$ 12.000" (Chilean / Spanish
/// Excel writes a decimal comma and a dot for thousands).
double? parseNumber(String s) {
  var t = s.trim().replaceAll(RegExp(r'[^\d,.\-]'), '');
  if (t.isEmpty) return null;
  final lastComma = t.lastIndexOf(',');
  final lastDot = t.lastIndexOf('.');
  if (lastComma >= 0 && lastDot >= 0) {
    // The later one is the decimal mark.
    if (lastComma > lastDot) {
      t = t.replaceAll('.', '').replaceAll(',', '.');
    } else {
      t = t.replaceAll(',', '');
    }
  } else if (lastComma >= 0) {
    // "12,5" = decimal; "12,500" with 3 digits after = still decimal for
    // us (prices in CLP have no decimals and are written with dots).
    t = t.replaceAll(',', '.');
  } else if (lastDot >= 0) {
    // "12.000" (Chilean thousands) vs "12.5" (decimal): three digits after
    // a single dot = thousands.
    final parts = t.split('.');
    if (parts.length > 2 || (parts.length == 2 && parts[1].length == 3)) {
      t = t.replaceAll('.', '');
    }
  }
  return double.tryParse(t);
}

/// The whole library (defaults + user items), with lookups.
class ComponentLibrary {
  final List<Component> items;

  ComponentLibrary(List<Component> items) : items = List.unmodifiable(items);

  Component? byId(String id) {
    for (final c in items) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<Component> ofCat(CompCat cat) => [for (final c in items) if (c.cat == cat) c];

  List<Component> ofRole(String role) => [for (final c in items) if (c.role == role) c];

  /// Cheapest item of [role] (by unit price in CLP), or null.
  Component? cheapest(String role, double usdRate, {bool Function(Component)? where}) {
    Component? best;
    for (final c in ofRole(role)) {
      if (where != null && !where(c)) continue;
      if (best == null || toClp(c.unitPrice, c.currency, usdRate) < toClp(best.unitPrice, best.currency, usdRate)) {
        best = c;
      }
    }
    return best;
  }

  ComponentLibrary upsert(Component c) {
    final list = [...items];
    final i = list.indexWhere((x) => x.id == c.id);
    if (i >= 0) {
      list[i] = c;
    } else {
      list.add(c);
    }
    return ComponentLibrary(list);
  }

  ComponentLibrary remove(String id) => ComponentLibrary([for (final c in items) if (c.id != id) c]);

  /// A free id for a new item based on [base].
  String freeId(String base) {
    final clean = base.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
    var id = clean.isEmpty ? 'item' : clean;
    var n = 2;
    while (byId(id) != null) {
      id = '$clean-${n++}';
    }
    return id;
  }

  /// Library file: `{"version":1,"items":[...]}`.
  String toJsonText() => const JsonEncoder.withIndent(' ')
      .convert({'version': 1, 'items': [for (final c in items) c.toJson()]});

  factory ComponentLibrary.fromJsonText(String text) {
    final j = jsonDecode(text);
    final list = j is Map ? (j['items'] as List? ?? const []) : (j as List);
    return ComponentLibrary([for (final e in list) Component.fromJson((e as Map).cast<String, dynamic>())]);
  }

  /// The user's file merged with the defaults of this version: user items
  /// (custom) win, defaults the user deleted stay deleted ([deleted] ids),
  /// new defaults appear.
  static ComponentLibrary merge(List<Component> defaults, List<Component> saved, Set<String> deleted) {
    final byId = {for (final c in saved) c.id: c};
    final out = <Component>[];
    for (final d in defaults) {
      if (deleted.contains(d.id)) continue;
      final s = byId.remove(d.id);
      out.add(s != null && s.custom ? s : d);
    }
    out.addAll(byId.values.where((c) => c.custom));
    return ComponentLibrary(out);
  }

  // ---- CSV (for Excel) ----

  static const csvHeader = [
    'id', 'categoria', 'nombre', 'marca', 'proveedor', 'link', 'precio', 'moneda', 'unidad',
    'paquete', 'rol', 'notas', 'datos'
  ];

  /// Semicolon CSV (Excel in Chile / Spain opens it in columns). Specs go
  /// in one column as `volts=5|ledsPerM=60`.
  String toCsv() {
    final b = StringBuffer()..writeln(csvHeader.join(';'));
    for (final c in items) {
      final specs = c.specs.entries.map((e) => '${e.key}=${_fmtNum(e.value).replaceAll('.', ',')}').join('|');
      b.writeln([
        c.id, c.cat.id, c.name, c.brand, c.supplier, c.url, _fmtNum(c.price).replaceAll('.', ','), c.currency,
        c.unit, _fmtNum(c.pack).replaceAll('.', ','), c.role, c.notes, specs
      ].map(_csvCell).join(';'));
    }
    return '\uFEFF$b';
  }

  /// Reads a CSV written by [toCsv] (or edited in Excel; `;` or `,`).
  /// Every row becomes a custom item. Rows without a name are skipped.
  static List<Component> fromCsv(String text) {
    var t = text.startsWith('\uFEFF') ? text.substring(1) : text;
    t = t.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final firstLine = t.split('\n').first;
    final sep = firstLine.split(';').length >= firstLine.split(',').length ? ';' : ',';
    final rows = _parseCsv(t, sep);
    if (rows.isEmpty) return const [];
    final head = [for (final h in rows.first) h.trim().toLowerCase()];
    int col(String name) => head.indexOf(name);
    String cell(List<String> r, String name) {
      final i = col(name);
      return i >= 0 && i < r.length ? r[i].trim() : '';
    }

    final out = <Component>[];
    final used = <String>{};
    for (final r in rows.skip(1)) {
      final name = cell(r, 'nombre');
      if (name.isEmpty) continue;
      var id = cell(r, 'id');
      if (id.isEmpty) id = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
      while (used.contains(id)) {
        id = '$id-b';
      }
      used.add(id);
      final specs = <String, double>{};
      for (final kv in cell(r, 'datos').split('|')) {
        final i = kv.indexOf('=');
        if (i <= 0) continue;
        final v = parseNumber(kv.substring(i + 1));
        if (v != null) specs[kv.substring(0, i).trim()] = v;
      }
      out.add(Component(
        id: id,
        cat: CompCat.byId(cell(r, 'categoria')),
        name: name,
        brand: cell(r, 'marca'),
        supplier: cell(r, 'proveedor').isEmpty ? 'Local' : cell(r, 'proveedor'),
        url: cell(r, 'link'),
        price: parseNumber(cell(r, 'precio')) ?? 0,
        currency: cell(r, 'moneda').isEmpty ? 'CLP' : cell(r, 'moneda').toUpperCase(),
        unit: cell(r, 'unidad'),
        pack: parseNumber(cell(r, 'paquete')) ?? 1,
        role: cell(r, 'rol'),
        notes: cell(r, 'notas'),
        specs: specs,
        custom: true,
      ));
    }
    return out;
  }
}

/// Price in CLP. Only CLP and USD are known; anything else is taken as
/// CLP (the user sees the currency code in the list).
double toClp(double amount, String currency, double usdRate) =>
    currency.toUpperCase() == 'USD' ? amount * usdRate : amount;

String _fmtNum(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

String _csvCell(String s) =>
    s.contains(';') || s.contains('"') || s.contains('\n') || s.contains(',') ? '"${s.replaceAll('"', '""')}"' : s;

List<List<String>> _parseCsv(String text, String sep) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == sep) {
      row.add(cell.toString());
      cell.clear();
    } else if (ch == '\n') {
      row.add(cell.toString());
      cell.clear();
      if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  row.add(cell.toString());
  if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
  return rows;
}
