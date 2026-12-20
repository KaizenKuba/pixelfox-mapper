import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  group('sunset', () {
    test('Iquique in December sets around 20:19 local (UTC-3)', () {
      final s = sunsetUtc(DateTime.utc(2026, 12, 21), iquique.lat, iquique.lon)!;
      final local = s.add(const Duration(hours: -3));
      // Reference (astral, NOAA method): 23:19 UTC.
      expect(local.hour * 60 + local.minute, inInclusiveRange(20 * 60 + 14, 20 * 60 + 24));
    });

    test('Iquique in June sets around 18:09 local (UTC-4)', () {
      final s = sunsetUtc(DateTime.utc(2026, 6, 21), iquique.lat, iquique.lon)!;
      final local = s.add(const Duration(hours: -4));
      // Reference (astral): 22:09 UTC.
      expect(local.hour * 60 + local.minute, inInclusiveRange(18 * 60 + 4, 18 * 60 + 14));
    });

    test('polar night has no sunset', () {
      expect(sunsetUtc(DateTime.utc(2026, 12, 21), 80, 15), isNull);
    });
  });

  group('WLED timers', () {
    const sunsetSchedule = SignSchedule(
      onAt: ScheduleStart.sunset,
      sunsetOffsetMin: 15,
      onPreset: 200,
      offEnabled: true,
      offMinutes: 23 * 60 + 30,
      days: allDays,
    );

    List<Map<String, dynamic>> ins(SignSchedule s) =>
        ((s.timersJson()['timers'] as Map)['ins'] as List).cast<Map<String, dynamic>>();

    test('always 8 regular timers, then sunrise and sunset, so WLED fills every slot', () {
      final t = ins(sunsetSchedule);
      expect(t, hasLength(10));
      expect(t[8]['hour'], 255);
      expect(t[9]['hour'], 255);
    });

    test('on at sunset + 15 min with the show, off at 23:30 every day', () {
      final t = ins(sunsetSchedule);
      expect(t[9], containsPair('en', 1));
      expect(t[9]['min'], 15);
      expect(t[9]['macro'], 200);
      expect(t[9]['dow'], 127);
      expect(t[1], containsPair('en', 1));
      expect(t[1]['hour'], 23);
      expect(t[1]['min'], 30);
      expect(t[1]['macro'], offPresetId);
      expect(t[0]['en'], 0); // no fixed start time
      expect(t[1]['start'], {'mon': 1, 'day': 1});
      expect(t[1]['end'], {'mon': 12, 'day': 31});
    });

    test('on at a fixed time uses the first timer and leaves sunset off', () {
      const s = SignSchedule(onAt: ScheduleStart.time, onMinutes: 18 * 60 + 5, onPreset: 199, days: 31);
      final t = ins(s);
      expect(t[0], containsPair('en', 1));
      expect(t[0]['hour'], 18);
      expect(t[0]['min'], 5);
      expect(t[0]['macro'], 199);
      expect(t[0]['dow'], 31); // Monday to Friday
      expect(t[9]['en'], 0);
      expect(t[1]['en'], 0); // no off time
    });

    test('schedule off clears every timer', () {
      final t = ins(const SignSchedule(enabled: false));
      expect(t.every((x) => x['en'] == 0), isTrue);
    });

    test('sunset offset stays within what WLED stores', () {
      final t = ins(const SignSchedule(onAt: ScheduleStart.sunset, sunsetOffsetMin: 200));
      expect(t[9]['min'], 59);
    });

    test('reads back what it wrote (board cfg.json)', () {
      final cfg = {...sunsetSchedule.timersJson()};
      final back = SignSchedule.fromCfg(cfg);
      expect(back.enabled, isTrue);
      expect(back.onAt, ScheduleStart.sunset);
      expect(back.sunsetOffsetMin, 15);
      expect(back.onPreset, 200);
      expect(back.offEnabled, isTrue);
      expect(back.offMinutes, 23 * 60 + 30);
      expect(back.days, allDays);
    });

    test('a board with no timers reads as no schedule', () {
      expect(SignSchedule.fromCfg(const {}).enabled, isFalse);
    });

    test('location and time zone offset go with the timers', () {
      final j = sunsetSchedule.locationJson(lat: -20.23, lon: -70.14, utcOffset: const Duration(hours: -3));
      final ntp = (j['if'] as Map)['ntp'] as Map;
      expect(ntp['lt'], -20.23);
      expect(ntp['ln'], -70.14);
      expect(ntp['tz'], 0);
      expect(ntp['offset'], -10800);
    });
  });

  test('the off preset only turns the sign off', () {
    expect(offPresetJson(), {'psave': offPresetId, 'n': 'Apagar (horario)', 'o': true, 'on': false});
  });

  test('sunset after midnight UTC falls on the next UTC day', () {
    final s = sunsetUtc(DateTime.utc(2026, 12, 21), -53.1638, -70.9171)!;
    expect(s.day, 22);
    expect(s.hour, inInclusiveRange(0, 2));
  });

  test('sunset offset stored as a byte reads back as negative', () {
    const s = SignSchedule(sunsetOffsetMin: -30);
    final cfg = s.timersJson();
    ((cfg['timers'] as Map)['ins'] as List)[9]['min'] = 226;
    expect(SignSchedule.fromCfg(cfg).sunsetOffsetMin, -30);
  });

  test('a Monday-only schedule still differs from the cleared timers', () {
    final cleared = const SignSchedule(days: 1).clearedTimersJson();
    for (final t in (cleared['timers'] as Map)['ins'] as List) {
      expect(t['en'], 0);
      expect(t['dow'], 0);
    }
  });
}
