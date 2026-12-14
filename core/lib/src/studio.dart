import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Pixel Fox Studio: a show made of clips on tracks (Bekonix style),
/// edited on the PC and played by the ESP32 on its own ("PF Studio show").
///
/// The project file (.pfstudio, JSON) keeps everything to edit it again,
/// also offline: tracks, clips, pictures (PNG) and the sign map. [encode]
/// makes the compact /pfstudio.bin for the board (see pixelfox_show.h).

/// effect = PF effect, image = picture, color = plain colour / gradient,
/// paint = colours painted by hand on single LEDs, output = a relay output
/// switched on during the clip (nothing drawn).
enum ClipKind { effect, image, color, paint, output }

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
    return [
      for (var i = 0; i + 3 < b.length; i += 4) (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]
    ];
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
    );
  }
}

class StudioTrack {
  String name;
  Zone zone;
  bool visible;

  StudioTrack(this.name, this.zone, {this.visible = true});

  Map<String, dynamic> toJson() => {'name': name, 'zone': zone.name, 'visible': visible};

  factory StudioTrack.fromJson(Map<String, dynamic> j) => StudioTrack(
        '${j['name'] ?? ''}',
        Zone.values.firstWhere((z) => z.name == j['zone'], orElse: () => Zone.all),
        visible: j['visible'] != false,
      );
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
        'leds': [for (final p in leds) p == null ? null : [p.x, p.y]],
        'textFrom': textFrom,
        if (photo != null) 'photo': base64Encode(photo!),
        if (photoLeds != null)
          'photoLeds': [for (final p in photoLeds!) p == null ? null : [p.x, p.y]],
      };

  static List<math.Point<double>?> _points(List l) => [
        for (final v in l)
          v == null ? null : math.Point((v[0] as num).toDouble(), (v[1] as num).toDouble())
      ];

  factory SignMap.fromJson(Map<String, dynamic> j) => SignMap(
        _points(j['leds'] as List? ?? const []),
        textFrom: (j['textFrom'] as num?)?.toInt() ?? 0,
        photo: j['photo'] == null ? null : base64Decode('${j['photo']}'),
        photoLeds: j['photoLeds'] == null ? null : _points(j['photoLeds'] as List),
      );
}

class StudioProject {
  String name;
  final List<StudioTrack> tracks;
  final List<StudioClip> clips;
  final List<StudioImage> images;
  SignMap? map;

  /// Extra time after the last clip before the show starts again.
  int tailMs;

  StudioProject({
    this.name = 'Show',
    List<StudioTrack>? tracks,
    List<StudioClip>? clips,
    List<StudioImage>? images,
    this.map,
    this.tailMs = 0,
  })  : tracks = tracks ?? defaultTracks(),
        clips = clips ?? [],
        images = images ?? [];

  /// Top track is drawn on top: text, logo, then the whole sign.
  static List<StudioTrack> defaultTracks() => [
        StudioTrack('Texto', Zone.text),
        StudioTrack('Logo', Zone.logo),
        StudioTrack('Todo el letrero', Zone.all),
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
        'tracks': [for (final t in tracks) t.toJson()],
        'clips': [for (final c in clips) c.toJson()],
        'images': [for (final i in images) i.toJson()],
        if (map != null) 'map': map!.toJson(),
      };

  String toJsonText() => jsonEncode(toJson());

  factory StudioProject.fromJson(Map<String, dynamic> j) {
    if (j['format'] != 'pixelfox-studio') throw const FormatException('Not a Pixel Fox Studio file');
    return StudioProject(
      name: '${j['name'] ?? 'Show'}',
      tailMs: (j['tail'] as num?)?.toInt() ?? 0,
      tracks: [for (final t in j['tracks'] as List? ?? const []) StudioTrack.fromJson(t as Map<String, dynamic>)],
      clips: [for (final c in j['clips'] as List? ?? const []) StudioClip.fromJson(c as Map<String, dynamic>)],
      images: [
        for (final i in j['images'] as List? ?? const [])
          ?StudioImage.fromJson(i as Map<String, dynamic>)
      ],
      map: j['map'] == null ? null : SignMap.fromJson(j['map'] as Map<String, dynamic>),
    );
  }

