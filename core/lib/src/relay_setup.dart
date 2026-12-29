/// The relays the Studio show can switch ("Salidas" track): their GPIO pins
/// and whether the relay module turns on with LOW. Stored by the Pixel Fox
/// usermod in cfg.json um.PixelFox (relayPins, relayActiveLow).
///
/// Shown in "Placa y LED" / Studio "Componentes", so the installer does not
/// have to open WLED's usermod page (Mamfred 29.12: relays belong with the
/// other components).
library;

import 'dart:math' as math;

/// Outputs a show can switch (firmware SHOW_OUTPUTS).
const relayOutputs = 8;

class RelaySetup {
  /// GPIO of relay 1..n; only real pins (no -1).
  final List<int> pins;
  final bool activeLow;

  RelaySetup(List<int> pins, {this.activeLow = false}) : pins = List.unmodifiable(pins);

  static final none = RelaySetup(const []);

  factory RelaySetup.fromCfg(Map<String, dynamic> cfg) {
    final pf = (cfg['um'] as Map?)?['PixelFox'] as Map?;
    final raw = pf?['relayPins'] as List? ?? const [];
    // Every relay slot on its own (WLED's page can leave relay 1 empty and
    // set relay 2): an empty slot is -1, shown as "-".
    final pins = [for (final v in raw.take(relayOutputs)) math.max(-1, (v as num?)?.toInt() ?? -1)];
    while (pins.isNotEmpty && pins.last < 0) {
      pins.removeLast();
    }
    return RelaySetup(pins, activeLow: pf?['relayActiveLow'] == true);
  }

  /// "25, 26" -> pins ("-" = an empty relay slot); null when the text has
  /// something that is not a pin.
  static List<int>? parsePins(String text) {
    final parts = text.split(RegExp(r'[,;\s]+')).where((s) => s.isNotEmpty).toList();
    final out = <int>[];
    for (final s in parts) {
      final v = s == '-' ? -1 : int.tryParse(s);
      if (v == null || v < -1) return null;
      out.add(v);
    }
    while (out.isNotEmpty && out.last < 0) {
      out.removeLast();
    }
    return out;
  }

  String get pinsText => [for (final p in pins) p < 0 ? '-' : '$p'].join(', ');

  /// The cfg.json part. [current] is the board's um.PixelFox: the usermod
  /// resets every setting that is missing, so the others are sent back
  /// unchanged.
  Map<String, dynamic> toCfg(Map<String, dynamic> current) {
    final pf = {...((current['um'] as Map?)?['PixelFox'] as Map? ?? const {}).cast<String, dynamic>()};
    // Read-only values the firmware reports, not settings.
    pf.remove('autoShowFx');
    pf.remove('studioFx');
    pf['relayPins'] = [for (var k = 0; k < relayOutputs; k++) k < pins.length ? pins[k] : -1];
    pf['relayActiveLow'] = activeLow;
    return {
      'um': {'PixelFox': pf},
    };
  }

  bool sameAs(RelaySetup o) => o.activeLow == activeLow && o.pins.join(',') == pins.join(',');

  /// A plain problem with these pins (Spanish, or English with [en]), or
  /// null. [taken] = pins already used by LED outputs and the microphone.
  String? problem({Iterable<int> taken = const [], bool en = false, bool classicEsp32 = true}) {
    String m(String es, String english) => en ? english : es;
    final pins = this.pins.where((p) => p >= 0).toList();
    if (this.pins.length > relayOutputs) {
      return m('Máximo $relayOutputs relés.', 'At most $relayOutputs relays.');
    }
    if (pins.any((p) => p < 0 || p > 48)) {
      return m('Pin de relé no válido (GPIO 0 a 48).', 'Invalid relay pin (GPIO 0 to 48).');
    }
    if (pins.toSet().length != pins.length) {
      return m('Dos relés en el mismo pin.', 'Two relays on the same pin.');
    }
    final clash = pins.where(taken.contains).toList();
    if (clash.isNotEmpty) {
      return m(
        'El pin ${clash.join(', ')} ya lo usa una cinta o el micrófono.',
        'Pin ${clash.join(', ')} is already used by a strip or the microphone.',
      );
    }
    // Input-only pins of the classic ESP32 can't drive a relay.
    final input = classicEsp32 ? pins.where((p) => p >= 34 && p <= 39).toList() : const <int>[];
    if (input.isNotEmpty) {
      return m(
        'El pin ${input.join(', ')} solo sirve de entrada en la ESP32: elige otro para el relé.',
        'Pin ${input.join(', ')} is input-only on the ESP32: pick another one for the relay.',
      );
    }
    return null;
  }
}
