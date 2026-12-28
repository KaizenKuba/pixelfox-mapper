import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  test('reads the INMP441 pins of a board', () {
    final m = MicSetup.fromCfg({
      'um': {
        'AudioReactive': {
          'digitalmic': {
            'type': 1,
            'pin': [32, 15, 14, -1],
          },
        },
      },
    });
    expect(m.kind, MicKind.i2s);
    expect(m.i2sPins, [32, 15, 14]);
  });

  test('reads an analog MAX4466 on pin 34 (Mamfred set it by hand in WLED)', () {
    final m = MicSetup.fromCfg({
      'um': {
        'AudioReactive': {
          'digitalmic': {
            'type': 0,
            'pin': [-1, -1, -1, -1],
          },
          'analogmic': {'pin': 34},
        },
      },
    });
    expect(m.kind, MicKind.analog);
    expect(m.analogPin, 34);
    expect(m.usedPins, [34]);
  });

  test('a board without AudioReactive settings gets the build defaults', () {
    expect(MicSetup.fromCfg(const {}), MicSetup.standard);
  });

  test('analog writes type 0, its pin, and frees the I2S pins', () {
    final cfg = MicSetup.standard.copyWith(kind: MicKind.analog, analogPin: 34).toCfg();
    final ar = (cfg['um'] as Map)['AudioReactive'] as Map;
    expect((ar['digitalmic'] as Map)['type'], 0);
    expect((ar['digitalmic'] as Map)['pin'], [-1, -1, -1, -1]);
    expect((ar['analogmic'] as Map)['pin'], 34);
    final back = MicSetup.fromCfg(cfg);
    expect((back.kind, back.analogPin), (MicKind.analog, 34));
  });

  test('an analog pin outside ADC1 is refused', () {
    expect(MicSetup.standard.copyWith(kind: MicKind.analog, analogPin: 25).problem(), contains('34'));
    expect(MicSetup.standard.copyWith(kind: MicKind.analog, analogPin: 34).problem(), isNull);
  });

  test('going back to INMP441 after an analog mic starts from the standard pins', () {
    final analogCfg = MicSetup.standard.copyWith(kind: MicKind.analog, analogPin: 34).toCfg();
    final back = MicSetup.fromCfg(analogCfg).copyWith(kind: MicKind.i2s);
    expect(back.i2sPins, [32, 15, 14]);
    expect(back.problem(), isNull);
  });

  test('an INMP441 without SD or WS pins is refused', () {
    expect(MicSetup.standard.copyWith(i2sPins: [-1, 15, 14]).problem(), contains('SD'));
  });

  test('another digital chip keeps its own type number', () {
    final cfg = {
      'um': {
        'AudioReactive': {
          'digitalmic': {'type': 5, 'pin': [4, 5, 6, -1]},
        },
      },
    };
    final mic = MicSetup.fromCfg(cfg);
    expect(mic.kind, MicKind.i2s);
    final ar = (mic.toCfg()['um'] as Map)['AudioReactive'] as Map;
    expect((ar['digitalmic'] as Map)['type'], 5);
  });

  test('sameOnBoard compares only the pins the kind uses', () {
    final analog = MicSetup.standard.copyWith(kind: MicKind.analog, analogPin: 34);
    expect(analog.sameOnBoard(MicSetup.fromCfg(analog.toCfg())), isTrue);
    expect(analog.sameOnBoard(MicSetup.standard), isFalse);
    expect(MicSetup.standard.sameOnBoard(MicSetup.fromCfg(MicSetup.standard.toCfg())), isTrue);
  });
}
