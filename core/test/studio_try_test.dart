import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  test('PF effect clip becomes a full board segment with its options', () {
    final c = StudioClip(
      id: 'a',
      track: 0,
      startMs: 0,
      durMs: 1000,
      name: 'PF Beat ripples',
      speed: 90,
      amount: 200,
      hue: 10,
      size: 50,
      mirror: true,
      bright: 180,
    );
    final seg = tryOnSignSegment(c, 191)!;
    expect(seg['fx'], 191);
    expect(seg['sx'], 90);
    expect(seg['ix'], 200);
    expect(seg['c1'], 138);
    expect(seg['c2'], 50);
    expect(seg['c3'], pfZoneAll);
    expect(seg['o2'], isTrue);
    expect(seg['bri'], 180);
    expect(seg.containsKey('col'), isFalse);
  });

  test('own colours are sent when the clip uses them', () {
    final c = StudioClip(id: 'a', track: 0, startMs: 0, durMs: 1000, name: 'PF Fire', tint: true, colorA: 0xFFFF0000);
    expect(tryOnSignSegment(c, 5)!['col'], [
      [255, 0, 0],
      [0x1E, 0x64, 0xFF],
    ]);
  });

  test('pictures and non-PF effects cannot be tried on the sign', () {
    expect(tryOnSignSegment(StudioClip(id: 'a', track: 0, startMs: 0, durMs: 1, kind: ClipKind.image), 1), isNull);
    expect(tryOnSignSegment(StudioClip(id: 'a', track: 0, startMs: 0, durMs: 1, name: 'Solid'), 1), isNull);
  });
}
