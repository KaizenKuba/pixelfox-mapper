import 'dart:convert';
import 'dart:math' as math;

/// A sign project in the hardware planner (`.pfplan` file).
///
/// The installer lists the groups of the sign (the logo, each letter, a
/// neon line...) in the order the data cable goes through them, says
/// what light each one uses and how much of it (metres of outline, area
/// to fill, or a number of modules). The planner (`calc.dart`) turns
/// that into LEDs, power, controller outputs, a shopping list, a quote
/// and the assembly guide.

/// How a group is lit.
enum GroupMode {
  /// Strip or neon along the outline: [PlanGroup.lengthM] metres.
  outline('outline', 'Contorno (metros)', 'Outline (metres)'),

  /// Even backlit fill (channel letters, light boxes): rows of strip
  /// every [PlanGroup.spacingCm] over [PlanGroup.areaM2].
  fill('fill', 'Relleno (área)', 'Fill (area)'),

  /// A number of modules / pixels: [PlanGroup.units].
  units('units', 'Unidades (módulos)', 'Units (modules)');

  final String id;
  final String es;
  final String en;
  const GroupMode(this.id, this.es, this.en);
  String label(bool spanish) => spanish ? es : en;
  static GroupMode byId(String id) => GroupMode.values.firstWhere((m) => m.id == id, orElse: () => outline);
}

/// One group of the sign (becomes an LED group for the scan and studio).
class PlanGroup {
  final String name;
  final String componentId;
  final GroupMode mode;
  final double lengthM;
  final double areaM2;
  final double spacingCm;
  final int units;

  /// The same group repeated (e.g. 2 identical faces).
  final int copies;

  /// For lights that are not addressable (single-colour neon): switched
  /// by a relay from the show. If false they are simply always on.
  final bool onRelay;

  final String notes;

  /// Drawing of the group in millimetres on the sign (y down), from the
  /// SVG import: closed or open lines. Empty = typed by hand. Used for
  /// the LED map without scanning, the night preview and cut files.
  final List<List<math.Point<double>>> shape;

  const PlanGroup({
    required this.name,
    required this.componentId,
    this.mode = GroupMode.outline,
    this.lengthM = 0,
    this.areaM2 = 0,
    this.spacingCm = 10,
    this.units = 0,
    this.copies = 1,
    this.onRelay = true,
    this.notes = '',
    this.shape = const [],
    this.strip = const [],
    this.stripGapMm = 15,
    this.stripEdgeMm = 0,
  });

  bool get hasShape => shape.any((l) => l.length >= 2);

  /// Strip drawn by hand over the drawing ("Dibujar la cinta"), mm, in
  /// data order. When set it decides the LEDs of a strip group.
  final List<List<math.Point<double>>> strip;

  bool get hasStrip => strip.any((l) => l.length >= 2);

  /// Free space at each cut of a drawn strip for the solder pad and wire, mm.
  final double stripGapMm;

  /// Strip kept at least this far inside the cut-out, mm.
  final double stripEdgeMm;

  PlanGroup copyWith({
    String? name,
    String? componentId,
    GroupMode? mode,
    double? lengthM,
    double? areaM2,
    double? spacingCm,
    int? units,
    int? copies,
    bool? onRelay,
    String? notes,
    List<List<math.Point<double>>>? shape,
    List<List<math.Point<double>>>? strip,
    double? stripGapMm,
    double? stripEdgeMm,
  }) =>
      PlanGroup(
        name: name ?? this.name,
        componentId: componentId ?? this.componentId,
        mode: mode ?? this.mode,
        lengthM: lengthM ?? this.lengthM,
        areaM2: areaM2 ?? this.areaM2,
        spacingCm: spacingCm ?? this.spacingCm,
        units: units ?? this.units,
        copies: copies ?? this.copies,
        onRelay: onRelay ?? this.onRelay,
        notes: notes ?? this.notes,
        shape: shape ?? this.shape,
        strip: strip ?? this.strip,
        stripGapMm: stripGapMm ?? this.stripGapMm,
        stripEdgeMm: stripEdgeMm ?? this.stripEdgeMm,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'component': componentId,
        'mode': mode.id,
        'lengthM': lengthM,
        'areaM2': areaM2,
        'spacingCm': spacingCm,
        'units': units,
        'copies': copies,
        'onRelay': onRelay,
        if (notes.isNotEmpty) 'notes': notes,
        if (hasShape) 'shape': [for (final l in shape) [for (final p in l) ...[_r1(p.x), _r1(p.y)]]],
        if (hasStrip) 'strip': [for (final l in strip) [for (final p in l) ...[_r1(p.x), _r1(p.y)]]],
        if (hasStrip) 'stripGapMm': stripGapMm,
        if (hasStrip) 'stripEdgeMm': stripEdgeMm,
      };

