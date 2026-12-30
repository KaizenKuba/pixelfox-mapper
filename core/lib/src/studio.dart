import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Pixel Fox Studio: a show made of clips on tracks,
/// edited on the PC and played by the ESP32 on its own ("PF Studio show").
///
/// The project file (.pfstudio, JSON) keeps everything to edit it again,
/// also offline: tracks, clips, pictures (PNG) and the sign map. [encode]
/// makes the compact /pfstudio.bin for the board (see pixelfox_show.h).

/// effect = PF effect, image = picture, color = plain colour / gradient,
/// paint = colours painted by hand on single LEDs, output = a relay output
/// switched on during the clip (nothing drawn), design = an effect made in
/// the designer (colours + wave, see [DesignParams]).
enum ClipKind { effect, image, color, paint, output, design }

/// How a clip comes in / goes out: fade, wipe along its direction, from
/// the centre, or dissolve LED by LED.
enum ClipTransition { fade, wipe, centre, dissolve }

/// How the design's colours change.
enum DesignColorMode { location, time, wave, random }

/// Wave shape of a design, repeated along the clip's direction.
enum DesignWave { solid, saw, sawDown, triangle, sine, pulse, comet, sparkle, twinkle, noise, strobe }

/// Settings of a designer effect (pixelfox_design.h on the board).
class DesignParams {
  /// ARGB colours, 1..8.
  List<int> colors;
  DesignColorMode colorMode;

  /// Hard steps between the colours instead of soft blends.
  bool hard;

  /// Colour change speed 0..255 (0 = still, 255 = 2 cycles a second).
  int colorSpeed;
  DesignWave wave;

  /// Waves over the zone, in tenths (10 = one wave).
  int repeat;

  /// Bar width / comet tail / how many sparkles 0..255.
  int width;

  /// Dark gap after each wave 0..255 (255 = 4x the wave).
  int spacing;

  /// Randomness 0..255.
  int random;

  /// Breathing depth 0..255 and rate (tenths of a breath per second).
  int breathe;
  int breatheRate;

  /// Background colour instead of black (null = black).
  int? background;

  /// Sparkle / twinkle / clouds / strobe speed 0..255.
  int flash;

  DesignParams({
    List<int>? colors,
    this.colorMode = DesignColorMode.location,
    this.hard = false,
    this.colorSpeed = 0,
    this.wave = DesignWave.solid,
    this.repeat = 10,
    this.width = 128,
    this.spacing = 0,
    this.random = 0,
    this.breathe = 0,
    this.breatheRate = 10,
    this.background,
    this.flash = 128,
  }) : colors = colors ?? [0xFFFF7A1E, 0xFF1E64FF];

  DesignParams copy() => DesignParams.fromJson(toJson());

  Map<String, dynamic> toJson() => {
    'colors': [for (final c in colors) '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}'],
    'colorMode': colorMode.name,
    if (hard) 'hard': true,
    if (colorSpeed != 0) 'colorSpeed': colorSpeed,
    'wave': wave.name,
    if (repeat != 10) 'repeat': repeat,
    if (width != 128) 'width': width,
    if (spacing != 0) 'spacing': spacing,
    if (random != 0) 'random': random,
    if (breathe != 0) 'breathe': breathe,
    if (breatheRate != 10) 'breatheRate': breatheRate,
    if (background != null) 'background': '#${(background! & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
    if (flash != 128) 'flash': flash,
  };

  static int _color(Object? v) {
    if (v is num) return v.toInt() | 0xFF000000;
    final s = '$v'.replaceFirst('#', '');
    return (int.tryParse(s, radix: 16) ?? 0) | 0xFF000000;
  }

  factory DesignParams.fromJson(Map<String, dynamic> j) {
    int i(String k, int d) => ((j[k] as num?)?.toInt() ?? d).clamp(0, 255);
    final cols = [for (final c in (j['colors'] as List? ?? const [])) _color(c)];
    return DesignParams(
      colors: cols.isEmpty ? [0xFFFFFFFF] : cols.take(8).toList(),
      colorMode: DesignColorMode.values.firstWhere(
        (m) => m.name == j['colorMode'],
        orElse: () => DesignColorMode.location,
      ),
      hard: j['hard'] == true,
      colorSpeed: i('colorSpeed', 0),
      wave: DesignWave.values.firstWhere((w) => w.name == j['wave'], orElse: () => DesignWave.solid),
      repeat: i('repeat', 10),
      width: i('width', 128),
      spacing: i('spacing', 0),
      random: i('random', 0),
      breathe: i('breathe', 0),
      breatheRate: i('breatheRate', 10),
      background: j['background'] == null ? null : _color(j['background']),
      flash: i('flash', 128),
    );
  }

