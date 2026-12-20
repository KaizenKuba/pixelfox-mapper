part of 'pdf_docs.dart';

const _green = PdfColor.fromInt(0xFF34C759);
const _red = PdfColor.fromInt(0xFFFF3B30);

/// Sticker size in mm (fits inside a channel letter or a light box door).
const _labelW = 100.0, _labelH = 70.0;

/// Handover report: what was tested at the install, with the sign's
/// sticker at the end so the client keeps both.
Future<Uint8List> installReportPdf(InstallReport r, SignLabel label, CompanyProfile co, PdfFonts fonts,
    {bool es = true}) async {
  final doc = pw.Document(theme: _theme(fonts));
  final rows = [
    for (final x in r.results)
      [x.step.title(es: es), x.ok ? (es ? 'OK' : 'OK') : (es ? 'Falla' : 'Fail'), x.note],
  ];
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    footer: (c) => _footer(c, es),
    build: (c) => [
      _header(co, es ? 'Acta de instalación' : 'Installation report', _date(r.date)),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
            child: _box(es ? 'LETRERO' : 'SIGN', [
          r.signName,
          '${r.ledCount} LED',
          if (label.power.isNotEmpty) label.power,
          if (r.firmware.isNotEmpty) 'Firmware ${r.firmware}',
        ])),
        pw.SizedBox(width: 10),
        pw.Expanded(child: _verdict(r, es)),
      ]),
      pw.SizedBox(height: 14),
      _table([es ? 'Prueba' : 'Check', es ? 'Resultado' : 'Result', es ? 'Nota' : 'Note'], rows,
          widths: const {0: pw.FlexColumnWidth(3), 1: pw.FlexColumnWidth(1.2), 2: pw.FlexColumnWidth(4)}),
      pw.SizedBox(height: 22),
      pw.Text(es ? 'Etiqueta del letrero (recortar y pegar dentro):' : 'Sign sticker (cut out and stick inside):',
          style: const pw.TextStyle(color: _grey)),
      pw.SizedBox(height: 6),
      _label(label, co, es),
      pw.SizedBox(height: 30),
      pw.Row(children: [
        pw.Expanded(child: _signature(es ? 'Instalador' : 'Installer')),
        pw.SizedBox(width: 30),
        pw.Expanded(child: _signature(es ? 'Cliente' : 'Client')),
      ]),
    ],
  ));
  return doc.save();
}

/// One sticker at real size, with a cut line, centred on an A4 page.
Future<Uint8List> signLabelPdf(SignLabel label, CompanyProfile co, PdfFonts fonts, {bool es = true}) async {
  final doc = pw.Document(theme: _theme(fonts));
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (c) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text(es ? 'Etiqueta del letrero' : 'Sign sticker', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
      pw.Text(
          es
              ? 'Imprime al 100 % (sin ajustar a la página), recorta por la línea y pégala dentro del letrero, junto a la placa.'
              : 'Print at 100 % (no fit to page), cut along the line and stick it inside the sign, next to the board.',
          style: const pw.TextStyle(color: _grey)),
      pw.SizedBox(height: 20),
      pw.Center(child: _label(label, co, es)),
    ]),
  ));
  return doc.save();
}

pw.Widget _verdict(InstallReport r, bool es) {
  final ok = r.passed;
  return pw.Container(
    padding: const pw.EdgeInsets.all(9),
    decoration: pw.BoxDecoration(
        color: ok ? const PdfColor.fromInt(0xFFE8F8EC) : const PdfColor.fromInt(0xFFFDECEC),
        borderRadius: pw.BorderRadius.circular(6)),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text(es ? 'RESULTADO' : 'RESULT', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: _grey, fontSize: 8)),
      pw.SizedBox(height: 3),
      pw.Text(
          ok
              ? (es ? 'Todo funciona' : 'Everything works')
              : (es ? '${r.failures.length} prueba(s) con falla' : '${r.failures.length} check(s) failed'),
          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: ok ? _green : _red)),
    ]),
  );
}

pw.Widget _signature(String who) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Container(height: 0.6, color: PdfColors.black),
      pw.SizedBox(height: 3),
      pw.Text(who, style: const pw.TextStyle(color: _grey)),
    ]);

pw.Widget _qr(String data, String caption) => pw.Column(children: [
      pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: data, width: 24 * PdfPageFormat.mm, height: 24 * PdfPageFormat.mm),
      pw.SizedBox(height: 2),
      pw.Text(caption, style: const pw.TextStyle(fontSize: 6.5, color: _grey)),
    ]);

pw.Widget _label(SignLabel l, CompanyProfile co, bool es) {
  final lines = [
    if (l.ledCount > 0) '${l.ledCount} LED',
    if (l.power.isNotEmpty) l.power,
    if (l.wifiName.isNotEmpty) 'Wi-Fi: ${l.wifiName}${l.wifiPassword.isEmpty ? '' : ' · ${l.wifiPassword}'}',
    '${es ? 'Control' : 'Control'}: ${l.url}',
    if (l.installed.isNotEmpty) '${es ? 'Instalado' : 'Installed'}: ${l.installed}',
  ];
  final maker = [co.name, co.phone].where((x) => x.isNotEmpty).join(' · ');
  return pw.Container(
    width: _labelW * PdfPageFormat.mm,
    height: _labelH * PdfPageFormat.mm,
    padding: const pw.EdgeInsets.all(8),
    decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _grey, width: 0.6, style: pw.BorderStyle.dashed), borderRadius: pw.BorderRadius.circular(4)),
    child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Expanded(
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(l.signName.isEmpty ? 'Pixel Fox' : l.signName,
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold), maxLines: 2),
          pw.SizedBox(height: 4),
          for (final t in lines) pw.Text(t, style: const pw.TextStyle(fontSize: 7.5)),
          pw.Spacer(),
          if (maker.isNotEmpty)
            pw.Text('${es ? 'Soporte' : 'Support'}: $maker', style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold)),
        ]),
      ),
      pw.SizedBox(width: 6),
      pw.Column(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        if (l.wifiName.isNotEmpty) _qr(wifiQrText(l.wifiName, l.wifiPassword), es ? '1. Conectar Wi-Fi' : '1. Join Wi-Fi'),
        _qr(l.url, l.wifiName.isNotEmpty ? (es ? '2. Abrir control' : '2. Open control') : (es ? 'Abrir control' : 'Open control')),
      ]),
    ]),
  );
}