  factory PlanGroup.fromJson(Map<String, dynamic> j) => PlanGroup(
        name: '${j['name'] ?? ''}',
        componentId: '${j['component'] ?? ''}',
        mode: GroupMode.byId('${j['mode'] ?? ''}'),
        lengthM: _d(j['lengthM']),
        areaM2: _d(j['areaM2']),
        spacingCm: _d(j['spacingCm'], 10),
        units: _d(j['units']).round(),
        copies: _d(j['copies'], 1).round().clamp(1, 999),
        onRelay: j['onRelay'] != false,
        notes: '${j['notes'] ?? ''}',
        shape: _shape(j['shape']),
        strip: _shape(j['strip']),
        stripGapMm: _d(j['stripGapMm'], 15),
        stripEdgeMm: _d(j['stripEdgeMm'], 0),
      );
}

double _r1(double v) => (v * 10).roundToDouble() / 10;

List<List<math.Point<double>>> _shape(Object? v) {
  if (v is! List) return const [];
  final out = <List<math.Point<double>>>[];
  for (final l in v) {
    if (l is! List) continue;
    final pts = <math.Point<double>>[];
    for (var i = 0; i + 1 < l.length; i += 2) {
      final x = l[i], y = l[i + 1];
      if (x is num && y is num && x.isFinite && y.isFinite) pts.add(math.Point(x.toDouble(), y.toDouble()));
    }
    if (pts.length >= 2) out.add(pts);
  }
  return out;
}

/// A manual line: any library item (material, service, extra part).
class PlanExtra {
  final String componentId;
  final double qty;
  final String notes;
  const PlanExtra(this.componentId, this.qty, {this.notes = ''});

  Map<String, dynamic> toJson() => {'component': componentId, 'qty': qty, if (notes.isNotEmpty) 'notes': notes};
  factory PlanExtra.fromJson(Map<String, dynamic> j) =>
      PlanExtra('${j['component'] ?? ''}', _d(j['qty'], 1), notes: '${j['notes'] ?? ''}');
}

/// Numbers that drive the calculation and the price. All editable.
class PlanSettings {
  /// Controller: '' = the planner picks the cheapest that fits.
  final String controllerId;

  /// Use at most this share of a power supply (0.8 = 20 % spare).
  final double psuLoad;

  /// Brightness limit set in WLED (1 = full). Lower = smaller supplies.
  final double brightness;

  /// Average distance from the supply to each power feed, metres.
  final double feedCableM;

  /// Data cable from the controller to the first LED of each output.
  final double dataCableM;

  /// Cable between two groups (letter to letter), metres.
  final double jumpCableM;

  /// Allowed voltage drop on power cables (0.03 = 3 %).
  final double maxDrop;

  final bool needMic;
  final bool needClock;
  final int extraRelays;
  final bool enclosure;

  /// Use one JST connector pair between groups (letters can be taken apart).
  final bool connectors;

  // ---- money ----
  final String currency;
  final double usdRate;

  /// Margin on parts (0.4 = +40 %).
  final double margin;

  /// Charge whole rolls / packs (true) or only what the sign uses.
  final bool chargeFullPacks;
  final double hourRate;
  final double hoursSetup;
  final double hoursPerMetre;
  final double hoursPerGroup;
  final double hoursInstall;
  final double designFee;

  /// Sales tax (IVA Chile 19 %).
  final double tax;
  final bool showDetail;
  final int validityDays;

  // ---- energy ----
  final double hoursPerDay;

  /// Average share of the max power while shows run (effects are not
  /// all white).
  final double avgLoad;

  /// Electricity price per kWh with IVA (Chile 2026: about 236–257 CLP on BT1).
  final double kwhPrice;

