import 'studio.dart';

/// Ready-made designer effects for the Studio library (folders "Colores"
/// and "Efectos"). All made with the Pixel Fox designer, so they are our
/// own, take 48 bytes each on the board and work on any sign.
class DesignPreset {
  final String id;
  final String es;
  final String en;

  /// 'colores' or 'efectos' (built in) or 'mis' (saved by the user).
  final String folder;
  final DesignParams params;
  final ClipDirection direction;
  final ClipMotion motion;
  final int rate;
  final int angle;
  final int size;
  final int speed;
  final bool mirror;
  final ClipTransition transIn;
  final ClipTransition transOut;
  final int fadeInMs;
  final int fadeOutMs;

  const DesignPreset._(this.id, this.es, this.en, this.folder, this.params,
      {this.direction = ClipDirection.auto,
      this.motion = ClipMotion.none,
      this.rate = 10,
      this.angle = 128,
      this.size = 128,
      this.speed = 128,
      this.mirror = false,
      this.transIn = ClipTransition.fade,
      this.transOut = ClipTransition.fade,
      this.fadeInMs = 500,
      this.fadeOutMs = 500});

  String name(bool spanish) => spanish ? es : en;

  /// Puts this preset's settings on a clip (kind design).
  void applyTo(StudioClip c) {
    c.kind = ClipKind.design;
    c.design = params.copy();
    c.name = id;
    c.direction = direction;
    c.motion = motion;
    c.rate = rate;
    c.amount = angle;
    c.size = size;
    c.speed = speed;
    c.mirror = mirror;
    c.transIn = transIn;
    c.transOut = transOut;
    c.fadeInMs = fadeInMs;
    c.fadeOutMs = fadeOutMs;
  }

  /// A preset from a clip (for "Save as my effect").
  factory DesignPreset.fromClip(StudioClip c, String id, String name) => DesignPreset._(
        id,
        name,
        name,
        'mis',
        (c.design ?? DesignParams()).copy(),
        direction: c.direction,
        motion: c.motion,
        rate: c.rate,
        angle: c.amount,
        size: c.size,
        speed: c.speed,
        mirror: c.mirror,
        transIn: c.transIn,
        transOut: c.transOut,
        fadeInMs: c.fadeInMs,
        fadeOutMs: c.fadeOutMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': es,
        'design': params.toJson(),
        'dir': direction.name,
        'motion': motion.name,
        'rate': rate,
        'angle': angle,
        'size': size,
        'speed': speed,
        'mirror': mirror,
        'transIn': transIn.name,
        'transOut': transOut.name,
        'fadeIn': fadeInMs,
        'fadeOut': fadeOutMs,
      };

  factory DesignPreset.fromJson(Map<String, dynamic> j) {
    int i(String k, int d) => (j[k] as num?)?.toInt() ?? d;
    T pick<T extends Enum>(List<T> v, String k, T d) => v.firstWhere((e) => e.name == j[k], orElse: () => d);
    final name = '${j['name'] ?? 'Efecto'}';
    return DesignPreset._(
      '${j['id'] ?? name}',
      name,
      name,
      'mis',
      DesignParams.fromJson((j['design'] as Map? ?? const {}).cast<String, dynamic>()),
      direction: pick(ClipDirection.values, 'dir', ClipDirection.auto),
      motion: pick(ClipMotion.values, 'motion', ClipMotion.none),
      rate: i('rate', 10).clamp(1, 255),
      angle: i('angle', 128).clamp(0, 255),
      size: i('size', 128).clamp(0, 255),
      speed: i('speed', 128).clamp(0, 255),
      mirror: j['mirror'] == true,
      transIn: pick(ClipTransition.values, 'transIn', ClipTransition.fade),
      transOut: pick(ClipTransition.values, 'transOut', ClipTransition.fade),
      fadeInMs: i('fadeIn', 500),
      fadeOutMs: i('fadeOut', 500),
    );
  }
}