  /// The 48 bytes for the board.
  Uint8List bytes() {
    final b = Uint8List(48);
    b[0] = 1;
    b[1] = colors.length.clamp(1, 8);
    b[2] = colorMode.index;
    b[3] = hard ? 1 : 0;
    b[4] = colorSpeed.clamp(0, 255);
    b[5] = wave.index;
    b[6] = repeat.clamp(0, 255);
    b[7] = width.clamp(0, 255);
    b[8] = spacing.clamp(0, 255);
    b[9] = random.clamp(0, 255);
    b[10] = breathe.clamp(0, 255);
    b[11] = breatheRate.clamp(0, 255);
    b[12] = background == null ? 0 : 1;
    final bg = background ?? 0;
    b[13] = (bg >> 16) & 255;
    b[14] = (bg >> 8) & 255;
    b[15] = bg & 255;
    for (var k = 0; k < 8 && k < colors.length; k++) {
      b[16 + k * 3] = (colors[k] >> 16) & 255;
      b[17 + k * 3] = (colors[k] >> 8) & 255;
      b[18 + k * 3] = colors[k] & 255;
    }
    b[40] = flash.clamp(0, 255);
    return b;
  }
}

/// Outputs (relays) a show can switch.
const int studioOutputs = 8;

/// Zone of a track: whole sign, logo (picture) only, text only.
enum Zone { all, logo, text }

/// How a picture (rows = LEDs) or a colour gradient lies over the sign.
enum ClipDirection { auto, sequential, x, y, circular, angular }

/// How the position moves during the clip.
enum ClipMotion { none, sawtooth, triangle, sine, wiggle }

class StudioClip {
  String id;
  int track;
  int startMs;
  int durMs;
  ClipKind kind;

  /// PF effect number (kind effect) and its name.
  int fx;
  String name;
  int speed;
  int amount;
  int hue;
  int size;
  bool mirror;
  bool reverse;

  /// Effect: recolour with colour A -> B. Colour: gradient A -> B.
  bool tint;

  /// Light up on top of the tracks below (black parts see-through).
  bool add;
  int fadeInMs;
  int fadeOutMs;
  int bright;

  /// ARGB colours.
  int colorA;
  int colorB;

  /// Picture (kind image).
  String? imageId;

  /// Picture over the sign (scrolling) instead of rows = LEDs.
  bool overSign;

  /// Picture: how many times it runs during the clip.
  int repeat;

  /// Picture rows / gradient laid along this direction.
  ClipDirection direction;

  /// Moving position (like "Animate position").
  ClipMotion motion;

  /// Motion speed, tenths of a cycle per second (10 = once a second).
  int rate;

  /// Position shift 0..255 (= 0..1 of the way).
  int position;

  /// Hand painting (kind paint): ARGB per LED in strip order, alpha 0 =
  /// not painted (the tracks below show through).
  List<int>? paint;

  /// Designer settings (kind design).
  DesignParams? design;

  /// Lights up with the music (the sign's microphone, like WLED's GEQ):
  /// dark in silence, bright on loud sounds. Without a microphone it just
  /// plays at full light.
  bool sound;

  /// How the clip comes in / goes out (over the fade in / out time).
  ClipTransition transIn;
  ClipTransition transOut;

  StudioClip({
    required this.id,
    required this.track,
    required this.startMs,
    required this.durMs,
    this.kind = ClipKind.effect,
    this.fx = 0,
    this.name = '',
    this.speed = 128,
    this.amount = 128,
    this.hue = 0,
    this.size = 128,
    this.mirror = false,
    this.reverse = false,
    this.tint = false,
    this.add = false,
    this.fadeInMs = 0,
    this.fadeOutMs = 0,
    this.bright = 255,
    this.colorA = 0xFFFF7A1E,
    this.colorB = 0xFF1E64FF,
    this.imageId,
    this.overSign = false,
    this.repeat = 1,
    this.direction = ClipDirection.auto,
    this.motion = ClipMotion.none,
    this.rate = 10,
    this.position = 0,
    this.paint,
    this.design,
    this.transIn = ClipTransition.fade,
    this.transOut = ClipTransition.fade,
    this.sound = false,
  });

  int get endMs => startMs + durMs;

  StudioClip copy() => StudioClip.fromJson(toJson());

  Map<String, dynamic> toJson() => {
    'id': id,
    'track': track,
    'start': startMs,
    'dur': durMs,
    'kind': kind.name,
    'fx': fx,
    'name': name,
    'speed': speed,
    'amount': amount,
    'hue': hue,
    'size': size,
    'mirror': mirror,
    'reverse': reverse,
    'tint': tint,
    'add': add,
    'fadeIn': fadeInMs,
    'fadeOut': fadeOutMs,
    'bright': bright,
    'colorA': colorA,
    'colorB': colorB,
    'image': ?imageId,
    'over': overSign,
    'repeat': repeat,
    'dir': direction.name,
    'motion': motion.name,
    'rate': rate,
    'pos': position,
    if (paint != null) 'paint': encodePaint(paint!),
    if (design != null) 'design': design!.toJson(),
    if (transIn != ClipTransition.fade) 'transIn': transIn.name,
    if (transOut != ClipTransition.fade) 'transOut': transOut.name,
    if (sound) 'sound': true,
  };

