/// LED chips the sign board can drive, in the words a sign maker uses.
///
/// WLED knows chips by a number ("type") and a colour order. Several strips
/// share one type: WS2812B, WS2813, WS2815 and GS8208 all speak the same
/// signal, so they are separate entries here with the same [type].
class LedChip {
  /// Stable key, kept in plans and settings.
  final String id;

  /// What the user picks, e.g. "WS2815 (12 V, línea de respaldo)".
  final String name;

  /// WLED bus type number (hw.led.ins[].type).
  final int type;

  /// WLED colour order (hw.led.ins[].order): 0 GRB, 1 RGB, 2 BRG, 3 RBG,
  /// 4 BGR, 5 GBR. Most strips are GRB.
  final int order;

  /// Usual supply voltage, for the hint under the choice.
  final int volts;

  /// Has white LEDs (RGBW, RGB+CW+WW).
  final bool white;

  final String hint;

  const LedChip(this.id, this.name, this.type, this.order, this.volts, this.hint, {this.white = false});

  /// Needs a second wire (clock), like APA102.
  bool get twoWire => type >= 48 && type <= 63;
}

const ledChips = <LedChip>[
  LedChip('ws2812b', 'WS2812B / WS2813 / SK6812 RGB', 22, 0, 5,
      'La más común. Un cable de datos. Cada LED es un píxel.'),
  LedChip('ws2815', 'WS2815 (12 V, línea de respaldo)', 22, 0, 12,
      'Cada LED es un píxel. Si un LED muere, los siguientes siguen. Conecta también el cable BI (respaldo).'),
  LedChip('ws2811', 'WS2811 12 V (3 LED por píxel), neón y módulos', 22, 1, 12,
      'Un chip maneja 3 LED: cuenta píxeles, no LED. Si los colores salen cambiados, prueba el orden BRG.'),
  LedChip('gs8208', 'GS8208 (12 V, línea de respaldo)', 22, 0, 12, 'Igual señal que WS2812B, a 12 V.'),
  LedChip('ws2805', 'WS2805 RGB + blanco frío + cálido (24 V)', 32, 0, 24, 'Cinta con dos blancos.', white: true),
  LedChip('sk6812w', 'SK6812 RGBW (con blanco)', 30, 0, 5, 'Cinta con un LED blanco además del color.', white: true),
  LedChip('tm1814', 'TM1814 RGBW (12 V)', 31, 0, 12, 'Con blanco.', white: true),
  LedChip('tm1914', 'TM1914 (12 V)', 33, 0, 12, 'Neón y cintas de 12 V con respaldo.'),
  LedChip('sm16825', 'SM16825 RGB + blanco frío + cálido', 34, 0, 24, 'Con dos blancos.', white: true),
  LedChip('ucs8903', 'UCS8903 (16 bits)', 26, 1, 12, 'Colores muy suaves en lo oscuro.'),
  LedChip('ucs8904', 'UCS8904 RGBW (16 bits)', 29, 1, 12, 'Con blanco.', white: true),
  LedChip('gs8608', 'GS8608', 23, 0, 12, 'Necesita señal siempre, si no muestra una prueba.'),
  LedChip('tm1829', 'TM1829', 25, 0, 12, 'Poco común.'),
  LedChip('ws2811slow', 'WS2811 antigua (400 kHz)', 24, 1, 12, 'Solo para módulos muy viejos que parpadean con la normal.'),
  LedChip('apa102', 'APA102 / SK9822 (datos + reloj)', 51, 4, 5,
      'Dos cables: datos y reloj. Muy rápida, buena para pantallas y video.'),
  LedChip('ws2801', 'WS2801 (datos + reloj)', 50, 1, 5, 'Dos cables, antigua.'),
  LedChip('lpd8806', 'LPD8806 (datos + reloj)', 52, 1, 5, 'Dos cables, antigua.'),
  LedChip('p9813', 'P9813 (datos + reloj)', 53, 1, 5, 'Dos cables, módulos grandes.'),
];

/// Colour order names, index = WLED order number.
const colourOrders = ['GRB', 'RGB', 'BRG', 'RBG', 'BGR', 'GBR'];

