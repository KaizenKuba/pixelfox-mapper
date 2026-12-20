import 'dart:io';
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

List<int> _px(Uint8List f, int i) => [f[i * 3], f[i * 3 + 1], f[i * 3 + 2]];

void main() {
  final groups = [StudioGroup('a', 'Logo', List.generate(116, (i) => i)), StudioGroup('b', 'Texto', List.generate(74, (i) => 116 + i))];

  test('steps: power, three colours, then one step per group', () {
    final steps = installSteps(190, groups);
    expect(steps.map((s) => s.kind), [
      InstallStepKind.white,
      InstallStepKind.red,
      InstallStepKind.green,
      InstallStepKind.blue,
      InstallStepKind.group,
      InstallStepKind.group,
    ]);
    expect(steps[4].group?.name, 'Logo');
  });

  test('without groups the whole strip is checked as one', () {
    final steps = installSteps(50, const []);
    final g = steps.last;
    expect(g.kind, InstallStepKind.group);
    expect(g.group?.leds.length, 50);
  });

  test('frames: colour steps light every LED, a group lights only its LEDs, first green and last red', () {
    final steps = installSteps(190, groups);
    final white = steps[0].frame(190);
    expect(white.length, 190 * 3);
    expect(_px(white, 189), [77, 77, 77]);
    expect(_px(steps[1].frame(190), 5), [128, 0, 0]);
    expect(_px(steps[3].frame(190), 5), [0, 0, 128]);

    final text = steps[5].frame(190);
    expect(_px(text, 10), [0, 0, 0]); // logo off
    expect(_px(text, 116), [0, 255, 0]); // first LED of the text
    expect(_px(text, 189), [255, 0, 0]); // last
    expect(_px(text, 150), [90, 90, 90]);
  });

  test('group LEDs past the sign length are ignored', () {
    final steps = installSteps(10, [StudioGroup('x', 'X', [8, 9, 10, 11])]);
    final f = steps.last.frame(10);
    expect(f.length, 30);
    expect(_px(f, 9), [255, 0, 0]); // last LED that exists
  });

  test('report passes only when every step is OK', () {
    final steps = installSteps(190, groups);
    final ok = InstallReport(
        signName: 'PIXEL FOX', firmware: '0.15', ledCount: 190, date: DateTime(2026, 12, 21),
        results: [for (final s in steps) InstallResult(s, true)]);
    expect(ok.passed, isTrue);
    final bad = ok.withResult(5, InstallResult(steps[5], false, note: 'letra X apagada'));
    expect(bad.passed, isFalse);
    expect(ok.passed, isTrue); // original unchanged
    expect(bad.failures.single.note, 'letra X apagada');
  });

  test('report and label PDFs are written', () async {
    ByteData font(String n) => ByteData.sublistView(File('../app/assets/fonts/$n').readAsBytesSync());
    final fonts = PdfFonts.fromBytes(font('Inter-400.ttf'), font('Inter-600.ttf'));
    const co = CompanyProfile(name: 'DTM Ltda', phone: '+56 9 0000 0000');
    final steps = installSteps(190, groups);
    final report = InstallReport(
        signName: 'PIXEL FOX', firmware: '0.15', ledCount: 190, date: DateTime(2026, 12, 21),
        results: [for (final s in steps) InstallResult(s, s.kind != InstallStepKind.blue, note: s.kind == InstallStepKind.blue ? 'azul débil' : '')]);
    const label = SignLabel(
        signName: 'PIXEL FOX', address: '4.3.2.1', wifiName: 'WLED-AP', wifiPassword: 'wled1234',
        ledCount: 190, power: 'Fuente 5 V 20 A', installed: '21-12-2026');
    final out = Directory('build/pdf')..createSync(recursive: true);
    for (final es in [true, false]) {
      final r = await installReportPdf(report, label, co, fonts, es: es);
      final l = await signLabelPdf(label, co, fonts, es: es);
      for (final b in [r, l]) {
        expect(String.fromCharCodes(b.take(5)), '%PDF-');
        expect(b.length, greaterThan(2000));
      }
      File('${out.path}/acta-${es ? 'es' : 'en'}.pdf').writeAsBytesSync(r);
      File('${out.path}/etiqueta-${es ? 'es' : 'en'}.pdf').writeAsBytesSync(l);
    }
  });

  test('Wi-Fi QR text escapes special characters', () {
    expect(wifiQrText('Mi;Red', r'pa:ss\1'), r'WIFI:T:WPA;S:Mi\;Red;P:pa\:ss\\1;;');
    expect(wifiQrText('Abierta', ''), 'WIFI:T:nopass;S:Abierta;;');
  });

  test('a host that starts with http is still given the scheme', () {
    expect(const SignLabel(signName: '', address: 'httpbin.local').url, 'http://httpbin.local');
    expect(const SignLabel(signName: '', address: 'https://x.cl').url, 'https://x.cl');
  });
}
