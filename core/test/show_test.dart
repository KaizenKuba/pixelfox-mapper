import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  Show sample() => Show(name: 'Tienda', steps: [
        ShowStep(fx: 190, fxName: 'PF Fire', seconds: 12, fade: 1.5, speed: 90),
        ShowStep(fx: 205, fxName: 'PF Sound shapes', seconds: 30, color: [0, 200, 255]),
      ]);

  test('encode / decode keeps every field', () {
    final s = Show.decode(sample().encode());
    expect(s.name, 'Tienda');
    expect(s.steps.length, 2);
    expect(s.steps[0].fxName, 'PF Fire');
    expect(s.steps[0].seconds, 12);
    expect(s.steps[0].fade, 1.5);
    expect(s.steps[0].speed, 90);
    expect(s.steps[1].color, [0, 200, 255]);
    expect(s.totalSeconds, 42);
  });

  test('WLED presets: one per step, then a looping playlist at boot', () {
    final calls = sample().wledPresets();
    expect(calls.length, 3);
    expect(calls[0]['psave'], Show.playlistId + 1);
    expect(calls[0]['o'], true);
    expect((calls[0]['seg'] as List).first['fx'], 190);
    final pl = calls.last;
    expect(pl['psave'], Show.playlistId);
    expect(pl['bootps'], Show.playlistId);
    final p = pl['playlist'] as Map;
    expect(p['ps'], [Show.playlistId + 1, Show.playlistId + 2]);
    expect(p['dur'], [120, 300]); // tenths of a second
    expect(p['transition'], [15, 10]);
    expect(p['repeat'], 0);
  });

  test('values are clamped to what WLED accepts', () {
    final s = Show(steps: [ShowStep(fx: 1, fxName: 'x', seconds: 0, brightness: 999, color: [300, -5, 10])]);
    final c = s.wledPresets(startAtBoot: false);
    expect(c.last.containsKey('bootps'), false);
    expect((c.last['playlist'] as Map)['dur'], [10]);
    expect(c.first['bri'], 255);
    expect(((c.first['seg'] as List).first['col'] as List).first, [255, 0, 10]);
  });

  test('stale preset ids after the show got shorter', () {
    expect(Show.staleIds(4, 2), [Show.playlistId + 3, Show.playlistId + 4]);
    expect(Show.staleIds(1, 3), isEmpty);
  });
}
