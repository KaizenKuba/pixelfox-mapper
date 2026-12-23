import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

ScanReport _report(List<ExposureSample> log, {(double, double)? range = (-4, 2)}) => ScanReport(
      appVersion: '0.34.0',
      method: 'rgb',
      ledCount: 3,
      result: ScanResult(3, 10, 10, const {}, 0),
      photos: const [],
      device: 'samsung SM-A346M (Android 14)',
      exposureRange: range,
      exposureLog: log,
      exposureOffset: -2.4,
    );

void main() {
  test('slider that darkens the room is reported as working', () {
    final log = [const ExposureSample(0, 120, 20, 0.4), const ExposureSample(-3, 25, 180, 0.05)];
    expect(sliderDarkens(log), isTrue);
  });

  test('camera that ignores the exposure offset is reported', () {
    final log = [const ExposureSample(0, 120, 20, 0.4), const ExposureSample(-3, 115, 25, 0.4)];
    expect(sliderDarkens(log), isFalse);
  });

  test('too small a slider move tells nothing', () {
    final log = [const ExposureSample(0, 120, 20, 0.4), const ExposureSample(-0.3, 110, 22, 0.4)];
    expect(sliderDarkens(log), isNull);
    expect(sliderDarkens(const []), isNull);
  });

  test('a short move that clearly darkens counts (Samsung A34 report, 23.12)', () {
    // Mamfred's A34 only goes down to -2 EV: from -1.1 to -2.0 the room
    // went from 40.5 to 27 (a third darker). That is a working slider.
    final log = [const ExposureSample(-1.1, 40.5, 107, 0.09), const ExposureSample(-2.0, 27.0, 172, 0.131)];
    expect(sliderDarkens(log), isTrue);
  });

  test('a short move without change is not yet a broken slider', () {
    final log = [const ExposureSample(-1.1, 40.5, 107, 0.09), const ExposureSample(-2.0, 40.0, 110, 0.09)];
    expect(sliderDarkens(log), isNull);
  });

  test('report carries phone, exposure range and slider verdict', () {
    final r = _report([const ExposureSample(0, 120, 20, 0.4), const ExposureSample(-3, 110, 22, 0.4)]);
    final j = r.toJson();
    expect(j['device'], 'samsung SM-A346M (Android 14)');
    expect(j['exposureRange'], [-4, 2]);
    expect(j['sliderDarkens'], isFalse);
    expect((j['exposureLog'] as List).length, 2);
    final html = scanReportHtml(r, scanContactSheet([ColorImage.fromRgb(4, 4, Uint8List(48))]));
    expect(html, contains('SM-A346M'));
    expect(html, contains('no oscurece'));
  });

  test('phone without exposure control says so', () {
    final r = _report(const [], range: (0, 0));
    final html = scanReportHtml(r, scanContactSheet([ColorImage.fromRgb(4, 4, Uint8List(48))]));
    expect(html, contains('no deja'));
  });
}