  /// Painting as base64 of 4 bytes per LED (A, R, G, B).
  static String encodePaint(List<int> argb) {
    final b = Uint8List(argb.length * 4);
    for (var i = 0; i < argb.length; i++) {
      final c = argb[i];
      b[i * 4] = (c >> 24) & 255;
      b[i * 4 + 1] = (c >> 16) & 255;
      b[i * 4 + 2] = (c >> 8) & 255;
      b[i * 4 + 3] = c & 255;
    }
    return base64Encode(b);
  }

  static List<int> decodePaint(String s) {
    final b = base64Decode(s);
    return [for (var i = 0; i + 3 < b.length; i += 4) (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]];
  }

  factory StudioClip.fromJson(Map<String, dynamic> j) {
    int i(String k, int d) => (j[k] as num?)?.toInt() ?? d;
    bool b(String k) => j[k] == true;
    return StudioClip(
      id: '${j['id'] ?? 'c${DateTime.now().microsecondsSinceEpoch}'}',
      track: i('track', 0),
      startMs: i('start', 0),
      durMs: math.max(100, i('dur', 5000)),
      kind: ClipKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => ClipKind.effect),
      fx: i('fx', 0),
      name: '${j['name'] ?? ''}',
      speed: i('speed', 128),
      amount: i('amount', 128),
      hue: i('hue', 0),
      size: i('size', 128),
      mirror: b('mirror'),
      reverse: b('reverse'),
      tint: b('tint'),
      add: b('add'),
      fadeInMs: i('fadeIn', 0),
      fadeOutMs: i('fadeOut', 0),
      bright: i('bright', 255),
      colorA: i('colorA', 0xFFFF7A1E),
      colorB: i('colorB', 0xFF1E64FF),
      imageId: j['image'] as String?,
      overSign: b('over'),
      repeat: math.max(1, i('repeat', 1)),
      direction: ClipDirection.values.firstWhere((k) => k.name == j['dir'], orElse: () => ClipDirection.auto),
      motion: ClipMotion.values.firstWhere((k) => k.name == j['motion'], orElse: () => ClipMotion.none),
      rate: i('rate', 10).clamp(1, 255),
      position: i('pos', 0).clamp(0, 255),
      paint: j['paint'] is String ? decodePaint(j['paint'] as String) : null,
      design: j['design'] is Map ? DesignParams.fromJson((j['design'] as Map).cast<String, dynamic>()) : null,
      transIn: ClipTransition.values.firstWhere((k) => k.name == j['transIn'], orElse: () => ClipTransition.fade),
      transOut: ClipTransition.values.firstWhere((k) => k.name == j['transOut'], orElse: () => ClipTransition.fade),
      sound: b('sound'),
    );
  }
}

class StudioTrack {
  String name;
  Zone zone;
  bool visible;

  /// LED group of this track (id of a [StudioGroup]); wins over [zone].
  String? group;

  /// Track of outputs (relays): its blocks switch relays at any moment of
  /// the show, on top of whatever the light tracks play. One lane per relay.
  bool outputs;

  StudioTrack(this.name, this.zone, {this.visible = true, this.group, this.outputs = false});

  Map<String, dynamic> toJson() => {
    'name': name,
    'zone': zone.name,
    'visible': visible,
    'group': ?group,
    if (outputs) 'outputs': true,
  };

  factory StudioTrack.fromJson(Map<String, dynamic> j) => StudioTrack(
    '${j['name'] ?? ''}',
    Zone.values.firstWhere((z) => z.name == j['zone'], orElse: () => Zone.all),
    visible: j['visible'] != false,
    group: j['group'] as String?,
    outputs: j['outputs'] == true,
  );
}

/// A group of LEDs (a letter, the eyes, the ears...) that a track can
/// light on its own. Made by clicking parts on the sign photo, by drawing
/// a lasso, by typing LED numbers, or by the phone's scan by parts.
class StudioGroup {
  String id;
  String name;

  /// LED numbers (strip order), sorted, no repeats.
  List<int> leds;

  /// ARGB colour to tell the groups apart on the screen.
  int color;

  StudioGroup(this.id, this.name, List<int> leds, {this.color = 0xFF0A84FF}) : leds = (leds.toSet().toList()..sort());

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'leds': rangesText(leds), 'color': color};

  factory StudioGroup.fromJson(Map<String, dynamic> j) => StudioGroup(
    '${j['id'] ?? 'g${DateTime.now().microsecondsSinceEpoch}'}',
    '${j['name'] ?? ''}',
    j['leds'] is List ? [for (final v in j['leds'] as List) (v as num).toInt()] : parseRanges('${j['leds'] ?? ''}'),
    color: (j['color'] as num?)?.toInt() ?? 0xFF0A84FF,
  );

  /// "0-115, 200, 230-240" for the LED numbers.
  static String rangesText(List<int> leds) {
    final s = (leds.toSet().toList()..sort());
    final out = <String>[];
    for (var i = 0; i < s.length;) {
      var j = i;
      while (j + 1 < s.length && s[j + 1] == s[j] + 1) {
        j++;
      }
      out.add(j == i ? '${s[i]}' : '${s[i]}-${s[j]}');
      i = j + 1;
    }
    return out.join(', ');
  }

  /// Reads "0-115, 200 230-240" (commas, spaces or semicolons). Wrong
  /// pieces are skipped; a range may be written backwards.
  static List<int> parseRanges(String text, {int? max}) {
    final out = <int>{};
    for (final piece in text.split(RegExp(r'[,;\s]+'))) {
      final m = RegExp(r'^(\d+)(?:-(\d+))?$').firstMatch(piece.trim());
      if (m == null) continue;
      var a = int.parse(m.group(1)!), b = int.parse(m.group(2) ?? m.group(1)!);
      if (a > b) (a, b) = (b, a);
      if (max != null) b = math.min(b, max - 1);
      if (b - a > 20000) continue;
      for (var i = a; i <= b; i++) {
        out.add(i);
      }
    }
    return out.toList()..sort();
  }
}

