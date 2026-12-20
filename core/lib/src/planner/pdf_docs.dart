import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../install_check.dart';
import 'calc.dart';
import 'guide.dart';
import 'layout.dart';
import 'money.dart';
import 'pdf_drawing.dart';
import 'sales.dart';
import 'plan.dart';

part 'install_pdf.dart';

/// The three documents of the planner, as PDF bytes:
/// * [quotePdf]: the quote for the client (prices with margin, the
///   installer's logo and terms),
/// * [shoppingPdf]: what to buy, by supplier, with costs (internal),
/// * [guidePdf]: the assembly and wiring guide (internal).
///
/// Fonts come from the app (Inter TTF) so accents, µ, Ω and arrows print.
class PdfFonts {
  final pw.Font base;
  final pw.Font bold;
  const PdfFonts(this.base, this.bold);

  factory PdfFonts.fromBytes(ByteData base, ByteData bold) => PdfFonts(pw.Font.ttf(base), pw.Font.ttf(bold));
}

const _blue = PdfColor.fromInt(0xFF007AFF);
const _grey = PdfColor.fromInt(0xFF6E6E73);
const _line = PdfColor.fromInt(0xFFE2E2E6);
const _soft = PdfColor.fromInt(0xFFF5F5F7);

String _date(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

pw.ThemeData _theme(PdfFonts f) => pw.ThemeData.withFont(base: f.base, bold: f.bold).copyWith(
      defaultTextStyle: pw.TextStyle(font: f.base, fontSize: 9.5, color: PdfColors.black),
    );

pw.Widget _header(CompanyProfile co, String title, String sub) {
  pw.ImageProvider? logo;
  if (co.logoBase64.isNotEmpty) {
    try {
      logo = pw.MemoryImage(base64Decode(co.logoBase64));
    } catch (_) {}
  }
  return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
    pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      if (logo != null) pw.Container(height: 46, width: 110, alignment: pw.Alignment.topLeft, child: pw.Image(logo)),
      if (logo != null) pw.SizedBox(width: 12),
      pw.Expanded(
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(co.name.isEmpty ? 'Pixel Fox' : co.name,
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          for (final l in [
            if (co.taxId.isNotEmpty) 'RUT ${co.taxId}',
            if (co.address.isNotEmpty) co.address,
            [co.phone, co.email, co.web].where((x) => x.isNotEmpty).join(' · '),
          ])
            if (l.isNotEmpty) pw.Text(l, style: const pw.TextStyle(color: _grey, fontSize: 8.5)),
        ]),
      ),
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Text(title, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: _blue)),
        pw.Text(sub, style: const pw.TextStyle(color: _grey)),
      ]),
    ]),
    pw.SizedBox(height: 10),
    pw.Container(height: 2, color: _blue),
    pw.SizedBox(height: 12),
  ]);
}

pw.Widget _footer(pw.Context c, bool es) => pw.Container(
      alignment: pw.Alignment.centerRight,
      margin: const pw.EdgeInsets.only(top: 8),
      child: pw.Text(
          'Pixel Fox · ${es ? 'desarrollado con' : 'developed with'} DTM Innova    ${c.pageNumber}/${c.pagesCount}',
          style: const pw.TextStyle(color: _grey, fontSize: 7.5)),
    );

pw.Widget _box(String title, List<String> lines) => pw.Container(
      padding: const pw.EdgeInsets.all(9),
      decoration: pw.BoxDecoration(color: _soft, borderRadius: pw.BorderRadius.circular(6)),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(title, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: _grey, fontSize: 8)),
        pw.SizedBox(height: 3),
        for (final l in lines) if (l.isNotEmpty) pw.Text(l),
      ]),
    );

pw.Widget _table(List<String> head, List<List<String>> rows, {Map<int, pw.TableColumnWidth>? widths, Set<int> right = const {}}) =>
    pw.TableHelper.fromTextArray(
      headers: head,
      data: rows,
      border: null,
      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5, color: PdfColors.white),
      headerDecoration: const pw.BoxDecoration(color: _blue),
      cellStyle: const pw.TextStyle(fontSize: 8.5),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.5))),
      columnWidths: widths,
      cellAlignments: {for (final i in right) i: pw.Alignment.centerRight},
      headerAlignments: {for (var i = 0; i < head.length; i++) i: right.contains(i) ? pw.Alignment.centerRight : pw.Alignment.centerLeft},
    );