  const PlanSettings({
    this.controllerId = '',
    this.psuLoad = 0.8,
    this.brightness = 1,
    this.feedCableM = 2,
    this.dataCableM = 1.5,
    this.jumpCableM = 0.3,
    this.maxDrop = 0.03,
    this.needMic = true,
    this.needClock = true,
    this.extraRelays = 0,
    this.enclosure = true,
    this.connectors = true,
    this.currency = 'CLP',
    this.usdRate = 950,
    this.margin = 0.4,
    this.chargeFullPacks = true,
    this.hourRate = 12000,
    this.hoursSetup = 1,
    this.hoursPerMetre = 0.3,
    this.hoursPerGroup = 0.25,
    this.hoursInstall = 2,
    this.designFee = 0,
    this.tax = 0.19,
    this.showDetail = false,
    this.validityDays = 15,
    this.hoursPerDay = 12,
    this.avgLoad = 0.35,
    this.kwhPrice = 250,
  });

  Map<String, dynamic> toJson() => {
        'controllerId': controllerId,
        'psuLoad': psuLoad,
        'brightness': brightness,
        'feedCableM': feedCableM,
        'dataCableM': dataCableM,
        'jumpCableM': jumpCableM,
        'maxDrop': maxDrop,
        'needMic': needMic,
        'needClock': needClock,
        'extraRelays': extraRelays,
        'enclosure': enclosure,
        'connectors': connectors,
        'currency': currency,
        'usdRate': usdRate,
        'margin': margin,
        'chargeFullPacks': chargeFullPacks,
        'hourRate': hourRate,
        'hoursSetup': hoursSetup,
        'hoursPerMetre': hoursPerMetre,
        'hoursPerGroup': hoursPerGroup,
        'hoursInstall': hoursInstall,
        'designFee': designFee,
        'tax': tax,
        'showDetail': showDetail,
        'validityDays': validityDays,
        'hoursPerDay': hoursPerDay,
        'avgLoad': avgLoad,
        'kwhPrice': kwhPrice,
      };

  factory PlanSettings.fromJson(Map<String, dynamic> j) {
    const d = PlanSettings();
    double n(String k, double f) => _d(j[k], f);
    bool b(String k, bool f) => j[k] is bool ? j[k] as bool : f;
    return PlanSettings(
      controllerId: '${j['controllerId'] ?? ''}',
      psuLoad: n('psuLoad', d.psuLoad).clamp(0.3, 1.0),
      brightness: n('brightness', d.brightness).clamp(0.1, 1.0),
      feedCableM: n('feedCableM', d.feedCableM),
      dataCableM: n('dataCableM', d.dataCableM),
      jumpCableM: n('jumpCableM', d.jumpCableM),
      maxDrop: n('maxDrop', d.maxDrop).clamp(0.005, 0.2),
      needMic: b('needMic', d.needMic),
      needClock: b('needClock', d.needClock),
      extraRelays: n('extraRelays', 0).round(),
      enclosure: b('enclosure', d.enclosure),
      connectors: b('connectors', d.connectors),
      currency: '${j['currency'] ?? d.currency}',
      usdRate: n('usdRate', d.usdRate),
      margin: n('margin', d.margin),
      chargeFullPacks: b('chargeFullPacks', d.chargeFullPacks),
      hourRate: n('hourRate', d.hourRate),
      hoursSetup: n('hoursSetup', d.hoursSetup),
      hoursPerMetre: n('hoursPerMetre', d.hoursPerMetre),
      hoursPerGroup: n('hoursPerGroup', d.hoursPerGroup),
      hoursInstall: n('hoursInstall', d.hoursInstall),
      designFee: n('designFee', d.designFee),
      tax: n('tax', d.tax),
      showDetail: b('showDetail', d.showDetail),
      validityDays: n('validityDays', d.validityDays.toDouble()).round(),
      hoursPerDay: n('hoursPerDay', d.hoursPerDay),
      avgLoad: n('avgLoad', d.avgLoad),
      kwhPrice: n('kwhPrice', d.kwhPrice),
    );
  }

  /// Copy with some values changed (from the settings form, as a map of
  /// the same keys as [toJson]).
  PlanSettings merged(Map<String, dynamic> changes) => PlanSettings.fromJson({...toJson(), ...changes});
}