/// The chip entry that matches a board output: same type, preferring the
/// same colour order; null for types this list does not have.
LedChip? chipFor(int type, int order) {
  final same = ledChips.where((c) => c.type == type).toList();
  if (same.isEmpty) return null;
  return same.firstWhere((c) => c.order == (order & 0x0F), orElse: () => same.first);
}

/// One LED output of the board (hw.led.ins[i] in cfg.json).
class LedOutput {
  final int type;
  final int order;
  final List<int> pins;
  final int count;

  /// Everything else WLED stores for the output (start, skip, rev, ...),
  /// sent back unchanged.
  final Map<String, dynamic> rest;

  const LedOutput({required this.type, required this.order, required this.pins, required this.count, this.rest = const {}});

  factory LedOutput.fromJson(Map<String, dynamic> j) => LedOutput(
        type: (j['type'] as num?)?.toInt() ?? 22,
        order: (j['order'] as num?)?.toInt() ?? 0,
        pins: [for (final p in (j['pin'] as List? ?? const [])) (p as num).toInt()],
        count: (j['len'] as num?)?.toInt() ?? 0,
        rest: Map.of(j)..removeWhere((k, _) => const {'type', 'order', 'pin', 'len', 'start'}.contains(k)),
      );

  LedOutput copyWith({int? type, int? order, List<int>? pins, int? count}) => LedOutput(
      type: type ?? this.type, order: order ?? this.order, pins: pins ?? this.pins, count: count ?? this.count, rest: rest);

  Map<String, dynamic> toJson(int start) => {
        ...rest,
        'type': type,
        // Keep the white-swap bits WLED stores in the high nibble.
        'order': order,
        'pin': pins,
        'len': count,
        'start': start,
      };
}

/// The LED outputs in a cfg.json, in order.
List<LedOutput> ledOutputsFromCfg(Map<String, dynamic> cfg) {
  final ins = ((cfg['hw'] as Map?)?['led'] as Map?)?['ins'] as List? ?? const [];
  return [for (final o in ins) if (o is Map) LedOutput.fromJson(o.cast<String, dynamic>())];
}

/// The cfg.json part that writes [outs] back, each one starting where the
/// one before it ends.
Map<String, dynamic> ledOutputsCfg(List<LedOutput> outs) {
  var start = 0;
  final ins = <Map<String, dynamic>>[];
  for (final o in outs) {
    ins.add(o.toJson(start));
    start += o.count;
  }
  return {
    'hw': {
      'led': {'ins': ins}
    }
  };
}

/// A simple problem with [o] (Spanish, or English with [en]), or null
/// when it looks fine.
String? checkOutput(LedOutput o, LedChip? chip, {bool en = false}) {
  String m(String es, String english) => en ? english : es;
  if (o.count < 1 || o.count > 4096) {
    return m('La cantidad de píxeles debe estar entre 1 y 4096.', 'The number of pixels must be 1 to 4096.');
  }
  if (o.pins.isEmpty || o.pins.any((p) => p < 0 || p > 48)) {
    return m('Elige un pin válido (GPIO 0 a 48).', 'Pick a valid pin (GPIO 0 to 48).');
  }
  if ((chip?.twoWire ?? false) && o.pins.length < 2) {
    return m('Esta cinta necesita dos pines: datos y reloj.', 'This strip needs two pins: data and clock.');
  }
  if (o.pins.toSet().length != o.pins.length) {
    return m('Datos y reloj no pueden ir en el mismo pin.', 'Data and clock can not use the same pin.');
  }
  return null;
}

/// Pins used by more than one output (WLED would drop the later one).
Set<int> sharedPins(List<LedOutput> outs) {
  final seen = <int>{}, twice = <int>{};
  for (final o in outs) {
    for (final p in o.pins.toSet()) {
      if (!seen.add(p)) twice.add(p);
    }
  }
  return twice;
}

/// True when the board kept every output as it was sent (same type,
/// pins and length), so "saved" really means applied.
bool sameOutputs(List<LedOutput> sent, List<LedOutput> back) {
  if (sent.length != back.length) return false;
  for (var i = 0; i < sent.length; i++) {
    final a = sent[i], b = back[i];
    if (a.type != b.type || a.count != b.count || a.pins.join(',') != b.pins.join(',')) return false;
  }
  return true;
}