/// Selling points for the quote ("Incluye").
List<String> sellingPoints(PlanResult r, {bool es = true}) {
  String t(String a, String b) => es ? a : b;
  final ids = {for (final l in r.lines) l.comp.role};
  final hasMic = ids.contains('mic') || (r.controller?.flag('hasMic') ?? false);
  final neon = NeonComparison.of(r);
  final volts = lightVoltages(r);
  return [
    if (r.pixels > 0)
      t('${r.pixels} píxeles controlados uno a uno: animaciones, colores y textos a gusto.',
          '${r.pixels} individually controlled pixels: animations, colours and texts as you like.'),
    t('Más de 150 efectos y shows de temporada (Navidad, Fiestas Patrias, ofertas…).',
        'Over 150 effects and seasonal shows (Christmas, national holidays, offers…).'),
    if (hasMic) t('Reacciona a la música del local.', 'Reacts to the music in the shop.'),
    if (ids.contains('rtc')) t('Horario automático: se prende y apaga solo, sin internet.', 'Automatic schedule: turns on and off by itself, no internet needed.'),
    if (ids.contains('relay')) t('Salidas para neón, focos o máquina de humo sincronizados con el show.', 'Outputs for neon, spotlights or smoke synced with the show.'),
    t('Control desde el teléfono (Wi-Fi propio del letrero).', 'Control from the phone (the sign has its own Wi-Fi).'),
    if (r.maxWatts > 0)
      t('Consumo estimado: ${num2(r.kwhPerMonth, decimals: 1)} kWh al mes ≈ ${money(r.energyCostPerMonth)} (${num2(r.plan.settings.hoursPerDay, decimals: 0)} h/día).',
          'Estimated use: ${num2(r.kwhPerMonth, decimals: 1, spanish: false)} kWh per month ≈ ${money(r.energyCostPerMonth)} (${num2(r.plan.settings.hoursPerDay, decimals: 0, spanish: false)} h/day).'),
    if (neon != null)
      t('Frente a un neón de vidrio de ${num2(neon.metres, decimals: 1)} m usa aprox. ${neon.percentLess} % menos electricidad: ahorra cerca de ${money(neon.savingPerYear)} al año (estimado).',
          'Compared with ${num2(neon.metres, decimals: 1, spanish: false)} m of glass neon it uses about ${neon.percentLess} % less electricity: saves around ${money(neon.savingPerYear)} a year (estimate).'),
    if (volts != null)
      t('Luces en baja tensión (${_voltText(volts)}): sin alto voltaje en el letrero ni tubos de vidrio que se quiebren.',
          'Low-voltage lights (${_voltText(volts)}): no high voltage in the sign and no glass tubes to break.'),
  ];
}

String _voltText((double, double) v) {
  String n(double x) => x == x.roundToDouble() ? '${x.round()}' : '$x';
  return v.$1 == v.$2 ? '${n(v.$1)} V' : '${n(v.$1)}–${n(v.$2)} V';
}