class SignPlan {
  final String title;
  final String client;
  final String clientContact;
  final String location;

  /// Sign size, only for the documents.
  final double widthCm;
  final double heightCm;
  final String notes;
  final List<PlanGroup> groups;
  final List<PlanExtra> extras;
  final PlanSettings settings;

  /// Quote number shown on the PDF.
  final String quoteNumber;

  /// Where the sign sits on the photo of the facade (night preview).
  final FacadeView facade;

  const SignPlan({
    this.title = '',
    this.client = '',
    this.clientContact = '',
    this.location = '',
    this.widthCm = 0,
    this.heightCm = 0,
    this.notes = '',
    this.groups = const [],
    this.extras = const [],
    this.settings = const PlanSettings(),
    this.quoteNumber = '',
    this.facade = const FacadeView(),
  });

  SignPlan copyWith({
    String? title,
    String? client,
    String? clientContact,
    String? location,
    double? widthCm,
    double? heightCm,
    String? notes,
    List<PlanGroup>? groups,
    List<PlanExtra>? extras,
    PlanSettings? settings,
    String? quoteNumber,
    FacadeView? facade,
  }) =>
      SignPlan(
        title: title ?? this.title,
        client: client ?? this.client,
        clientContact: clientContact ?? this.clientContact,
        location: location ?? this.location,
        widthCm: widthCm ?? this.widthCm,
        heightCm: heightCm ?? this.heightCm,
        notes: notes ?? this.notes,
        groups: groups ?? this.groups,
        extras: extras ?? this.extras,
        settings: settings ?? this.settings,
        quoteNumber: quoteNumber ?? this.quoteNumber,
        facade: facade ?? this.facade,
      );

  Map<String, dynamic> toJson() => {
        'type': 'pixelfox-plan',
        'version': 1,
        'title': title,
        'client': client,
        'clientContact': clientContact,
        'location': location,
        'widthCm': widthCm,
        'heightCm': heightCm,
        'notes': notes,
        'quoteNumber': quoteNumber,
        'groups': [for (final g in groups) g.toJson()],
        'extras': [for (final e in extras) e.toJson()],
        'settings': settings.toJson(),
        if (facade.photoPath.isNotEmpty) 'facade': facade.toJson(),
      };

  String toJsonText() => const JsonEncoder.withIndent(' ').convert(toJson());

  factory SignPlan.fromJson(Map<String, dynamic> j) => SignPlan(
        title: '${j['title'] ?? ''}',
        client: '${j['client'] ?? ''}',
        clientContact: '${j['clientContact'] ?? ''}',
        location: '${j['location'] ?? ''}',
        widthCm: _d(j['widthCm']),
        heightCm: _d(j['heightCm']),
        notes: '${j['notes'] ?? ''}',
        quoteNumber: '${j['quoteNumber'] ?? ''}',
        groups: [for (final g in (j['groups'] as List? ?? const [])) PlanGroup.fromJson((g as Map).cast())],
        extras: [for (final e in (j['extras'] as List? ?? const [])) PlanExtra.fromJson((e as Map).cast())],
        settings: PlanSettings.fromJson(((j['settings'] as Map?) ?? const {}).cast()),
        facade: FacadeView.fromJson(((j['facade'] as Map?) ?? const {}).cast()),
      );

  factory SignPlan.fromJsonText(String text) => SignPlan.fromJson((jsonDecode(text) as Map).cast());