/// Colours given to new groups, one after another.
const List<int> groupColors = [
  0xFF0A84FF,
  0xFFFF9F0A,
  0xFF30D158,
  0xFFFF375F,
  0xFFBF5AF2,
  0xFF64D2FF,
  0xFFFFD60A,
  0xFFFF6482,
  0xFF5E5CE6,
  0xFFAC8E68,
];

/// Most groups a show can use on the board.
const int studioMaxGroups = 24;

/// Puts the board's fresh scan groups ([fresh], ids scan0, scan1...) in
/// place of the old ones in [p] after a save in Componentes: a group is
/// matched by name, then by its very same LEDs, keeps its colour and its
/// tracks follow it to its new id. A piece no longer on the board leaves
/// every list (Mamfred 30.12): its empty tracks go, and a track of it that
/// still has blocks stays, lighting the whole sign. On a board of several
/// pieces each new piece gets its own track, as Componentes promises.
/// Returns old id -> new id (for the Studio's selected group).
Map<String, String> mergeBoardGroups(StudioProject p, List<StudioGroup> fresh) {
  final unmatched = p.groups.where((g) => g.id.startsWith('scan')).toList();
  final rename = <String, String>{};
  final open = [...fresh];
  bool sameLeds(StudioGroup o, StudioGroup f) => o.leds.join(',') == f.leds.join(',');
  // Name and LEDs first: two pieces can share a name ("Cinta 2" twice).
  for (final same in [
    (StudioGroup o, StudioGroup f) => o.name == f.name && sameLeds(o, f),
    (StudioGroup o, StudioGroup f) => o.name == f.name,
    sameLeds,
  ]) {
    for (final f in [...open]) {
      final k = unmatched.indexWhere((o) => same(o, f));
      if (k < 0) continue;
      final o = unmatched.removeAt(k);
      open.remove(f);
      f.color = o.color;
      rename[o.id] = f.id;
    }
  }
  final gone = {for (final o in unmatched) o.id};
  final lost = <StudioTrack>{};
  for (final t in p.tracks) {
    final to = rename[t.group];
    if (to != null) {
      t.group = to;
    } else if (gone.contains(t.group)) {
      lost.add(t);
      t.group = null;
      t.zone = Zone.all;
    }
  }
  _dropEmptyTracks(p, lost);
  // The board's pieces first: past studioMaxGroups a group can't be played
  // on its own.
  p.groups
    ..removeWhere((g) => g.id.startsWith('scan'))
    ..insertAll(0, fresh);
  // Only pieces that are new get a track: a track the user deleted on
  // purpose does not come back on the next save.
  if (fresh.length > 1) _addTracksFor(p, open);
  return rename;
}

/// Removes the [lost] tracks (their piece left the board) that hold no
/// block, moving later blocks up with their tracks. The last light track
/// always stays, so blocks always have somewhere to go.
void _dropEmptyTracks(StudioProject p, Set<StudioTrack> lost) {
  for (var i = p.tracks.length - 1; i >= 0; i--) {
    if (!lost.contains(p.tracks[i]) || p.clips.any((c) => c.track == i)) continue;
    if (p.tracks.where((t) => !t.outputs).length <= 1) return;
    p.tracks.removeAt(i);
    for (final c in p.clips) {
      if (c.track > i) c.track--;
    }
  }
}

/// One track per new board piece, named like the piece, on top of the
/// light tracks (upper tracks are drawn over lower ones, so an effect put
/// on it shows even where "Todos los LED" plays).
void _addTracksFor(StudioProject p, List<StudioGroup> pieces) {
  final room = studioMaxGroups - p.tracks.where((t) => t.group != null).length;
  final add = [
    for (final g in pieces.take(math.max(0, room)))
      if (!p.tracks.any((t) => t.group == g.id)) StudioTrack(g.name, Zone.all, group: g.id),
  ];
  if (add.isEmpty) return;
  final at = p.firstLightTrack;
  p.tracks.insertAll(at, add);
  for (final c in p.clips) {
    if (c.track >= at) c.track += add.length;
  }
}

/// A picture made in any design program (PNG, BMP, JPG, GIF).
class StudioImage {
  final String id;
  String name;
  final img.Image pixels;