/// [preview] = a picture of the sign for the client (PNG or JPEG, e.g.
/// the night view on the facade). Without it, the sign is drawn from the
/// SVG drawing of the plan, if there is one.
Future<Uint8List> quotePdf(PlanResult r, CompanyProfile co, PdfFonts fonts,
    {bool es = true, DateTime? date, Uint8List? preview}) async {
  String t(String a, String b) => es ? a : b;
  final p = r.plan;
  final s = p.settings;
  final day = date ?? DateTime.now();
  String m(double v) => money(v, currency: s.currency, usdRate: s.usdRate);
  final doc = pw.Document(theme: _theme(fonts), title: '${t('Cotización', 'Quote')} ${p.title}', author: co.name);

  final lines = r.quoteLines(es);
  final layout = SignLayout.fromResult(r);
  pw.Widget? picture;
  if (preview != null && preview.isNotEmpty) {
    try {
      picture = pw.Center(child: pw.Image(pw.MemoryImage(preview), height: 230, fit: pw.BoxFit.contain));
    } catch (_) {
      picture = null; // not an image: fall back to the drawing
    }
  }
  if (picture == null && layout.drawings.isNotEmpty) {
    picture = pw.Center(child: signDrawingPdf(layout, height: 210));
  }
  final body = <pw.Widget>[];
  if (s.showDetail) {
    body.add(_table(
      [t('Descripción', 'Description'), t('Cant.', 'Qty'), t('Unidad', 'Unit'), t('Valor', 'Price')],
      [
        for (final sec in QuoteSection.values)
          for (final q in lines.where((q) => q.section == sec))
            [q.text, num2(q.qty, spanish: es), q.unit, m(q.price)]
      ],
      widths: {0: const pw.FlexColumnWidth(6), 1: const pw.FlexColumnWidth(1.2), 2: const pw.FlexColumnWidth(1.3), 3: const pw.FlexColumnWidth(2)},
      right: {1, 3},
    ));
  } else {
    final tot = r.sectionTotals(es);
    body.add(_table(
      [t('Descripción', 'Description'), t('Valor', 'Price')],
      [
        for (final sec in QuoteSection.values)
          if ((tot[sec] ?? 0) > 0) [sec.label(es), m(tot[sec]!)]
      ],
      widths: {0: const pw.FlexColumnWidth(6), 1: const pw.FlexColumnWidth(2)},
      right: {1},
    ));
  }

  pw.Widget totalRow(String a, String b, {bool big = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
          pw.SizedBox(width: 120, child: pw.Text(a, textAlign: pw.TextAlign.right, style: big ? pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12) : null)),
          pw.SizedBox(width: 110, child: pw.Text(b, textAlign: pw.TextAlign.right, style: big ? pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12, color: _blue) : null)),
        ]),
      );

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.letter,
    margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 28),
    header: (c) => c.pageNumber == 1
        ? _header(co, t('Cotización', 'Quote'), '${p.quoteNumber.isEmpty ? '' : 'N° ${p.quoteNumber} · '}${_date(day)}')
        : pw.SizedBox(),
    footer: (c) => _footer(c, es),
    build: (c) => [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: _box(t('CLIENTE', 'CLIENT'), [p.client, p.clientContact, p.location])),
        pw.SizedBox(width: 10),
        pw.Expanded(
            child: _box(t('LETRERO', 'SIGN'), [
          p.title,
          if (p.widthCm > 0 && p.heightCm > 0) '${num2(p.widthCm, decimals: 0)} × ${num2(p.heightCm, decimals: 0)} cm',
          t('Validez: ${s.validityDays} días', 'Valid for ${s.validityDays} days'),
        ])),
      ]),
      if (picture != null) ...[pw.SizedBox(height: 12), picture],
      pw.SizedBox(height: 12),
      pw.Text(t('Incluye', 'Includes'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11)),
      pw.SizedBox(height: 4),
      for (final sp in sellingPoints(r, es: es)) pw.Bullet(text: sp, style: const pw.TextStyle(fontSize: 9.5)),
      if (p.notes.isNotEmpty) ...[pw.SizedBox(height: 6), pw.Text(p.notes)],
      pw.SizedBox(height: 12),
      ...body,
      pw.SizedBox(height: 8),
      totalRow(t('Neto', 'Net'), m(r.subtotal)),
      if (s.tax > 0) totalRow('${t('IVA', 'Tax')} ${(s.tax * 100).round()} %', m(r.taxAmount)),
      pw.Container(height: 0.8, color: _line, margin: const pw.EdgeInsets.only(left: 300, top: 2, bottom: 2)),
      totalRow('Total', m(r.total), big: true),
      pw.SizedBox(height: 18),
      if (co.terms.isNotEmpty) ...[
        pw.Text(t('Condiciones', 'Terms'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 3),
        pw.Text(co.terms, style: const pw.TextStyle(color: _grey)),
      ],
    ],
  ));
  return doc.save();
}