  /// The test sign: fox logo + "PIXEL FOX" on WS2812B 30 LED/m (116 + 74
  /// LEDs on one ESP32, like Mamfred's real sign).
  static SignPlan example() => const SignPlan(
        title: 'Letrero PIXEL FOX',
        client: 'Cliente de ejemplo',
        location: 'Vitrina',
        widthCm: 120,
        heightCm: 60,
        groups: [
          PlanGroup(name: 'Logo zorro', componentId: 'led-ws2812b-5v-30', lengthM: 3.87),
          PlanGroup(name: 'P', componentId: 'led-ws2812b-5v-30', lengthM: 0.37),
          PlanGroup(name: 'I', componentId: 'led-ws2812b-5v-30', lengthM: 0.2),
          PlanGroup(name: 'X', componentId: 'led-ws2812b-5v-30', lengthM: 0.3),
          PlanGroup(name: 'E', componentId: 'led-ws2812b-5v-30', lengthM: 0.3),
          PlanGroup(name: 'L', componentId: 'led-ws2812b-5v-30', lengthM: 0.2),
          PlanGroup(name: 'F', componentId: 'led-ws2812b-5v-30', lengthM: 0.27),
          PlanGroup(name: 'O', componentId: 'led-ws2812b-5v-30', lengthM: 0.37),
          PlanGroup(name: 'X', componentId: 'led-ws2812b-5v-30', lengthM: 0.47),
        ],
        extras: [
          PlanExtra('mat-pvc-10mm', 0.72),
          PlanExtra('mat-backlit-film', 0.4),
        ],
      );
}

/// The sign on a photo of the facade: centre and width as shares of the
/// photo, and how dark the night is (0 = day photo, 1 = black).
class FacadeView {
  final String photoPath;
  final double centerX;
  final double centerY;
  final double width;
  final double night;
  const FacadeView({this.photoPath = '', this.centerX = 0.5, this.centerY = 0.4, this.width = 0.5, this.night = 0.75});

  FacadeView copyWith({String? photoPath, double? centerX, double? centerY, double? width, double? night}) =>
      FacadeView(
        photoPath: photoPath ?? this.photoPath,
        centerX: centerX ?? this.centerX,
        centerY: centerY ?? this.centerY,
        width: width ?? this.width,
        night: night ?? this.night,
      );

  Map<String, dynamic> toJson() =>
      {'photo': photoPath, 'centerX': centerX, 'centerY': centerY, 'width': width, 'night': night};

  factory FacadeView.fromJson(Map<String, dynamic> j) => FacadeView(
        photoPath: '${j['photo'] ?? ''}',
        centerX: _d(j['centerX'], 0.5).clamp(-1.0, 2.0),
        centerY: _d(j['centerY'], 0.4).clamp(-1.0, 2.0),
        width: _d(j['width'], 0.5).clamp(0.02, 5.0),
        night: _d(j['night'], 0.75).clamp(0.0, 1.0),
      );
}

/// The installer's company, for the PDF header (`Empresa.json`).
class CompanyProfile {
  final String name;
  final String taxId;
  final String phone;
  final String email;
  final String address;
  final String web;

  /// PNG or JPEG bytes of the logo, base64 (empty = no logo).
  final String logoBase64;

  /// Conditions printed at the end of the quote.
  final String terms;

  const CompanyProfile({
    this.name = '',
    this.taxId = '',
    this.phone = '',
    this.email = '',
    this.address = '',
    this.web = '',
    this.logoBase64 = '',
    this.terms = 'Precios en pesos chilenos. 50 % de anticipo para iniciar la fabricación y 50 % contra entrega. '
        'Garantía de 6 meses en electrónica e iluminación.',
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'taxId': taxId,
        'phone': phone,
        'email': email,
        'address': address,
        'web': web,
        'logo': logoBase64,
        'terms': terms,
      };

  factory CompanyProfile.fromJson(Map<String, dynamic> j) => CompanyProfile(
        name: '${j['name'] ?? ''}',
        taxId: '${j['taxId'] ?? ''}',
        phone: '${j['phone'] ?? ''}',
        email: '${j['email'] ?? ''}',
        address: '${j['address'] ?? ''}',
        web: '${j['web'] ?? ''}',
        logoBase64: '${j['logo'] ?? ''}',
        terms: '${j['terms'] ?? const CompanyProfile().terms}',
      );

  CompanyProfile copyWith({
    String? name,
    String? taxId,
    String? phone,
    String? email,
    String? address,
    String? web,
    String? logoBase64,
    String? terms,
  }) =>
      CompanyProfile(
        name: name ?? this.name,
        taxId: taxId ?? this.taxId,
        phone: phone ?? this.phone,
        email: email ?? this.email,
        address: address ?? this.address,
        web: web ?? this.web,
        logoBase64: logoBase64 ?? this.logoBase64,
        terms: terms ?? this.terms,
      );
}

double _d(Object? v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '.')) ?? fallback;
  return fallback;
}