// Short names for the table below.
const _x = ClipDirection.x, _y = ClipDirection.y, _seq = ClipDirection.sequential;
const _circ = ClipDirection.circular, _ang = ClipDirection.angular;
const _saw = ClipMotion.sawtooth, _tri = ClipMotion.triangle, _sine = ClipMotion.sine, _wig = ClipMotion.wiggle;
const _wipe = ClipTransition.wipe, _centre = ClipTransition.centre, _dis = ClipTransition.dissolve;

DesignPreset _p(String id, String es, String en, String folder, List<int> colors,
        {DesignColorMode mode = DesignColorMode.location,
        bool hard = false,
        int cs = 0,
        DesignWave wave = DesignWave.solid,
        int rep = 10,
        int w = 128,
        int sp = 0,
        int rnd = 0,
        int br = 0,
        int brr = 10,
        int? bg,
        int fl = 128,
        ClipDirection dir = ClipDirection.auto,
        ClipMotion mot = ClipMotion.none,
        int rate = 10,
        int ang = 128,
        int size = 128,
        int speed = 128,
        bool mirror = false,
        ClipTransition tin = ClipTransition.fade,
        ClipTransition tout = ClipTransition.fade,
        int fin = 500,
        int fout = 500}) =>
    DesignPreset._(
      id,
      es,
      en,
      folder,
      DesignParams(
        colors: colors,
        colorMode: mode,
        hard: hard,
        colorSpeed: cs,
        wave: wave,
        repeat: rep,
        width: w,
        spacing: sp,
        random: rnd,
        breathe: br,
        breatheRate: brr,
        background: bg,
        flash: fl,
      ),
      direction: dir,
      motion: mot,
      rate: rate,
      angle: ang,
      size: size,
      speed: speed,
      mirror: mirror,
      transIn: tin,
      transOut: tout,
      fadeInMs: fin,
      fadeOutMs: fout,
    );

// Colours.
const _red = 0xFFFF0000, _orange = 0xFFFF5A00, _amber = 0xFFFFA000, _yellow = 0xFFFFE000;
const _lime = 0xFF80FF00, _green = 0xFF00FF20, _cyan = 0xFF00E5FF, _sky = 0xFF0090FF;
const _blue = 0xFF0020FF, _royal = 0xFF2040FF, _violet = 0xFF8000FF, _magenta = 0xFFFF00C0;
const _pink = 0xFFFF3080, _white = 0xFFFFFFFF, _warm = 0xFFFFC27A, _black = 0xFF000000;
const _gold = 0xFFFFB020, _purple = 0xFFB000FF, _teal = 0xFF00FFA0, _peach = 0xFFFFB080;
const _grey = 0xFF606060, _deepRed = 0xFF600000, _navy = 0xFF000840;

const _rainbow = [_red, _orange, _yellow, _green, _cyan, _blue, _violet];
const _chile = [_red, _white, _blue];

