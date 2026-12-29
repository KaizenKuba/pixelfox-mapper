import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  Map<String, dynamic> cfg(List<int> pins, {bool low = false}) => {
    'um': {
      'PixelFox': {'textFrom': 116, 'micOn': false, 'autoShowFx': 187, 'studioFx': 214, 'relayPins': pins, 'relayActiveLow': low},
    },
  };

  test('reads every relay slot (the firmware uses each one on its own)', () {
    final r = RelaySetup.fromCfg(cfg([25, 26, -1, 27, -1, -1, -1, -1], low: true));
    expect(r.pins, [25, 26, -1, 27]);
    expect(r.activeLow, isTrue);
    expect(RelaySetup.fromCfg(const {}).pins, isEmpty);
  });

  test('writes 8 pins and keeps the other usermod settings', () {
    final out = RelaySetup([25], activeLow: true).toCfg(cfg([-1, -1, -1, -1, -1, -1, -1, -1]));
    final pf = (out['um'] as Map)['PixelFox'] as Map;
    expect(pf['relayPins'], [25, -1, -1, -1, -1, -1, -1, -1]);
    expect(pf['relayActiveLow'], isTrue);
    // The usermod resets what is missing: textFrom and micOn go back as they were.
    expect(pf['textFrom'], 116);
    expect(pf['micOn'], false);
    expect(pf.containsKey('studioFx'), isFalse);
  });

  test('parses the pins text', () {
    expect(RelaySetup.parsePins('25, 26 27'), [25, 26, 27]);
    expect(RelaySetup.parsePins(''), isEmpty);
    expect(RelaySetup.parsePins('25, x'), isNull);
  });

  test('problems: taken pins, input-only pins, repeats', () {
    expect(RelaySetup([25]).problem(taken: [2, 34]), isNull);
    expect(RelaySetup([2]).problem(taken: [2]), contains('ya lo usa'));
    expect(RelaySetup([35]).problem(), contains('solo sirve de entrada'));
    expect(RelaySetup([25, 25]).problem(), contains('mismo pin'));
    expect(RelaySetup(List.filled(9, 1)).problem(), contains('Máximo'));
  });

  test('an empty relay slot set on WLED\'s page is kept, not erased', () {
    final r = RelaySetup.fromCfg({
      'um': {
        'PixelFox': {'relayPins': [-1, 26, -1, -1, -1, -1, -1, -1]},
      },
    });
    expect(r.pins, [-1, 26]);
    expect(r.pinsText, '-, 26');
    expect(RelaySetup.parsePins('-, 26'), [-1, 26]);
    expect((r.toCfg({})['um']['PixelFox'] as Map)['relayPins'], [-1, 26, -1, -1, -1, -1, -1, -1]);
    expect(r.problem(), isNull);
  });

  test('GPIO 34-39 are fine for relays on an ESP32-S3', () {
    expect(RelaySetup([38]).problem(), isNotNull);
    expect(RelaySetup([38]).problem(classicEsp32: false), isNull);
  });
}