  factory StudioProject.fromJsonText(String s) =>
      StudioProject.fromJson(jsonDecode(s) as Map<String, dynamic>);

  StudioProject copy() => StudioProject.fromJson(toJson());

  /// The /pfstudio.bin file for the board. [zoneLeds] = LEDs on the map
  /// for the whole sign, the logo and the text (pictures get one row per
  /// LED, up to [maxRows]). Hidden tracks are left out.
  Uint8List encode({List<int> zoneLeds = const [300, 300, 300], int maxRows = 300, int maxColumns = 600}) {
    final n = tracks.length;
    final out = <StudioClip>[];
    for (final c in clips) {
      if (c.track < 0 || c.track >= n || !tracks[c.track].visible) continue;
      if (c.kind == ClipKind.image && image(c.imageId) == null) continue;
      if (c.kind == ClipKind.paint && (c.paint == null || c.paint!.isEmpty)) continue;
      if (c.kind == ClipKind.output && (c.fx < 0 || c.fx >= studioOutputs)) continue;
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
    int pictureFor(StudioClip c, Zone zone) {
      final im = image(c.imageId)!;
      final mode = c.overSign ? 1 : 0;
      final key = '${im.id}/$mode/${mode == 0 ? zone.index : 0}';
      return keys.putIfAbsent(key, () {
        int w, h;
        if (mode == 0) {
          h = math.max(1, math.min(maxRows, zoneLeds[zone.index]));
          w = math.max(1, math.min(maxColumns, im.width));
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
        n * 2
      ));
      return pics.length - 1;
    }

    final b = BytesBuilder();
    final clipBytes = <Uint8List>[];
    for (final c in out) {
      final zone = tracks[c.track].zone;
      final d = ByteData(32);
      d.setUint32(0, c.startMs, Endian.little);
      d.setUint32(4, c.durMs, Endian.little);
      d.setUint8(8, (n - 1 - c.track).clamp(0, 255));
      d.setUint8(9, zone.index);
      d.setUint8(10, c.kind.index);
      d.setUint8(11, c.fx.clamp(0, 255));
      d.setUint8(12, c.speed.clamp(0, 255));
      d.setUint8(13, c.amount.clamp(0, 255));
      d.setUint8(14, c.hue.clamp(0, 255));
      d.setUint8(15, c.size.clamp(0, 255));
      d.setUint8(16, (c.mirror ? 1 : 0) | (c.reverse ? 2 : 0) | (c.tint ? 4 : 0) | (c.add ? 8 : 0));
      d.setUint8(17, (c.fadeInMs / 100).round().clamp(0, 255));
      d.setUint8(18, (c.fadeOutMs / 100).round().clamp(0, 255));
      d.setUint8(19, c.bright.clamp(0, 255));
      for (var k = 0; k < 3; k++) {
        d.setUint8(20 + k, (c.colorA >> (16 - 8 * k)) & 255);
        d.setUint8(23 + k, (c.colorB >> (16 - 8 * k)) & 255);
      }
      d.setUint16(
          26,
          switch (c.kind) {
            ClipKind.image => pictureFor(c, zone),
            ClipKind.paint => paintFor(c),
            _ => 0,
          },
          Endian.little);
      d.setUint8(28, c.repeat.clamp(1, 255));
      d.setUint8(29, c.direction.index | (c.motion.index << 4));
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
(Uint8List, String) signPhoto(int width, int height, Uint8List gray, Map<int, math.Point<num>> spots,
    int ledCount, {int quarterTurns = 0, bool mirror = false, int maxSide = 900}) {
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
      v == null ? null : math.Point((v[0] as num).toDouble(), (v[1] as num).toDouble())
  ];
}