  StudioImage(this.id, this.name, this.pixels);

  /// Decodes a picture file; null when the format is not known.
  static StudioImage? decode(String id, String name, Uint8List bytes) {
    final p = img.decodeImage(bytes);
    if (p == null) return null;
    return StudioImage(id, name, p.convert(numChannels: 3, format: img.Format.uint8));
  }

  int get width => pixels.width;
  int get height => pixels.height;

  final Map<String, Uint8List> _columns = {};

  /// Resized copy, as RGB columns one after another (the file layout).
  Uint8List columns(int w, int h) => _columns.putIfAbsent('${w}x$h', () => _makeColumns(w, h));

  Uint8List _makeColumns(int w, int h) {
    final r = (w == width && h == height)
        ? pixels
        : img.copyResize(pixels, width: w, height: h, interpolation: img.Interpolation.average);
    final out = Uint8List(w * h * 3);
    var k = 0;
    for (var x = 0; x < w; x++) {
      for (var y = 0; y < h; y++) {
        final p = r.getPixel(x, y);
        out[k++] = p.r.toInt();
        out[k++] = p.g.toInt();
        out[k++] = p.b.toInt();
      }
    }
    return out;
  }

  Uint8List? _png;

  /// The picture as PNG (for the project file and the screen).
  Uint8List png() => _png ??= img.encodePng(pixels);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'png': base64Encode(png())};

  static StudioImage? fromJson(Map<String, dynamic> j) =>
      decode('${j['id']}', '${j['name'] ?? ''}', base64Decode('${j['png']}'));
}

/// The sign: LED positions as the ESP32 sees them (2D map cells, strip
/// order), where the text starts, and optionally a photo of the sign with
/// the LED positions on it (from the phone scan) for the preview.
class SignMap {
  final List<math.Point<double>?> leds;
  int textFrom;
  final Uint8List? photo;
  final List<math.Point<double>?>? photoLeds;

  SignMap(this.leds, {this.textFrom = 0, this.photo, this.photoLeds});

  int get length => leds.length;

  Map<String, dynamic> toJson() => {
    'leds': [
      for (final p in leds) p == null ? null : [p.x, p.y],
    ],
    'textFrom': textFrom,
    if (photo != null) 'photo': base64Encode(photo!),
    if (photoLeds != null)
      'photoLeds': [
        for (final p in photoLeds!) p == null ? null : [p.x, p.y],
      ],
  };

  static List<math.Point<double>?> _points(List l) => [
    for (final v in l) v == null ? null : math.Point((v[0] as num).toDouble(), (v[1] as num).toDouble()),
  ];

  factory SignMap.fromJson(Map<String, dynamic> j) => SignMap(
    _points(j['leds'] as List? ?? const []),
    textFrom: (j['textFrom'] as num?)?.toInt() ?? 0,
    photo: j['photo'] == null ? null : base64Decode('${j['photo']}'),
    photoLeds: j['photoLeds'] == null ? null : _points(j['photoLeds'] as List),
  );
}

/// Most rows of a Studio picture (one per LED): as many LEDs as one ESP32
/// drives.
const int studioMaxRows = 2048;

/// Biggest /pfstudio.bin the board takes.
const int studioMaxShowBytes = 700 * 1024;

/// Most bytes of one picture in /pfstudio.bin (columns are cut to fit).
const int studioPictureBytes = 240 * 1024;

class StudioProject {
  String name;
  final List<StudioTrack> tracks;
  final List<StudioClip> clips;
  final List<StudioImage> images;
  final List<StudioGroup> groups;
  SignMap? map;

  /// Extra time after the last clip before the show starts again.
  int tailMs;

  /// Beats per minute of the show's music (for "snap to the beat").
  int bpm;

  StudioProject({
    this.name = 'Show',
    List<StudioTrack>? tracks,
    List<StudioClip>? clips,
    List<StudioImage>? images,
    List<StudioGroup>? groups,
    this.map,
    this.tailMs = 0,
    this.bpm = 120,
  }) : tracks = tracks ?? defaultTracks(),
       clips = clips ?? [],
       images = images ?? [],
       groups = groups ?? [];

  StudioGroup? group(String? id) {
    for (final g in groups) {
      if (g.id == id) return g;
    }
    return null;
  }

  /// Zone byte of a track on the board: 0 whole sign, 1 logo, 2 text,
  /// 3 + k = group k (in the order of [groups]).
  int zoneCode(StudioTrack t) {
    if (t.group != null) {
      final k = groups.indexWhere((g) => g.id == t.group);
      if (k >= 0 && k < studioMaxGroups) return 3 + k;
    }
    return t.zone.index;
  }

  /// LEDs of a group that are on the map.
  int groupCount(StudioGroup g) {
    final m = map;
    if (m == null) return g.leds.length;
    return g.leds.where((i) => i >= 0 && i < m.length && m.leds[i] != null).length;
  }

