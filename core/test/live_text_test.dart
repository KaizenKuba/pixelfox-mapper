import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  test('accents and Spanish signs become letters the board can draw', () {
    expect(signText('¡Oferta del Año! Ñandú'), '!Oferta del Ano! Nandu');
    expect(signText('  Café   abierto 😀 '), 'Cafe abierto');
  });

  test('text is cut to what WLED keeps', () {
    expect(signText('x' * 100).length, maxSignText);
  });

  test('live tokens pass through unchanged', () {
    expect(signText(timeToken), '#HHMM');
  });

  test('state sets the effect, text, size and colour on segment 0', () {
    final s = liveTextState(fxId: 122, text: 'Hola', size: 5, rgb: 0xFF8000, speed: 300);
    final seg = (s['seg'] as List).first as Map;
    expect(seg['fx'], 122);
    expect(seg['n'], 'Hola');
    expect(seg['c2'], 255);
    expect(seg['sx'], 255);
    expect(seg['col'], [
      [255, 128, 0]
    ]);
    expect(s.containsKey('bri'), isFalse);
  });

  test('first free preset number skips used ones', () {
    expect(freePresetId({'0': {}, '1': {}, '2': {}, '4': {}}), 3);
    expect(freePresetId({for (var i = 1; i <= 198; i++) '$i': {}}), isNull);
  });

  test('every letter size lands on the size WLED will draw', () {
    // WLED: size = c2 * 4 ~/ 255 + 1
    for (var size = 1; size <= textSizes; size++) {
      final seg = (liveTextState(fxId: 1, text: 'a', size: size)['seg'] as List).first as Map;
      expect((seg['c2'] as int) * 4 ~/ 255 + 1, size);
    }
  });

  test('more Latin letters are kept as plain letters', () {
    expect(signText('João Straße'), 'Joao Strasse');
  });

  test('a cut never leaves half a live token', () {
    final s = signText('${'x' * 61} #HHMM');
    expect(s.contains('#'), isFalse);
  });

  test('preset names stay short', () {
    expect(textPresetName('x' * 60).length, lessThanOrEqualTo(24));
  });
}
