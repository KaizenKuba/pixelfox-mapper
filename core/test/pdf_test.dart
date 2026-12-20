import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

void main() {
  test('quote, shopping list and guide PDFs are written (ES and EN)', () async {
    ByteData font(String n) => ByteData.sublistView(File('../app/assets/fonts/$n').readAsBytesSync());
    final fonts = PdfFonts.fromBytes(font('Inter-400.ttf'), font('Inter-600.ttf'));
    final r = planSign(SignPlan.example().copyWith(quoteNumber: '2026-001'), defaultLibrary());
    const co = CompanyProfile(name: 'DTM Ltda', address: 'San Martín 738, Iquique', phone: '+56 9 0000 0000');
    final out = Directory('build/pdf')..createSync(recursive: true);
    for (final es in [true, false]) {
      final docs = await allPlanPdfs(r, co, fonts, es: es);
      for (final e in docs.entries) {
        expect(e.value.length, greaterThan(2000));
        expect(String.fromCharCodes(e.value.take(5)), '%PDF-');
        File('${out.path}/${e.key}-${es ? 'es' : 'en'}.pdf').writeAsBytesSync(e.value);
      }
    }
    expect(buildGuide(r).length, greaterThanOrEqualTo(7));
  });

  test('quote shows the sign and the guide the strip path when there is a drawing', () async {
    ByteData font(String n) => ByteData.sublistView(File('../app/assets/fonts/$n').readAsBytesSync());
    final fonts = PdfFonts.fromBytes(font('Inter-400.ttf'), font('Inter-600.ttf'));
    List<math.Point<double>> ring(double cx, double r) =>
        [for (var i = 0; i <= 24; i++) math.Point(cx + r * math.cos(i * math.pi / 12), 100 + r * math.sin(i * math.pi / 12))];
    final plan = SignPlan(title: 'OO', groups: [
      PlanGroup(name: 'O1', componentId: 'led-ws2812b-5v-30', lengthM: 0.6, shape: [ring(100, 95)]),
      PlanGroup(name: 'O2', componentId: 'led-ws2812b-5v-30', lengthM: 0.6, shape: [ring(320, 95)]),
    ]);
    final r = planSign(plan, defaultLibrary());
    const co = CompanyProfile(name: 'DTM Ltda');
    final plain = await quotePdf(planSign(plan.copyWith(groups: [for (final g in plan.groups) g.copyWith(shape: const [])]), defaultLibrary()), co, fonts);
    final drawn = await quotePdf(r, co, fonts);
    expect(drawn.length, greaterThan(plain.length));
    // A picture from the night view replaces the drawing; junk bytes fall back to it.
    final png = Uint8List.fromList(img.encodePng(img.Image(width: 40, height: 20)..clear(img.ColorRgb8(200, 80, 0))));
    final withPhoto = await quotePdf(r, co, fonts, preview: png);
    expect(String.fromCharCodes(withPhoto.take(5)), '%PDF-');
    final junk = await quotePdf(r, co, fonts, preview: Uint8List.fromList([1, 2, 3]));
    expect(junk.length, greaterThan(plain.length));
    final guide = await guidePdf(r, co, fonts);
    final guidePlain = await guidePdf(planSign(plan.copyWith(groups: [for (final g in plan.groups) g.copyWith(shape: const [])]), defaultLibrary()), co, fonts);
    expect(guide.length, greaterThan(guidePlain.length));
    final out = Directory('build/pdf')..createSync(recursive: true);
    File('${out.path}/cotizacion-dibujo.pdf').writeAsBytesSync(drawn);
    File('${out.path}/guia-dibujo.pdf').writeAsBytesSync(guide);
  });
}