  /// The track for relays and other outputs (made when missing, at the
  /// top, like an "Entradas / salidas" lane above the light tracks).
  int outputTrack() {
    final t = tracks.indexWhere((t) => t.outputs);
    if (t >= 0) return t;
    tracks.insert(0, StudioTrack('Salidas', Zone.all, outputs: true));
    for (final c in clips) {
      c.track++;
    }
    return 0;
  }

  /// Index where a new light track goes on top (just under the outputs).
  int get firstLightTrack => tracks.isNotEmpty && tracks.first.outputs ? 1 : 0;

  /// Tracks of a new show: the outputs lane on top and one track for all
  /// LEDs. The designer adds a track per LED group as needed; nothing is
  /// tied to one kind of sign (no fixed "logo" or "text").
  static List<StudioTrack> startTracks() => [
    StudioTrack('Salidas', Zone.all, outputs: true),
    StudioTrack('Todos los LED', Zone.all),
  ];

  /// Top track is drawn on top: text, logo, then the whole sign.
  static List<StudioTrack> defaultTracks() => [
    StudioTrack('Texto', Zone.text),
    StudioTrack('Logo', Zone.logo),
    StudioTrack('Todo el letrero', Zone.all),
    StudioTrack('Relés', Zone.all, outputs: true),
  ];

  int get lengthMs => clips.fold(0, (m, c) => math.max(m, c.endMs)) + tailMs;

