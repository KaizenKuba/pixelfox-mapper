import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  test('WS2815 and WS2811 use the WLED digital type 22', () {
    expect(ledChips.firstWhere((c) => c.id == 'ws2815').type, 22);
    expect(ledChips.firstWhere((c) => c.id == 'ws2811').order, 1);
    expect(ledChips.map((c) => c.id).toSet().length, ledChips.length);
  });

  test('finds the chip of a board output, by type then colour order', () {
    expect(chipFor(22, 0)!.id, 'ws2812b');
    expect(chipFor(22, 1)!.id, 'ws2811');
    expect(chipFor(30, 0)!.id, 'sk6812w');
    expect(chipFor(51, 0)!.twoWire, isTrue);
    expect(chipFor(99, 0), isNull);
  });

  test('reads outputs from cfg.json and writes them back with new starts', () {
    final cfg = {
      'hw': {
        'led': {
          'ins': [
            {'start': 0, 'len': 116, 'pin': [2], 'order': 0, 'rev': false, 'skip': 0, 'type': 22, 'ref': false},
            {'start': 116, 'len': 74, 'pin': [4], 'order': 1, 'rev': true, 'skip': 0, 'type': 22},
          ]
        }
      }
    };
    final outs = ledOutputsFromCfg(cfg);
    expect(outs, hasLength(2));
    expect(outs[1].count, 74);
    expect(outs[1].rest['rev'], isTrue);

    final changed = [outs[0].copyWith(count: 120, type: 30), outs[1]];
    final ins = ((ledOutputsCfg(changed)['hw'] as Map)['led'] as Map)['ins'] as List;
    expect(ins[0], containsPair('type', 30));
    expect(ins[0], containsPair('len', 120));
    expect(ins[1], containsPair('start', 120));
    expect(ins[1], containsPair('rev', true));
    expect(ins[1], containsPair('pin', [4]));
  });

  test('empty cfg has no outputs', () {
    expect(ledOutputsFromCfg({}), isEmpty);
  });

  test('checks count, pins and the clock wire', () {
    const ok = LedOutput(type: 22, order: 0, pins: [2], count: 190);
    expect(checkOutput(ok, chipFor(22, 0)), isNull);
    expect(checkOutput(ok.copyWith(count: 0), null), contains('entre 1 y 4096'));
    expect(checkOutput(ok.copyWith(type: 51), chipFor(51, 4)), contains('dos pines'));
    expect(checkOutput(ok.copyWith(pins: [5, 5]), null), contains('mismo pin'));
    expect(checkOutput(ok.copyWith(pins: [60]), null), contains('pin válido'));
  });

  test('finds pins used twice and checks what the board kept', () {
    const a = LedOutput(type: 22, order: 0, pins: [2], count: 116);
    const b = LedOutput(type: 22, order: 0, pins: [2], count: 74);
    expect(sharedPins([a, b]), {2});
    expect(sharedPins([a, b.copyWith(pins: [4])]), isEmpty);
    expect(sameOutputs([a, b], [a]), isFalse);
    expect(sameOutputs([a], [a.copyWith(count: 100)]), isFalse);
    expect(sameOutputs([a], [a]), isTrue);
    expect(checkOutput(a.copyWith(count: 0), null, en: true), contains('1 to 4096'));
  });
}
