import 'dart:math' as math;

import 'plan.dart';

/// A ready sign to start from: the usual kinds of signs a sign maker
/// builds. The user picks one under "Nuevo" and changes sizes, LEDs and
/// prices. Templates only use ids from `defaultComponents`.
class PlanTemplate {
  final String id;
  final String es;
  final String en;
  final String descEs;
  final String descEn;
  final SignPlan Function(bool spanish) _build;
  const PlanTemplate(this.id, this.es, this.en, this.descEs, this.descEn, this._build);

  String label(bool spanish) => spanish ? es : en;
  String description(bool spanish) => spanish ? descEs : descEn;

  /// The plan with names in the user's language.
  SignPlan plan({bool es = true}) => _build(es);

  /// The plan with the user's current settings (prices, margin, IVA).
  SignPlan start(PlanSettings settings, {bool es = true}) => plan(es: es).copyWith(settings: settings);
}

/// Spanish or English text.
String _t(bool es, String spanish, String english) => es ? spanish : english;

typedef _Line = List<math.Point<double>>;

/// Closed rectangle in millimetres (y down).
_Line _rect(double x, double y, double w, double h) => [
      math.Point(x, y),
      math.Point(x + w, y),
      math.Point(x + w, y + h),
      math.Point(x, y + h),
      math.Point(x, y),
    ];

/// Closed circle in millimetres.
_Line _circle(double cx, double cy, double r, {int steps = 48}) => [
      for (var i = 0; i <= steps; i++)
        math.Point(cx + r * math.cos(2 * math.pi * i / steps), cy + r * math.sin(2 * math.pi * i / steps)),
    ];

/// Closed star in millimetres (points up).
_Line _star(double cx, double cy, double rOut, double rIn, {int points = 5}) => [
      for (var i = 0; i <= points * 2; i++)
        math.Point(
          cx + (i.isEven ? rOut : rIn) * math.sin(math.pi * i / points),
          cy - (i.isEven ? rOut : rIn) * math.cos(math.pi * i / points),
        ),
    ];

/// Length of lines in metres (lines are in millimetres).
double _lengthM(List<_Line> lines) {
  var mm = 0.0;
  for (final l in lines) {
    for (var i = 1; i < l.length; i++) {
      mm += l[i].distanceTo(l[i - 1]);
    }
  }
  return (mm / 10).round() / 100;
}

/// One group with a drawing: length comes from the drawing.
PlanGroup _drawn(String name, String component, List<_Line> shape, {bool onRelay = false}) =>
    PlanGroup(name: name, componentId: component, lengthM: _lengthM(shape), shape: shape, onRelay: onRelay);

/// Channel letters: each letter its own group, so the show can light
/// them one by one. No drawing: the user types lengths or imports SVG.
SignPlan _letters(bool es) => SignPlan(
      title: _t(es, 'Letras 3D iluminadas', 'Lit 3D letters'),
      widthCm: 200,
      heightCm: 40,
      groups: [
        for (var i = 1; i <= 5; i++)
          PlanGroup(name: '${_t(es, 'Letra', 'Letter')} $i', componentId: 'led-ws2812b-5v-60-ip65', lengthM: 0.9),
      ],
      extras: [
        PlanExtra('mat-pvc-10mm', 0.5, notes: _t(es, 'Cuerpo de las letras', 'Letter bodies')),
        PlanExtra('mat-acrylic-opal-3mm', 0.4, notes: _t(es, 'Cara frontal', 'Front face')),
        const PlanExtra('srv-design', 2),
        const PlanExtra('srv-install', 3),
      ],
    );

/// Light box 100 x 60 cm: 10 x 6 modules of 12 V, one every 10 cm.
SignPlan _lightBox(bool es) => SignPlan(
      title: _t(es, 'Caja de luz 100 x 60', 'Light box 100 x 60'),
      widthCm: 100,
      heightCm: 60,
      groups: [
        PlanGroup(
          name: _t(es, 'Fondo', 'Background'),
          componentId: 'mod-ws2811-12v-3led',
          mode: GroupMode.units,
          units: 60,
          spacingCm: 10,
          shape: [_rect(0, 0, 1000, 600)],
        ),
      ],
      extras: [
        PlanExtra('mat-acm-3mm', 0.7, notes: _t(es, 'Caja y fondo', 'Box and back')),
        PlanExtra('mat-backlit-film', 0.6, notes: _t(es, 'Cara impresa', 'Printed face')),
        const PlanExtra('srv-design', 2),
        const PlanExtra('srv-install', 2),
      ],
    );

