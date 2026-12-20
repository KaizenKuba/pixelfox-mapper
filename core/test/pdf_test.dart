import 'dart:io';
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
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
}
