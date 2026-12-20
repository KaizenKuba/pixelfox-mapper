import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

Map<String, dynamic> _info({
  String ver = '0.15.0-pf0.22',
  String time = '2026-12-20, 21:44:12',
  int uptime = 86400,
  int rssi = -60,
  int signal = 80,
  int pwr = 2000,
  int maxpwr = 8000,
  int fps = 42,
  int heap = 120000,
  int fsU = 300,
  int fsT = 1400,
}) =>
    {
      'ver': ver,
      'time': time,
      'uptime': uptime,
      'wifi': {'rssi': rssi, 'signal': signal, 'channel': 6},
      'leds': {'count': 190, 'pwr': pwr, 'maxpwr': maxpwr, 'fps': fps},
      'freeheap': heap,
      'fs': {'u': fsU, 't': fsT},
    };

HealthLevel _level(SignHealth h, String titleEn) => h.checks.firstWhere((c) => c.titleEn == titleEn).level;

void main() {
  test('a healthy sign is all OK', () {
    final h = SignHealth.fromInfo(_info(), latestPf: '0.22');
    expect(h.checks, hasLength(8));
    expect(h.worst, HealthLevel.ok);
  });

  test('stock WLED asks for the Pixel Fox firmware', () {
    expect(_level(SignHealth.fromInfo(_info(ver: '0.15.0')), 'Firmware'), HealthLevel.info);
  });

  test('older Pixel Fox firmware is a hint, not an error', () {
    final h = SignHealth.fromInfo(_info(ver: '0.15.0-pf0.9'), latestPf: '0.22');
    expect(_level(h, 'Firmware'), HealthLevel.info);
    expect(pfVersion('0.15.0-pf0.21'), (0, 21));
    expect(pfVersion('0.15.0'), isNull);
  });

  test('no clock (1970) is flagged because the schedule needs it', () {
    expect(_level(SignHealth.fromInfo(_info(time: '1970-1-1, 00:05:23')), 'Clock'), HealthLevel.warn);
  });

  test('a recent restart is mentioned', () {
    expect(_level(SignHealth.fromInfo(_info(uptime: 120)), 'Uptime'), HealthLevel.info);
  });

  test('wifi: hotspot only, weak and very weak', () {
    expect(_level(SignHealth.fromInfo(_info(rssi: 0, signal: 0)), 'Wi-Fi'), HealthLevel.info);
    expect(_level(SignHealth.fromInfo(_info(signal: 40)), 'Wi-Fi'), HealthLevel.warn);
    expect(_level(SignHealth.fromInfo(_info(signal: 10)), 'Wi-Fi'), HealthLevel.bad);
  });

  test('power: unknown when dark or limiter off, warns at the limit', () {
    expect(SignHealth.fromInfo(_info(pwr: 0, maxpwr: 0)).checks.where((c) => c.titleEn == 'Power'), isEmpty);
    expect(_level(SignHealth.fromInfo(_info(pwr: 7900, maxpwr: 8000)), 'Power'), HealthLevel.warn);
  });

  test('slow effects, low memory and full storage', () {
    final h = SignHealth.fromInfo(_info(fps: 9, heap: 15000, fsU: 1350));
    expect(_level(h, 'Speed'), HealthLevel.info);
    expect(_level(h, 'Memory'), HealthLevel.bad);
    expect(_level(h, 'Storage'), HealthLevel.bad);
    expect(h.worst, HealthLevel.bad);
  });

  test('missing fields are skipped, not guessed', () {
    final h = SignHealth.fromInfo({'ver': '0.15.0-pf0.22'});
    expect(h.checks, hasLength(1));
  });

  test('report lists every check in plain text', () {
    final r = SignHealth.fromInfo(_info(signal: 10)).report(es: true, name: 'Bar Luna');
    expect(r, contains('Bar Luna'));
    expect(r, contains('[BAD] Wi-Fi'));
  });

  test('ESP8266 boards use their own memory limits', () {
    final info = {..._info(heap: 15000), 'arch': 'esp8266'};
    expect(_level(SignHealth.fromInfo(info), 'Memory'), HealthLevel.ok);
  });
}