Future<Uint8List> shoppingPdf(PlanResult r, CompanyProfile co, PdfFonts fonts, {bool es = true, DateTime? date}) async {
  String t(String a, String b) => es ? a : b;
  final s = r.plan.settings;
  final doc = pw.Document(theme: _theme(fonts), title: '${t('Lista de compra', 'Shopping list')} ${r.plan.title}');
  final by = r.bySupplier();
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.letter,
    margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 28),
    header: (c) => c.pageNumber == 1 ? _header(co, t('Lista de compra', 'Shopping list'), r.plan.title) : pw.SizedBox(),
    footer: (c) => _footer(c, es),
    build: (c) => [
      for (final sup in by.keys) ...[
        pw.Text(sup, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12, color: _blue)),
        pw.SizedBox(height: 4),
        _table(
          ['□', t('Producto', 'Item'), t('Usa', 'Uses'), t('Comprar', 'Buy'), t('Costo', 'Cost'), t('Para', 'For')],
          [
            for (final l in by[sup]!)
              [
                '□',
                l.comp.name,
                '${num2(l.qty, spanish: es)} ${l.comp.unitOrDefault}',
                l.comp.pack > 1 ? '${l.packs} × ${num2(l.comp.pack, spanish: es)}' : num2(l.qty.ceilToDouble(), spanish: es),
                money(l.costClp(s.usdRate, s.chargeFullPacks)),
                l.why,
              ]
          ],
          widths: {
            0: const pw.FixedColumnWidth(16),
            1: const pw.FlexColumnWidth(5),
            2: const pw.FlexColumnWidth(1.6),
            3: const pw.FlexColumnWidth(1.5),
            4: const pw.FlexColumnWidth(1.6),
            5: const pw.FlexColumnWidth(3),
          },
          right: {4},
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 3, bottom: 12),
          child: pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                  '${t('Subtotal', 'Subtotal')} $sup: ${money(by[sup]!.fold(0.0, (a, l) => a + l.costClp(s.usdRate, s.chargeFullPacks)))}',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold))),
        ),
      ],
      pw.Text(
          '${t('Costo total de materiales', 'Total parts cost')}: ${money(r.partsCost)}   ·   ${t('Mano de obra', 'Labour')}: ${num2(r.labourHours, decimals: 1, spanish: es)} h',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 4),
      pw.Text(t('Precios en dólares convertidos a ${num2(s.usdRate, decimals: 0)} CLP por US\$.', 'USD prices converted at ${s.usdRate.round()} CLP per US\$.'),
          style: const pw.TextStyle(color: _grey, fontSize: 8)),
    ],
  ));
  return doc.save();
}

Future<Uint8List> guidePdf(PlanResult r, CompanyProfile co, PdfFonts fonts, {bool es = true}) async {
  String t(String a, String b) => es ? a : b;
  final doc = pw.Document(theme: _theme(fonts), title: '${t('Guía de armado', 'Assembly guide')} ${r.plan.title}');
  final steps = buildGuide(r, es: es);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.letter,
    margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 28),
    header: (c) => c.pageNumber == 1 ? _header(co, t('Guía de armado', 'Assembly guide'), r.plan.title) : pw.SizedBox(),
    footer: (c) => _footer(c, es),
    build: (c) => [
      if (r.warnings.isNotEmpty) ...[
        pw.Container(
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(color: const PdfColor.fromInt(0xFFFFF4E5), borderRadius: pw.BorderRadius.circular(6)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(t('Ojo', 'Heads-up'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
            for (final w in r.warnings) pw.Bullet(text: w.text(es), style: const pw.TextStyle(fontSize: 9.5)),
          ]),
        ),
        pw.SizedBox(height: 10),
      ],
      pw.Text(t('Esquema', 'Diagram'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12)),
      pw.SizedBox(height: 4),
      wiringDiagram(r, es: es),
      pw.SizedBox(height: 10),
      ...() {
        final l = SignLayout.fromResult(r);
        if (l.groups.every((g) => l.runsOf(g).isEmpty)) return <pw.Widget>[];
        return [
          pw.Text(t('Ruta de la cinta', 'Strip path'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12, color: _blue)),
          pw.SizedBox(height: 3),
          pw.Bullet(
              text: t('Pon la cinta siguiendo la línea verde: el punto y la flecha marcan el primer LED de cada grupo y hacia dónde va. '
                  'Así el mapa del programa calza sin escanear.',
                  'Lay the strip along the green line: the dot and arrow mark the first LED of each group and its direction. '
                  'Then the map from the drawing matches without scanning.'),
              style: const pw.TextStyle(fontSize: 9.5)),
          pw.Bullet(
              text: t('Línea gris punteada = cable de salto a la siguiente forma (sin LED).',
                  'Dotted grey line = jump wire to the next shape (no LEDs).'),
              style: const pw.TextStyle(fontSize: 9.5)),
          pw.SizedBox(height: 4),
          pw.Center(child: signDrawingPdf(l, style: SignStyle.route, height: 330)),
          pw.SizedBox(height: 10),
        ];
      }(),
      for (final st in steps) ...[
        pw.Text(st.title, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12, color: _blue)),
        pw.SizedBox(height: 3),
        for (final l in st.lines) pw.Bullet(text: l, style: const pw.TextStyle(fontSize: 9.5)),
        if (st.table.isNotEmpty) ...[pw.SizedBox(height: 4), _table(st.tableHead, st.table)],
        pw.SizedBox(height: 10),
      ],
    ],
  ));
  return doc.save();
}