/// Neon logo: addressable neon on the circle, a single-colour neon star
/// switched by a relay from the show.
SignPlan _neonLogo(bool es) {
  final ring = [_circle(300, 300, 280)];
  final star = [_star(300, 300, 190, 80)];
  return SignPlan(
    title: _t(es, 'Logo de neón', 'Neon logo'),
    widthCm: 60,
    heightCm: 60,
    groups: [
      _drawn(_t(es, 'Círculo', 'Circle'), 'neon-ws2811-12v', ring),
      _drawn(_t(es, 'Estrella', 'Star'), 'neon-mono-12v', star, onRelay: true),
    ],
    extras: [
      PlanExtra('mat-pvc-5mm', 0.4, notes: _t(es, 'Placa de fondo', 'Back panel')),
      const PlanExtra('srv-design', 2),
      const PlanExtra('srv-install', 1),
    ],
  );
}

/// Pixel screen: 12 mm pixels every 5 cm on a 100 x 50 cm board.
SignPlan _pixelScreen(bool es) => SignPlan(
      title: _t(es, 'Pantalla de píxeles 12 mm', '12 mm pixel screen'),
      widthCm: 100,
      heightCm: 50,
      groups: [
        PlanGroup(
          name: _t(es, 'Píxeles', 'Pixels'),
          componentId: 'mod-12mm-5v',
          mode: GroupMode.units,
          units: 200,
          spacingCm: 5,
          shape: [_rect(0, 0, 1000, 500)],
        ),
      ],
      extras: [
        PlanExtra('mat-pvc-5mm', 0.5, notes: _t(es, 'Placa perforada', 'Drilled board')),
        const PlanExtra('srv-design', 2),
        const PlanExtra('srv-install', 2),
      ],
    );

/// Outline of a shop front, 4 x 2.5 m, 12 V strip in an aluminium profile.
SignPlan _facadeOutline(bool es) {
  final frame = [_rect(0, 0, 4000, 2500)];
  return SignPlan(
    title: _t(es, 'Contorno de fachada', 'Shop front outline'),
    widthCm: 400,
    heightCm: 250,
    groups: [_drawn(_t(es, 'Contorno', 'Outline'), 'led-ws2811-12v-60', frame)],
    extras: [
      PlanExtra('mat-alu-profile', _lengthM(frame), notes: _t(es, 'Protege la cinta en exterior', 'Protects the strip outdoors')),
      const PlanExtra('srv-install', 4),
      const PlanExtra('srv-transport', 1),
    ],
  );
}

/// Second-generation LED neon (flex neon with a pixel chip) bent over a
/// clear acrylic back: a logo line and a word line, each its own group.
SignPlan _ledNeon(bool es) => SignPlan(
      title: _t(es, 'Neón LED 2ª generación', '2nd generation LED neon'),
      widthCm: 100,
      heightCm: 50,
      groups: [
        PlanGroup(name: _t(es, 'Logo', 'Logo'), componentId: 'neon-ws2811-12v', lengthM: 2),
        PlanGroup(name: _t(es, 'Texto', 'Text'), componentId: 'neon-ws2811-12v', lengthM: 3),
      ],
      extras: [
        PlanExtra('mat-acrylic-clear-5mm', 0.5, notes: _t(es, 'Base transparente', 'Clear back')),
        const PlanExtra('srv-design', 2),
        const PlanExtra('srv-install', 1),
      ],
    );

/// Acrylic volumetric letters: acrylic sides and face, strip inside, each
/// letter its own group.
SignPlan _acrylicLetters(bool es) => SignPlan(
      title: _t(es, 'Letras volumétricas en acrílico', 'Acrylic volumetric letters'),
      widthCm: 150,
      heightCm: 30,
      groups: [
        for (var i = 1; i <= 5; i++)
          PlanGroup(name: '${_t(es, 'Letra', 'Letter')} $i', componentId: 'led-ws2812b-5v-60', lengthM: 0.7),
      ],
      extras: [
        PlanExtra('mat-acrylic-color-3mm', 0.3, notes: _t(es, 'Cantos de las letras', 'Letter sides')),
        PlanExtra('mat-acrylic-opal-3mm', 0.3, notes: _t(es, 'Cara frontal', 'Front face')),
        PlanExtra('mat-pvc-5mm', 0.3, notes: _t(es, 'Fondo de las letras', 'Letter backs')),
        const PlanExtra('srv-design', 2),
        const PlanExtra('srv-install', 2),
      ],
    );

