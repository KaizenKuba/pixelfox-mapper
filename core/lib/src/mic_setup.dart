/// Which microphone the board has (WLED AudioReactive "digitalmic.type").
enum MicKind {
  /// Digital I2S microphone such as the INMP441 (3 wires: SD, WS, SCK).
  i2s,

  /// Analog microphone such as the MAX4466 on one ADC pin (Mamfred 28.12).
  analog,
}

/// AudioReactive's type numbers (WLED 16 audio_reactive.cpp).
const _typeAnalog = 0, _typeI2s = 1;

/// The ESP32's ADC1 pins. ADC2 can't be read while Wi-Fi is on, so an
/// analog microphone only works on these.
const analogMicPins = [32, 33, 34, 35, 36, 39];

/// The microphone settings shown in "Placa y LED".
class MicSetup {
  final MicKind kind;

  /// SD, WS, SCK of an I2S microphone.
  final List<int> i2sPins;

  /// The ADC pin of an analog microphone.
  final int analogPin;

  /// AudioReactive's own type number for a digital microphone, kept so a
  /// board with another digital chip (PDM, ES7243...) is not rewritten.
  final int digitalType;

  MicSetup({
    required this.kind,
    required List<int> i2sPins,
    required this.analogPin,
    this.digitalType = _typeI2s,
  }) : i2sPins = List.unmodifiable(i2sPins);

  /// Default INMP441 pins of the classic ESP32 build (firmware/build.sh).
  static final standard = MicSetup(kind: MicKind.i2s, i2sPins: const [32, 15, 14], analogPin: 34);

  factory MicSetup.fromCfg(Map<String, dynamic> cfg) {
    final ar = (cfg['um'] as Map?)?['AudioReactive'] as Map?;
    final dm = ar?['digitalmic'] as Map?;
    final pins = [for (final v in ((dm?['pin'] as List?) ?? const []).take(3)) (v as num?)?.toInt() ?? -1];
    final type = (dm?['type'] as num?)?.toInt() ?? _typeI2s;
    final analog = ((ar?['analogmic'] as Map?)?['pin'] as num?)?.toInt() ?? standard.analogPin;
    // After an analog microphone the board holds -1 pins: going back to an
    // INMP441 starts from the standard pins, not from "no pins".
    final usable = pins.length == 3 && pins[0] >= 0 && pins[1] >= 0;
    return MicSetup(
      kind: type == _typeAnalog ? MicKind.analog : MicKind.i2s,
      i2sPins: usable ? pins : standard.i2sPins,
      analogPin: analog,
      digitalType: type == _typeAnalog ? _typeI2s : type,
    );
  }

  MicSetup copyWith({MicKind? kind, List<int>? i2sPins, int? analogPin}) => MicSetup(
    kind: kind ?? this.kind,
    i2sPins: i2sPins ?? this.i2sPins,
    analogPin: analogPin ?? this.analogPin,
    digitalType: digitalType,
  );

  /// True when [board] (read back from the board) works like this setup:
  /// same kind and the pins that kind uses.
  bool sameOnBoard(MicSetup board) {
    if (board.kind != kind) return false;
    if (kind == MicKind.analog) return board.analogPin == analogPin;
    return board.i2sPins.join(',') == i2sPins.join(',');
  }

  /// The GPIOs the microphone uses (kept free of LED outputs).
  List<int> get usedPins => kind == MicKind.analog ? [analogPin] : [for (final p in i2sPins) if (p >= 0) p];

  /// The cfg.json part that writes these settings. An analog microphone
  /// frees the I2S pins (-1), as Mamfred did by hand in WLED.
  Map<String, dynamic> toCfg() => {
    'um': {
      'AudioReactive': {
        'enabled': true,
        'digitalmic': {
          'type': kind == MicKind.analog ? _typeAnalog : digitalType,
          'pin': kind == MicKind.analog ? const [-1, -1, -1, -1] : [...i2sPins, -1],
        },
        'analogmic': {'pin': analogPin},
      },
    },
  };

  /// A problem with the settings (Spanish, or English with [en]), or null.
  String? problem({bool en = false}) {
    if (kind == MicKind.analog && !analogMicPins.contains(analogPin)) {
      return en
          ? 'An analog microphone goes on one of these pins: ${analogMicPins.join(', ')} (the others stop with Wi-Fi on).'
          : 'Un micrófono analógico va en uno de estos pines: ${analogMicPins.join(', ')} (los otros no funcionan con Wi‑Fi).';
    }
    if (kind == MicKind.i2s && (i2sPins.length < 3 || i2sPins[0] < 0 || i2sPins[1] < 0)) {
      return en
          ? 'The INMP441 needs its SD and WS pins (usually 32 and 15).'
          : 'El INMP441 necesita sus pines SD y WS (normal 32 y 15).';
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is MicSetup &&
      other.kind == kind &&
      other.analogPin == analogPin &&
      other.digitalType == digitalType &&
      other.i2sPins.join(',') == i2sPins.join(',');

  @override
  int get hashCode => Object.hash(kind, analogPin, digitalType, i2sPins.join(','));
}
