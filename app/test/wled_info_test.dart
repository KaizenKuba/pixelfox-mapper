import 'package:flutter_test/flutter_test.dart';
import 'package:pixelfox_mapper/wled/wled_client.dart';

void main() {
  test('strip length is the sum of the LED outputs, not the 2D grid size', () {
    final cfg = {
      'hw': {
        'led': {
          'total': 1000,
          'ins': [
            {'start': 0, 'len': 116},
            {'start': 116, 'len': 74},
          ],
        },
      },
    };
    expect(WledInfo.stripLengthFromCfg(cfg), 190);
  });

  test('falls back to the total, and to null when cfg says nothing', () {
    expect(
        WledInfo.stripLengthFromCfg({
          'hw': {
            'led': {'total': 190}
          }
        }),
        190);
    expect(WledInfo.stripLengthFromCfg(const {}), isNull);
  });

  test('withLedCount keeps the rest of the sign info', () {
    final i = WledInfo('Pixel Fox', '0.15.0', 1000, 'esp32', true).withLedCount(190);
    expect(i.ledCount, 190);
    expect(i.name, 'Pixel Fox');
    expect(i.is2D, isTrue);
  });
}