/// Medium pixel sign about 2 x 1 m, like the Pixel Fox: composite
/// aluminium base, PVC volume, 5 mm PVC face with UV print, pixel strip
/// along the logo and the text, ESP32.
SignPlan _pixelSign(bool es) {
  const w = 2000.0, h = 1000.0, depthM = 0.1;
  const perimeterM = 2 * (w + h) / 1000;
  const areaM2 = w * h / 1e6;
  return SignPlan(
    title: _t(es, 'Rótulo pixel 2 x 1 m (ACM + PVC)', 'Pixel sign 2 x 1 m (ACM + PVC)'),
    widthCm: 200,
    heightCm: 100,
    groups: [
      // Strip in columns every 3 cm inside each cut-out (lit area, not the
      // whole face): Mamfred's way of building it.
      PlanGroup(
          name: _t(es, 'Logo', 'Logo'),
          componentId: 'led-ws2812b-5v-30',
          mode: GroupMode.fill,
          areaM2: 0.3,
          spacingCm: 3,
          notes: _t(es, 'Área de los recortes, columnas cada 3 cm', 'Cut-out area, columns every 3 cm')),
      PlanGroup(
          name: _t(es, 'Texto', 'Text'),
          componentId: 'led-ws2812b-5v-30',
          mode: GroupMode.fill,
          areaM2: 0.15,
          spacingCm: 3,
          notes: _t(es, 'Área de las letras, columnas cada 3 cm', 'Letter area, columns every 3 cm')),
    ],
    extras: [
      PlanExtra('mat-acm-3mm', areaM2, notes: _t(es, 'Base', 'Base')),
      PlanExtra('mat-pvc-10mm', perimeterM * depthM, notes: _t(es, 'Volumen (cantos de 10 cm)', 'Depth (10 cm sides)')),
      PlanExtra('mat-pvc-5mm', areaM2, notes: _t(es, 'Tapa', 'Face')),
      PlanExtra('srv-uv-print', areaM2, notes: _t(es, 'Gráfica en la tapa', 'Face graphics')),
      const PlanExtra('srv-design', 3),
      const PlanExtra('srv-install', 3),
    ],
  );
}

/// All templates, in the order shown under "Nuevo".
final List<PlanTemplate> planTemplates = [
  PlanTemplate('pixelsign', 'Rótulo pixel 2 x 1 m', 'Pixel sign 2 x 1 m',
      'Base ACM, volumen y tapa de PVC con impresión UV, cinta pixel y ESP32 (como el Pixel Fox).',
      'ACM base, PVC depth and face with UV print, pixel strip and ESP32 (like the Pixel Fox).', _pixelSign),
  PlanTemplate('ledneon', 'Neón LED 2ª generación', '2nd gen LED neon',
      'Neón flexible por píxel sobre acrílico transparente.', 'Pixel flex neon on clear acrylic.', _ledNeon),
  PlanTemplate('acrylic', 'Letras volumétricas en acrílico', 'Acrylic volumetric letters',
      'Cantos y cara de acrílico, cinta por dentro, cada letra un grupo.',
      'Acrylic sides and face, strip inside, each letter a group.', _acrylicLetters),
  PlanTemplate('letters', 'Letras 3D iluminadas', 'Lit 3D letters',
      'Cada letra es un grupo con cinta por dentro.', 'Each letter is a group with strip inside.', _letters),
  PlanTemplate('lightbox', 'Caja de luz', 'Light box', 'Módulos 12 V cada 10 cm detrás de una cara impresa.',
      '12 V modules every 10 cm behind a printed face.', _lightBox),
  PlanTemplate('neon', 'Logo de neón', 'Neon logo', 'Neón por píxel y un neón de un color con relé.',
      'Pixel neon plus a single-colour neon on a relay.', _neonLogo),
  PlanTemplate('pixels', 'Pantalla de píxeles 12 mm', '12 mm pixel screen',
      'Píxeles de 12 mm en una placa perforada.', '12 mm pixels in a drilled board.', _pixelScreen),
  PlanTemplate('facade', 'Contorno de fachada', 'Shop front outline', 'Cinta 12 V en perfil de aluminio.',
      '12 V strip in an aluminium profile.', _facadeOutline),
];