/// The built-in designs: 25 colours, 83 effects and 16 occasions.
final List<DesignPreset> designPresets = [
  // ---------------------------------------------------------- Colores
  _p('c-rojo', 'Rojo', 'Red', 'colores', [_red]),
  _p('c-naranja', 'Naranja', 'Orange', 'colores', [_orange]),
  _p('c-ambar', 'Ámbar', 'Amber', 'colores', [_amber]),
  _p('c-amarillo', 'Amarillo', 'Yellow', 'colores', [_yellow]),
  _p('c-lima', 'Lima', 'Lime', 'colores', [_lime]),
  _p('c-verde', 'Verde', 'Green', 'colores', [_green]),
  _p('c-turquesa', 'Turquesa', 'Turquoise', 'colores', [_cyan]),
  _p('c-celeste', 'Celeste', 'Sky blue', 'colores', [_sky]),
  _p('c-azul-rey', 'Azul rey', 'Royal blue', 'colores', [_royal]),
  _p('c-azul', 'Azul', 'Blue', 'colores', [_blue]),
  _p('c-violeta', 'Violeta', 'Violet', 'colores', [_violet]),
  _p('c-magenta', 'Magenta', 'Magenta', 'colores', [_magenta]),
  _p('c-rosado', 'Rosado', 'Pink', 'colores', [_pink]),
  _p('c-blanco-calido', 'Blanco cálido', 'Warm white', 'colores', [_warm]),
  _p('c-blanco', 'Blanco', 'White', 'colores', [_white]),
  // Black = LEDs off: covers the tracks below for that time (Mamfred 30.12).
  _p('c-negro', 'Negro', 'Black', 'colores', [_black]),
  _p('c-rojo-azul', 'Rojo | azul', 'Red | blue', 'colores', [_red, _blue], hard: true, dir: _x),
  _p('c-rojo-azul-45', 'Rojo y azul 45°', 'Red and blue 45°', 'colores', [_red, _blue],
      wave: DesignWave.solid, mode: DesignColorMode.location, hard: true, size: 64, dir: _x, ang: 160),
  _p('c-rojo-azul-tri', 'Rojo y azul triángulo', 'Red and blue triangle', 'colores', [_red, _blue],
      hard: true, dir: _ang),
  _p('c-rojo-blanco-centro', 'Rojo y blanco al centro', 'Red and white centre', 'colores', [_white, _red],
      hard: true, dir: _circ),
  _p('c-arcoiris', 'Arcoíris', 'Rainbow', 'colores', _rainbow, dir: _x),
  _p('c-atardecer', 'Atardecer', 'Sunset', 'colores', [_violet, _pink, _orange, _yellow], dir: _y),
  _p('c-oceano', 'Océano', 'Ocean', 'colores', [_navy, _blue, _cyan, _white], dir: _y),
  _p('c-fuego', 'Degradado fuego', 'Fire gradient', 'colores', [_yellow, _orange, _red, _deepRed], dir: _y),
  _p('c-chile', 'Bandera de Chile', 'Chile flag', 'colores', _chile, hard: true, dir: _y),

  // ---------------------------------------------------------- Efectos
  // Diagonal stripes moving.
  _p('e-plata-diagonal', 'Plata diagonal', 'Silver diagonal', 'efectos', [_white, _grey],
      wave: DesignWave.sine, rep: 24, rnd: 30, dir: _x, ang: 160, mot: _saw, rate: 2),
  _p('e-oro-diagonal', 'Oro diagonal', 'Gold diagonal', 'efectos', [_gold, _amber],
      wave: DesignWave.sine, rep: 18, dir: _x, ang: 160, mot: _saw, rate: 2),
  _p('e-azul-diagonal', 'Rayas azules', 'Blue stripes', 'efectos', [_sky, _blue],
      wave: DesignWave.sine, rep: 24, w: 60, dir: _x, ang: 150, mot: _saw, rate: 2),
  _p('e-violeta-blanco', 'Violeta y blanco', 'Violet and white', 'efectos', [_violet, _white],
      mode: DesignColorMode.wave, wave: DesignWave.sine, rep: 18, dir: _x, ang: 150, mot: _saw, rate: 2),
  _p('e-violeta-lanza', 'Lanza violeta', 'Violet spear', 'efectos', [_purple, _white],
      mode: DesignColorMode.wave, wave: DesignWave.saw, rep: 10, dir: _x, ang: 150, mot: _saw, rate: 3),
  _p('e-lima-rayas', 'Rayas lima', 'Lime stripes', 'efectos', [_lime, _green],
      wave: DesignWave.pulse, w: 110, rep: 18, dir: _x, ang: 150, mot: _saw, rate: 2),
  _p('e-ambar-ola', 'Ola ámbar', 'Amber wave', 'efectos', [_amber, _warm],
      wave: DesignWave.sine, rep: 10, dir: _x, ang: 150, mot: _saw, rate: 3),
  _p('e-azul-naranja', 'Azul y naranja', 'Blue and orange', 'efectos', [_sky, _orange],
      mode: DesignColorMode.wave, wave: DesignWave.pulse, w: 90, rep: 30, dir: _x, ang: 160, mot: _saw, rate: 1),
  _p('e-tricolor-diagonal', 'Tricolor diagonal', 'Tricolour diagonal', 'efectos', [_red, _sky, _orange],
      mode: DesignColorMode.wave, wave: DesignWave.triangle, rep: 18, dir: _x, ang: 150, mot: _saw, rate: 2),
  _p('e-rojo-azul-rayas', 'Rayas rojo y azul', 'Red and blue stripes', 'efectos', [_red, _blue],
      mode: DesignColorMode.wave, hard: true, rep: 18, dir: _x, ang: 160, mot: _saw, rate: 2),
  _p('e-rojo-blanco-rayas', 'Bastón de caramelo', 'Candy cane', 'efectos', [_red, _white],
      mode: DesignColorMode.wave, wave: DesignWave.sine, rep: 18, dir: _x, ang: 160, mot: _saw, rate: 2),
  _p('e-navidad-rayas', 'Rayas navideñas', 'Christmas stripes', 'efectos', [_red, _green],
      mode: DesignColorMode.wave, wave: DesignWave.sine, rep: 18, sp: 30, dir: _x, ang: 160, mot: _saw, rate: 2),
  _p('e-cian-naranja-arco', 'Arco cian y naranja', 'Cyan and orange arch', 'efectos', [_cyan, _amber],
      mode: DesignColorMode.wave, wave: DesignWave.pulse, w: 140, rep: 36, br: 200, brr: 3, dir: _x, ang: 150,
      mot: _saw, rate: 1),

  // Single bars and comets.
  _p('e-linea-violeta', 'Línea violeta', 'Violet line', 'efectos', [_purple],
      wave: DesignWave.pulse, w: 20, dir: _x, mot: _saw, rate: 3),
  _p('e-lineas-cian', 'Líneas cian', 'Cyan lines', 'efectos', [_cyan],
      wave: DesignWave.pulse, w: 25, rep: 40, dir: _x, ang: 150, mot: _saw, rate: 3),
  _p('e-estrella-fugaz', 'Estrella fugaz', 'Shooting star', 'efectos', [_white],
      wave: DesignWave.comet, w: 120, sp: 160, dir: _seq, mot: _saw, rate: 4),
  _p('e-lanza-blanca', 'Lanza blanca', 'White spear', 'efectos', [_white],
      wave: DesignWave.comet, w: 200, dir: _x, mot: _saw, rate: 5),
  _p('e-cometa-azul', 'Cometa azul', 'Blue comet', 'efectos', [_sky],
      wave: DesignWave.comet, w: 160, sp: 60, dir: _x, mot: _saw, rate: 4),
  _p('e-cometa-naranja', 'Cometa naranja', 'Orange comet', 'efectos', [_orange],
      wave: DesignWave.comet, w: 160, sp: 60, dir: _x, ang: 150, mot: _saw, rate: 4),
  _p('e-cometa-verde', 'Cometa verde', 'Green comet', 'efectos', [_green],
      wave: DesignWave.comet, w: 140, sp: 80, dir: _x, ang: 140, mot: _saw, rate: 3),
  _p('e-ambar-chispa', 'Ámbar chispeante', 'Sparkling amber', 'efectos', [_amber, _orange],
      wave: DesignWave.comet, w: 140, rep: 80, rnd: 120, dir: _x, ang: 150, mot: _saw, rate: 2),
  _p('e-perseguir', 'Persecución de cine', 'Theatre chase', 'efectos', [_warm],
      wave: DesignWave.pulse, w: 90, rep: 300, dir: _seq, mot: _saw, rate: 1),
  _p('e-perseguir-color', 'Persecución de colores', 'Colour chase', 'efectos', _rainbow,
      mode: DesignColorMode.wave, wave: DesignWave.pulse, w: 120, rep: 60, dir: _seq, mot: _saw, rate: 1),
  _p('e-escaner', 'Escáner rojo', 'Red scanner', 'efectos', [_red],
      wave: DesignWave.pulse, w: 40, sp: 90, dir: _x, mot: _tri, rate: 4),
  _p('e-gota-lluvia', 'Gotas de lluvia', 'Raindrops', 'efectos', [_sky, _white],
      wave: DesignWave.comet, w: 150, rep: 50, sp: 200, rnd: 255, dir: _y, mot: _saw, rate: 3),
  _p('e-matrix', 'Lluvia digital', 'Digital rain', 'efectos', [_green, _lime],
      wave: DesignWave.comet, w: 180, rep: 40, sp: 160, rnd: 255, dir: _y, mot: _saw, rate: 4),

  // Moving dots (sine lines in the strip view).
  _p('e-punto-verde', 'Punto verde que oscila', 'Swinging green dot', 'efectos', [_green],
      wave: DesignWave.pulse, w: 30, sp: 255, dir: _x, mot: _sine, rate: 5),
  _p('e-punto-rojo-verde', 'Péndulo rojo y verde', 'Red and green pendulum', 'efectos', [_red, _green],
      mode: DesignColorMode.time, cs: 20, wave: DesignWave.pulse, w: 25, sp: 255, dir: _x, mot: _sine, rate: 4),
  _p('e-hilos-blancos', 'Hilos blancos', 'White threads', 'efectos', [_white],
      wave: DesignWave.pulse, w: 15, rep: 20, sp: 120, dir: _x, mot: _wig, rate: 6),
  _p('e-zigzag-melocoton', 'Zigzag melocotón', 'Peach zigzag', 'efectos', [_peach, _warm, _white],
      wave: DesignWave.triangle, rep: 20, dir: _x, mot: _tri, rate: 10),

  // Whole sign changing over time.
  _p('e-arcoiris-tiempo', 'Arcoíris en el tiempo', 'Rainbow over time', 'efectos', _rainbow,
      mode: DesignColorMode.time, cs: 30),
  _p('e-azul-magenta', 'Azul a magenta', 'Blue to magenta', 'efectos', [_blue, _violet, _magenta],
      mode: DesignColorMode.time, cs: 20),
  _p('e-verde-azul', 'Verde, cian y azul', 'Green, cyan and blue', 'efectos', [_green, _cyan, _blue],
      mode: DesignColorMode.time, cs: 20),
  _p('e-blanco-oro', 'Blanco, rojo y oro', 'White, red and gold', 'efectos', [_white, _red, _orange, _gold],
      mode: DesignColorMode.time, cs: 20),
  _p('e-hielo', 'Hielo', 'Ice', 'efectos', [_blue, _cyan, _white], mode: DesignColorMode.time, cs: 25),
  _p('e-calido', 'Calidez', 'Warm glow', 'efectos', [_red, _orange, _yellow], mode: DesignColorMode.time, cs: 25),
  _p('e-navidad-tiempo', 'Rojo, blanco y verde', 'Red, white and green', 'efectos', [_red, _white, _green],
      mode: DesignColorMode.time, cs: 25),
  _p('e-respirar-rojo', 'Respirar rojo', 'Red breathing', 'efectos', [_red], br: 230, brr: 5),
  _p('e-respirar-blanco', 'Respirar blanco', 'White breathing', 'efectos', [_white], br: 230, brr: 6),
  _p('e-respirar-magenta', 'Respirar magenta', 'Magenta breathing', 'efectos', [_magenta, _blue],
      mode: DesignColorMode.time, cs: 6, br: 230, brr: 4),
  _p('e-latido', 'Latido', 'Heartbeat', 'efectos', [_red, _deepRed], mode: DesignColorMode.time, cs: 0,
      br: 255, brr: 12),
  _p('e-pulso-dorado', 'Pulso dorado', 'Golden pulse', 'efectos', [_gold], br: 200, brr: 25),
  _p('e-brillo-central', 'Brillo central', 'Centre glow', 'efectos', [_yellow, _black],
      wave: DesignWave.solid, dir: _circ, br: 150, brr: 5),
  _p('e-destello-apagado', 'Destello y apagado', 'Flash and off', 'efectos', [_white, _black],
      mode: DesignColorMode.time, hard: true, cs: 18),
  _p('e-estrobo-blanco', 'Estroboscopio blanco', 'White strobe', 'efectos', [_white],
      wave: DesignWave.strobe, w: 40, fl: 60),
  _p('e-estrobo-rojo-blanco', 'Rojo y blanco alternado', 'Red and white alternating', 'efectos', [_red, _white],
      mode: DesignColorMode.time, hard: true, cs: 90),
  _p('e-policia', 'Luces de policía', 'Police lights', 'efectos', [_red, _blue],
      mode: DesignColorMode.location, hard: true, wave: DesignWave.strobe, w: 60, fl: 110, dir: _x, mot: _saw, rate: 20),
  _p('e-doble-destello', 'Doble destello', 'Double flash', 'efectos', [_white],
      wave: DesignWave.strobe, w: 25, fl: 40, br: 255, brr: 8),

  // Wipes (in / out).
  _p('e-entra-naranja', 'Entra naranja', 'Orange wipes in', 'efectos', [_orange],
      dir: _x, ang: 150, tin: _wipe, fin: 2500, fout: 300),
  _p('e-sale-naranja', 'Sale naranja', 'Orange wipes out', 'efectos', [_orange],
      dir: _x, ang: 150, tout: _wipe, fin: 300, fout: 2500),
  _p('e-entra-azul', 'Entra azul', 'Blue wipes in', 'efectos', [_blue],
      dir: _x, ang: 110, tin: _wipe, fin: 2500, fout: 300),
  _p('e-sale-azul', 'Sale azul', 'Blue wipes out', 'efectos', [_blue],
      dir: _x, ang: 110, tout: _wipe, fin: 300, fout: 2500),
  _p('e-abre-centro', 'Abre desde el centro', 'Opens from the centre', 'efectos', [_white, _cyan],
      dir: _circ, tin: _centre, tout: _centre, fin: 2000, fout: 2000),
  _p('e-aparece-puntos', 'Aparece punto a punto', 'Appears dot by dot', 'efectos', [_magenta, _violet],
      dir: _x, tin: _dis, tout: _dis, fin: 2500, fout: 2500),
  _p('e-desvanecer-blanco', 'Desvanecer blanco', 'White fade out', 'efectos', [_white],
      fin: 100, fout: 6000),
  _p('e-reloj', 'Reloj', 'Clock hand', 'efectos', [_amber, _black],
      wave: DesignWave.comet, w: 200, dir: _ang, mot: _saw, rate: 5),
  _p('e-radar-verde', 'Radar verde', 'Green radar', 'efectos', [_green],
      wave: DesignWave.comet, w: 160, dir: _ang, mot: _saw, rate: 4),
  _p('e-anillos', 'Anillos', 'Rings', 'efectos', [_cyan, _blue, _violet],
      mode: DesignColorMode.wave, wave: DesignWave.sine, rep: 30, dir: _circ, mot: _saw, rate: 5),

  // Gradients that move.
  _p('e-arcoiris-mueve', 'Arcoíris en movimiento', 'Moving rainbow', 'efectos', _rainbow,
      dir: _x, ang: 150, mot: _saw, rate: 2),
  _p('e-arcoiris-cinta', 'Arcoíris por la cinta', 'Rainbow along the strip', 'efectos', _rainbow,
      dir: _seq, mot: _saw, rate: 3),
  _p('e-atardecer-mueve', 'Atardecer que fluye', 'Flowing sunset', 'efectos', [_blue, _orange, _yellow],
      dir: _y, mot: _sine, rate: 2),
  _p('e-fuego-sube', 'Fuego que sube', 'Rising fire', 'efectos', [_yellow, _orange, _red, _deepRed],
      wave: DesignWave.noise, rep: 30, fl: 160, dir: _y, mot: _saw, rate: 4),
  _p('e-patria', 'Patria (ondas)', 'Homeland (waves)', 'efectos', _chile,
      wave: DesignWave.solid, dir: _x, mot: _sine, rate: 3, size: 100),
  _p('e-patria-lenta', 'Bandera ondeando', 'Waving flag', 'efectos', _chile,
      mode: DesignColorMode.wave, wave: DesignWave.sine, rep: 30, dir: _x, ang: 140, mot: _saw, rate: 2),
  _p('e-amanecer', 'Amanecer', 'Sunrise', 'efectos', [_navy, _violet, _pink, _orange, _yellow],
      dir: _y, tin: _wipe, fin: 4000),

  // Clouds and noise.
  _p('e-lava', 'Lava', 'Lava', 'efectos', [_deepRed, _red, _orange],
      wave: DesignWave.noise, rep: 20, fl: 40, dir: _x, bg: _deepRed),
  _p('e-aurora', 'Aurora', 'Aurora', 'efectos', [_teal, _green, _violet],
      wave: DesignWave.noise, rep: 15, fl: 50, dir: _x, cs: 10),
  _p('e-agua', 'Agua', 'Water', 'efectos', [_blue, _cyan],
      wave: DesignWave.noise, rep: 25, fl: 60, dir: _x, bg: _navy),
  _p('e-vela', 'Vela', 'Candle', 'efectos', [_amber, _orange],
      wave: DesignWave.noise, rep: 3, fl: 230, w: 60, bg: 0xFF401000),
  _p('e-plasma-magenta', 'Plasma magenta', 'Magenta plasma', 'efectos', [_magenta, _blue],
      wave: DesignWave.noise, rep: 20, fl: 90, dir: _x, cs: 20),
  _p('e-nubes-rojas', 'Nubes rojas', 'Red clouds', 'efectos', [_red, _deepRed],
      wave: DesignWave.noise, rep: 12, fl: 40, dir: _x, ang: 150),

  // Sparkles and twinkles.
  _p('e-brillos-blancos', 'Brillos blancos', 'White sparkle', 'efectos', [_white],
      wave: DesignWave.sparkle, w: 20, fl: 140),
  _p('e-brillos-violeta', 'Brillos violeta', 'Violet sparkle', 'efectos', [_purple, _magenta],
      mode: DesignColorMode.random, wave: DesignWave.sparkle, w: 25, fl: 110),
  _p('e-brillos-rojos', 'Chispas rojas', 'Red sparks', 'efectos', [_red],
      wave: DesignWave.sparkle, w: 10, fl: 90),
  _p('e-confeti', 'Confeti', 'Confetti', 'efectos', _rainbow,
      mode: DesignColorMode.random, wave: DesignWave.sparkle, w: 60, fl: 70),
  _p('e-estrellas', 'Estrellas', 'Stars', 'efectos', [_white, _warm],
      mode: DesignColorMode.random, wave: DesignWave.twinkle, w: 60, fl: 60),
  _p('e-estrellas-color', 'Estrellas de colores', 'Coloured stars', 'efectos', _rainbow,
      mode: DesignColorMode.random, wave: DesignWave.twinkle, w: 70, fl: 60),
  _p('e-centelleo-ambar', 'Centelleo ámbar', 'Amber twinkle', 'efectos', [_amber, _orange],
      mode: DesignColorMode.random, wave: DesignWave.twinkle, w: 30, fl: 30),
  _p('e-centelleo-magenta', 'Centelleo magenta', 'Magenta twinkle', 'efectos', [_magenta],
      wave: DesignWave.twinkle, w: 25, fl: 40),
  _p('e-azul-brillo', 'Azul con brillos', 'Blue with sparkles', 'efectos', [_white],
      wave: DesignWave.sparkle, w: 30, fl: 150, bg: 0xFF002080),
  _p('e-azul-zigzag', 'Zigzag azul', 'Blue zigzag', 'efectos', [_sky, _blue],
      wave: DesignWave.triangle, rep: 120, rnd: 40, dir: _x, ang: 150, mot: _tri, rate: 3),
  _p('e-navidad-luces', 'Luces de Navidad', 'Christmas lights', 'efectos', [_red, _green, _gold, _white],
      mode: DesignColorMode.random, wave: DesignWave.twinkle, w: 200, fl: 40),
  _p('e-oro-brillos', 'Oro con brillos', 'Gold with sparkles', 'efectos', [_white],
      wave: DesignWave.sparkle, w: 35, fl: 120, bg: 0xFF805000),

  // ---------------------------------------------------------- Ocasiones
  // Ready designs for the dates shops decorate for, and shop messages.
  _p('o-navidad-arbol', 'Navidad: árbol', 'Christmas: tree', 'ocasiones', [_green, _red, _gold],
      mode: DesignColorMode.wave, wave: DesignWave.sine, rep: 20, dir: _y, mot: _saw, rate: 2),
  _p('o-navidad-nieve', 'Navidad: nieve', 'Christmas: snow', 'ocasiones', [_white],
      wave: DesignWave.comet, w: 40, rnd: 80, rep: 30, dir: _y, mot: _saw, rate: 3, speed: 90, bg: 0xFF001040),
  _p('o-ano-nuevo', 'Año Nuevo: dorado', 'New Year: gold', 'ocasiones', [_gold, _white, _amber],
      mode: DesignColorMode.random, wave: DesignWave.sparkle, w: 90, fl: 160, bg: 0xFF201000),
  _p('o-ano-nuevo-cuenta', 'Año Nuevo: cuenta atrás', 'New Year: countdown', 'ocasiones', [_white, _gold],
      wave: DesignWave.strobe, fl: 40, tin: _centre),
  _p('o-fiestas-patrias', 'Fiestas Patrias', 'National holidays', 'ocasiones', _chile,
      mode: DesignColorMode.wave, wave: DesignWave.sine, rep: 14, dir: _x, mot: _saw, rate: 3, tin: _wipe),
  _p('o-fiestas-patrias-estrella', 'Fiestas Patrias: estrella', 'National holidays: star', 'ocasiones', [_white],
      wave: DesignWave.sparkle, w: 40, fl: 120, bg: 0xFF0010A0),
  _p('o-san-valentin', 'San Valentín', 'Valentine\'s day', 'ocasiones', [_red, _pink, _magenta],
      wave: DesignWave.solid, br: 160, brr: 8, dir: _circ, mot: _saw, rate: 2),
  _p('o-dia-madre', 'Día de la Madre', 'Mother\'s day', 'ocasiones', [_pink, _peach, _white],
      mode: DesignColorMode.wave, wave: DesignWave.sine, rep: 12, dir: _circ, mot: _saw, rate: 1),
  _p('o-halloween', 'Halloween', 'Halloween', 'ocasiones', [_orange, _purple, _lime],
      mode: DesignColorMode.random, wave: DesignWave.noise, rep: 20, fl: 90),
  _p('o-halloween-rayo', 'Halloween: relámpago', 'Halloween: lightning', 'ocasiones', [_white, _violet],
      wave: DesignWave.strobe, fl: 20, rnd: 120, bg: 0xFF200030),
  _p('o-black-friday', 'Black Friday', 'Black Friday', 'ocasiones', [_yellow, _black],
      wave: DesignWave.pulse, w: 90, rep: 16, hard: true, dir: _x, ang: 150, mot: _saw, rate: 4),
  _p('o-cyber', 'Cyber Day', 'Cyber Day', 'ocasiones', [_cyan, _magenta, _blue],
      mode: DesignColorMode.wave, wave: DesignWave.saw, rep: 22, dir: _x, mot: _saw, rate: 5),
  _p('o-abierto', 'Abierto (verde)', 'Open (green)', 'ocasiones', [_green, _lime],
      wave: DesignWave.solid, br: 90, brr: 6, dir: _x),
  _p('o-cerrado', 'Cerrado (rojo suave)', 'Closed (soft red)', 'ocasiones', [_deepRed, _red],
      wave: DesignWave.solid, br: 120, brr: 4),
  _p('o-oferta', 'Oferta: llama la atención', 'Sale: get attention', 'ocasiones', [_yellow, _red],
      wave: DesignWave.comet, w: 70, rep: 6, dir: _seq, mot: _saw, rate: 8, mirror: true),
  _p('o-carnaval', 'Carnaval', 'Carnival', 'ocasiones', [_magenta, _yellow, _cyan, _green, _orange],
      mode: DesignColorMode.random, wave: DesignWave.twinkle, w: 160, fl: 120),
];

/// Folder names for the library.
String presetFolderName(String folder, bool spanish) => switch (folder) {
      'colores' => spanish ? 'Colores' : 'Colours',
      'efectos' => spanish ? 'Efectos' : 'Effects',
      'ocasiones' => spanish ? 'Ocasiones y tienda' : 'Occasions and shop',
      _ => spanish ? 'Mis efectos' : 'My effects',
    };