/// Simple block diagram: supplies → feeds, controller → outputs → groups.
pw.Widget wiringDiagram(PlanResult r, {bool es = true}) {
  String t(String a, String b) => es ? a : b;
  pw.Widget chip(String text, PdfColor c, {PdfColor fg = PdfColors.white}) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        margin: const pw.EdgeInsets.only(right: 4, bottom: 4),
        decoration: pw.BoxDecoration(color: c, borderRadius: pw.BorderRadius.circular(4)),
        child: pw.Text(text, style: pw.TextStyle(color: fg, fontSize: 8)),
      );
  final rows = <pw.Widget>[];
  final pins = outputPins(r.controller);
  for (final o in r.outputs) {
    rows.add(pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.SizedBox(
          width: 120,
          child: chip('${t('Salida', 'Output')} ${o.index + 1}${o.port < pins.length ? ' · ${pins[o.port]}' : ''} · ${_vv(o.volts)}',
              _blue)),
      pw.Text('→ ', style: const pw.TextStyle(color: _grey)),
      pw.Expanded(
        child: pw.Wrap(children: [
          for (var i = 0; i < o.pieces.length; i++)
            chip('${o.pieces[i].name} (${o.pieces[i].count})${i < o.pieces.length - 1 ? ' →' : ''}', _soft, fg: PdfColors.black),
        ]),
      ),
    ]));
  }
  final mono = [for (final g in r.groups) if (g.light != null && !g.addressable && g.watts > 0) g];
  if (mono.isNotEmpty) {
    rows.add(pw.Row(children: [
      pw.SizedBox(width: 120, child: chip(t('Relés / fijo', 'Relays / fixed'), _grey)),
      pw.Text('→ ', style: const pw.TextStyle(color: _grey)),
      pw.Expanded(child: pw.Wrap(children: [for (final g in mono) chip(g.group.name, _soft, fg: PdfColors.black)])),
    ]));
  }
  for (var b = 0; b < r.psus.length; b++) {
    final bank = r.psus[b];
    for (var u = 0; u < bank.count; u++) {
      final fs = [
        for (var i = 0; i < r.feeds.length; i++)
          if (psuOf(r.feeds[i]).bank == b && psuOf(r.feeds[i]).unit == u) i
      ];
      rows.add(pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.SizedBox(width: 120, child: chip('${bank.psu.spec('watts').round()} W ${_vv(bank.volts)} #${u + 1}', PdfColors.orange700)),
        pw.Text('+ ', style: const pw.TextStyle(color: _grey)),
        pw.Expanded(
          child: pw.Wrap(children: [
            for (final i in fs)
              chip('${t('Iny.', 'Feed')} ${i + 1}: ${r.groups[r.feeds[i].groupIndex].group.name} · ${num2(r.feeds[i].fuseAmps, decimals: 1, spanish: es)} A',
                  const PdfColor.fromInt(0xFFFFE8CC),
                  fg: PdfColors.black),
          ]),
        ),
      ]));
    }
  }
  if (r.controller != null) {
    rows.insert(0, pw.Padding(padding: const pw.EdgeInsets.only(bottom: 4), child: pw.Text('${r.controllerCount} × ${r.controller!.name}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold))));
  }
  return pw.Container(
    padding: const pw.EdgeInsets.all(8),
    decoration: pw.BoxDecoration(border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(6)),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: rows),
  );
}

String _vv(double v) => '${v == v.roundToDouble() ? v.round() : v} V';

/// All three at once (for tests and the "export all" button).
Future<Map<String, Uint8List>> allPlanPdfs(PlanResult r, CompanyProfile co, PdfFonts f, {bool es = true}) async => {
      'cotizacion': await quotePdf(r, co, f, es: es),
      'compras': await shoppingPdf(r, co, f, es: es),
      'guia': await guidePdf(r, co, f, es: es),
    };