  StudioImage? image(String? id) {
    for (final i in images) {
      if (i.id == id) return i;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'format': 'pixelfox-studio',
    'version': 1,
    'name': name,
    'tail': tailMs,
    if (bpm != 120) 'bpm': bpm,
    'tracks': [for (final t in tracks) t.toJson()],
    'clips': [for (final c in clips) c.toJson()],
    'images': [for (final i in images) i.toJson()],
    if (groups.isNotEmpty) 'groups': [for (final g in groups) g.toJson()],
    if (map != null) 'map': map!.toJson(),
  };

  String toJsonText() => jsonEncode(toJson());

  factory StudioProject.fromJson(Map<String, dynamic> j) {
    if (j['format'] != 'pixelfox-studio') throw const FormatException('Not a Pixel Fox Studio file');
    return StudioProject(
      name: '${j['name'] ?? 'Show'}',
      tailMs: (j['tail'] as num?)?.toInt() ?? 0,
      bpm: ((j['bpm'] as num?)?.toInt() ?? 120).clamp(30, 300),
      tracks: [for (final t in j['tracks'] as List? ?? const []) StudioTrack.fromJson(t as Map<String, dynamic>)],
      clips: [for (final c in j['clips'] as List? ?? const []) StudioClip.fromJson(c as Map<String, dynamic>)],
      images: [for (final i in j['images'] as List? ?? const []) ?StudioImage.fromJson(i as Map<String, dynamic>)],
      groups: [for (final g in j['groups'] as List? ?? const []) StudioGroup.fromJson(g as Map<String, dynamic>)],
      map: j['map'] == null ? null : SignMap.fromJson(j['map'] as Map<String, dynamic>),
    );
  }

  factory StudioProject.fromJsonText(String s) => StudioProject.fromJson(jsonDecode(s) as Map<String, dynamic>);

  StudioProject copy() => StudioProject.fromJson(toJson());

  /// A picture or video made over the whole sign (one row per LED found
  /// on the map, in strip order) that plays on a group track: the group's
  /// own rows instead of the whole picture squeezed onto fewer LEDs
  /// (Mamfred 30.12: the flag on the matrix of a board with a matrix and a
  /// strip). Null when the picture is not such a picture.
  List<int>? _groupRows(StudioImage im, int zone, int h) {
    final m = map;
    if (zone < 3 || m == null) return null;
    // Row of LED i in a whole-sign picture = its number among found LEDs.
    final rank = List<int>.filled(m.length, -1);
    var found = 0;
    for (var i = 0; i < m.length; i++) {
      if (m.leds[i] != null) rank[i] = found++;
    }
    if (found < 2 || im.height != found) return null;
    final ledsInGroup = {for (final i in groups[zone - 3].leds) i};
    final rows = [
      for (var i = 0; i < m.length; i++)
        if (rank[i] >= 0 && ledsInGroup.contains(i)) rank[i],
    ];
    return rows.length == h && rows.length < found ? rows : null;
  }

  static Uint8List _pickRows(Uint8List cols, int w, int h, List<int> rows) {
    final out = Uint8List(w * rows.length * 3);
    var k = 0;
    for (var x = 0; x < w; x++) {
      final base = x * h * 3;
      for (final r in rows) {
        final o = base + r * 3;
        out[k++] = cols[o];
        out[k++] = cols[o + 1];
        out[k++] = cols[o + 2];
      }
    }
    return out;
  }

  /// The /pfstudio.bin file for the board. [zoneLeds] = LEDs on the map
  /// for the whole sign, the logo and the text (pictures get one row per
  /// LED, up to [maxRows]; a tall picture keeps fewer columns so it stays
  /// within [pictureBytes]). Hidden tracks are left out.
  ///
  /// Up to 0.37 the rows stopped at 300: on a bigger sign (Mamfred's tree,
  /// 782 LEDs) two or three LEDs shared one row and recordings and photos
  /// came out blurred and shifted.
  Uint8List encode({
    List<int> zoneLeds = const [300, 300, 300],
    int maxRows = studioMaxRows,
    int maxColumns = 600,
    int pictureBytes = studioPictureBytes,
  }) {
    final n = tracks.length;
    final out = <StudioClip>[];
    for (final c in clips) {
      if (c.track < 0 || c.track >= n || !tracks[c.track].visible) continue;
      if (c.kind == ClipKind.image && image(c.imageId) == null) continue;
      if (c.kind == ClipKind.paint && (c.paint == null || c.paint!.isEmpty)) continue;
      if (c.kind == ClipKind.output && (c.fx < 0 || c.fx >= studioOutputs)) continue;
      if (c.kind == ClipKind.design && c.design == null) continue;
      out.add(c);
    }
    // Lower layer first; the top track (index 0) is drawn last.
    out.sort((a, b) {
      final t = b.track.compareTo(a.track);
      return t != 0 ? t : a.startMs.compareTo(b.startMs);
    });

    // One picture in the file per (picture, mode, zone).
    final keys = <String, int>{};
    final pics = <(Uint8List Function(), int, int, int)>[]; // pixels, mode, w, h

    // LED groups first (mode 4: one bit per LED, LED i = byte i >> 3, bit
    // i & 7), in the order of [groups]: group k = the k-th mode-4 picture.
    final used = <int>{
      for (final c in out)
        if (zoneCode(tracks[c.track]) >= 3) zoneCode(tracks[c.track]) - 3,
    };
    final lastUsed = used.isEmpty ? -1 : used.reduce(math.max);
    for (var k = 0; k <= lastUsed; k++) {
      final g = groups[k];
      final bits = math.max(map?.length ?? 0, g.leds.isEmpty ? 0 : g.leds.last + 1);
      final h = math.max(1, (bits + 23) ~/ 24);
      pics.add((
        () {
          final b = Uint8List(h * 3);
          for (final i in g.leds) {
            if (i >= 0 && i < bits) b[i >> 3] |= 1 << (i & 7);
          }
          return b;
        },
        4,
        1,
        h,
      ));
    }
    int zoneCount(int code) => code >= 3 ? groupCount(groups[code - 3]) : zoneLeds[code];

    int pictureFor(StudioClip c, int zone) {
      final im = image(c.imageId)!;
      final mode = c.overSign ? 1 : 0;
      final key = '${im.id}/$mode/${mode == 0 ? zone : 0}';
      return keys.putIfAbsent(key, () {
        int w, h;
        if (mode == 0) {
          h = math.max(1, math.min(maxRows, zoneCount(zone)));
          w = math.max(1, math.min(math.min(maxColumns, im.width), pictureBytes ~/ (h * 3)));
          final rows = _groupRows(im, zone, h);
          if (rows != null) {
            pics.add((() => _pickRows(im.columns(w, im.height), w, im.height, rows), mode, w, h));
            return pics.length - 1;
          }
        } else {
          // Kept in the ESP32's RAM: at most 32 rows and 128 columns.
          h = math.max(1, math.min(32, im.height));
          w = math.max(1, math.min(128, (im.width * h / im.height).round()));
        }
        pics.add((() => im.columns(w, h), mode, w, h));
        return pics.length - 1;
      });
    }

    // A painting: one column, colours of LED 0..n-1, then how much each
    // covers (alpha) in the red byte.
    int paintFor(StudioClip c) {
      final p = c.paint!;
      final n = p.length;
      pics.add((
        () {
          final b = Uint8List(n * 6);
          for (var i = 0; i < n; i++) {
            final v = p[i];
            b[i * 3] = (v >> 16) & 255;
            b[i * 3 + 1] = (v >> 8) & 255;
            b[i * 3 + 2] = v & 255;
            b[(n + i) * 3] = (v >> 24) & 255;
          }
          return b;
        },
        2,
        1,
        n * 2,
      ));
      return pics.length - 1;
    }

    // Designer settings: 48 bytes as a 1 x 16 "picture" of mode 3.
    int designFor(StudioClip c) {
      final bytes = c.design!.bytes();
      pics.add((() => bytes, 3, 1, 16));
      return pics.length - 1;
    }

    final b = BytesBuilder();
    final clipBytes = <Uint8List>[];
    for (final c in out) {
      final zone = zoneCode(tracks[c.track]);
      final d = ByteData(32);
      d.setUint32(0, c.startMs, Endian.little);
      d.setUint32(4, c.durMs, Endian.little);
      d.setUint8(8, (n - 1 - c.track).clamp(0, 255));
      d.setUint8(9, zone);
      d.setUint8(10, c.kind.index);
      d.setUint8(11, c.fx.clamp(0, 255));
      d.setUint8(12, c.speed.clamp(0, 255));
      d.setUint8(13, c.amount.clamp(0, 255));
      d.setUint8(14, c.hue.clamp(0, 255));
      d.setUint8(15, c.size.clamp(0, 255));
      d.setUint8(
        16,
        (c.mirror ? 1 : 0) |
            (c.reverse ? 2 : 0) |
            (c.tint ? 4 : 0) |
            (c.add ? 8 : 0) |
            (c.transIn.index << 4) |
            (c.transOut.index << 6),
      );
      d.setUint8(17, (c.fadeInMs / 100).round().clamp(0, 255));
      d.setUint8(18, (c.fadeOutMs / 100).round().clamp(0, 255));
      d.setUint8(19, c.bright.clamp(0, 255));
      for (var k = 0; k < 3; k++) {
        d.setUint8(20 + k, (c.colorA >> (16 - 8 * k)) & 255);
        d.setUint8(23 + k, (c.colorB >> (16 - 8 * k)) & 255);
      }
      d.setUint16(26, switch (c.kind) {
        ClipKind.image => pictureFor(c, zone),
        ClipKind.paint => paintFor(c),
        ClipKind.design => designFor(c),
        _ => 0,
      }, Endian.little);
      d.setUint8(28, c.repeat.clamp(1, 255));
      d.setUint8(29, c.direction.index | (c.motion.index << 4) | (c.sound ? 0x80 : 0));
      d.setUint8(30, c.rate.clamp(1, 255));
      d.setUint8(31, c.position.clamp(0, 255));
      clipBytes.add(d.buffer.asUint8List());
    }

    final header = ByteData(16);
    for (var k = 0; k < 4; k++) {
      header.setUint8(k, 'PFS1'.codeUnitAt(k));
    }
    header.setUint16(4, 1, Endian.little);
    header.setUint16(6, clipBytes.length, Endian.little);
    header.setUint16(8, pics.length, Endian.little);
    header.setUint32(12, math.max(1000, lengthMs), Endian.little);
    b.add(header.buffer.asUint8List());
    for (final c in clipBytes) {
      b.add(c);
    }
    var offset = 16 + clipBytes.length * 32 + pics.length * 12;
    final data = <Uint8List>[];
    for (final (pixels, mode, w, h) in pics) {
      final t = ByteData(12);
      t.setUint16(0, w, Endian.little);
      t.setUint16(2, h, Endian.little);
      t.setUint8(4, mode);
      t.setUint32(8, offset, Endian.little);
      b.add(t.buffer.asUint8List());
      final px = pixels();
      data.add(px);
      offset += px.length;
    }
    for (final d in data) {
      b.add(d);
    }
    return b.toBytes();
  }
}

/// Photo of the sign for the studio preview, made on the phone after the
/// scan: the camera photo turned like the map ([quarterTurns], [mirror]),
/// at most [maxSide] pixels, as JPEG, plus the LED spots on it as JSON
/// ({"w", "h", "leds": [[x, y] | null, ...]}). Stored on the board as
/// /pfphoto.jpg and /pfphoto.json, so the PC studio finds it.
(Uint8List, String) signPhoto(
  int width,
  int height,
  Uint8List gray,
  Map<int, math.Point<num>> spots,
  int ledCount, {
  int quarterTurns = 0,
  bool mirror = false,
  int maxSide = 900,
}) {
  final q = quarterTurns % 4;
  final s = math.min(1.0, maxSide / math.max(width, height));
  final sw = math.max(1, (width * s).round()), sh = math.max(1, (height * s).round());
  final ow = q.isOdd ? sh : sw, oh = q.isOdd ? sw : sh;
  (double, double) turn(double x, double y, double w, double h) {
    if (mirror) x = w - 1 - x;
    return switch (q) {
      1 => (h - 1 - y, x),
      2 => (w - 1 - x, h - 1 - y),
      3 => (y, w - 1 - x),
      _ => (x, y),
    };
  }

  final out = img.Image(width: ow, height: oh, numChannels: 3);
  for (var y = 0; y < sh; y++) {
    for (var x = 0; x < sw; x++) {
      final gx = math.min(width - 1, (x / s).floor()), gy = math.min(height - 1, (y / s).floor());
      final v = gray[gy * width + gx];
      final (nx, ny) = turn(x.toDouble(), y.toDouble(), sw.toDouble(), sh.toDouble());
      out.setPixelRgb(nx.round(), ny.round(), v, v, v);
    }
  }
  final leds = List<List<double>?>.filled(ledCount, null);
  spots.forEach((i, p) {
    if (i < 0 || i >= ledCount) return;
    final (nx, ny) = turn(p.x * s, p.y * s, sw.toDouble(), sh.toDouble());
    leds[i] = [double.parse(nx.toStringAsFixed(1)), double.parse(ny.toStringAsFixed(1))];
  });
  return (img.encodeJpg(out, quality: 80), jsonEncode({'w': ow, 'h': oh, 'leds': leds}));
}

/// Reads /pfphoto.json back: the LED spots on the photo.
List<math.Point<double>?> signPhotoLeds(String json) {
  final j = jsonDecode(json) as Map<String, dynamic>;
  return [
    for (final v in j['leds'] as List)
      v == null ? null : math.Point((v[0] as num).toDouble(), (v[1] as num).toDouble()),
  ];
}
