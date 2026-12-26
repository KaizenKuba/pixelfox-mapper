import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'photo_motion.dart';
import 'screen_record.dart';
import 'studio.dart';

/// Effect gallery groups on the phone, by PF effect name. Effects tied to
/// one kind of sign ("logo and text") are left out: effects stay general
/// for any sign (Mamfred, 20.12).
const effectCategories = <String, List<String>>{
  'Movimiento': [
    'PF Sweep', 'PF Shape chase', 'PF Trace', 'PF Radar', 'PF Outline scan', //
    'PF Ripples', 'PF Shockwave', 'PF Typewriter', 'PF Spell',
  ],
  'Fuego y clima': ['PF Fire', 'PF Rain', 'PF Snow', 'PF Lightning', 'PF Aurora', 'PF Plasma'],
  'Brillos y fiesta': ['PF Glitter', 'PF Fireworks', 'PF Rainbow parts', 'PF Glitch', 'PF Chile', 'PF Auto show'],
  'Neón': ['PF Neon on', 'PF Neon classic', 'PF Neon breathe', 'PF Heartbeat'],
  'Música': [
    'PF Sound shapes',
    'PF Music heart',
    'PF Sound pulse',
    'PF Beat flash',
    'PF Sound meter',
    'PF Beat ripples',
  ],
};

/// English names of the gallery groups.
const effectCategoriesEn = {
  'Movimiento': 'Motion',
  'Fuego y clima': 'Fire and weather',
  'Brillos y fiesta': 'Sparkle and party',
  'Neón': 'Neon',
  'Música': 'Music',
};

/// Effects that react to the microphone.
bool isSoundEffect(String name) => effectCategories['Música']!.contains(name);

/// The name shown on a tile: "PF Neon classic" -> "Neon classic".
String tileName(String pfName) => pfName.startsWith('PF ') ? pfName.substring(3) : pfName;

/// One piece of "Mi show": an effect played for some seconds.
class ShowPiece {
  final int fx;
  final String name;
  final int seconds;

  /// The same knobs as the PF effects in WLED (128 = middle).
  final int speed;
  final int amount;

  /// Colour shift 0..255, 0 = the effect's own colours.
  final int hue;
  final int size;

  /// Brightness of this piece, 255 = full.
  final int bright;
  final bool mirror;
  final bool reverse;

  /// "Mi imagen": a small PNG from the phone (see [shrinkPhoto]) moving
  /// over the sign instead of an effect; null for an effect piece.
  final Uint8List? photo;
  final PhotoMotion motion;

  const ShowPiece(
    this.fx,
    this.name, {
    this.seconds = 10,
    this.speed = 128,
    this.amount = 128,
    this.hue = 0,
    this.size = 128,
    this.bright = 255,
    this.mirror = false,
    this.reverse = false,
    this.photo,
    this.motion = PhotoMotion.left,
  });

  /// A photo piece ([png] made by [shrinkPhoto]).
  const ShowPiece.photo(Uint8List png, {this.motion = PhotoMotion.left, this.seconds = 10, this.name = photoPieceName})
    : photo = png,
      fx = -1,
      speed = 128,
      amount = 128,
      hue = 0,
      size = 128,
      bright = 255,
      mirror = false,
      reverse = false;

  bool get isPhoto => photo != null;

  ShowPiece copyWith({
    int? seconds,
    int? speed,
    int? amount,
    int? hue,
    int? size,
    int? bright,
    bool? mirror,
    bool? reverse,
    PhotoMotion? motion,
    Uint8List? photo,
  }) => ShowPiece(
    fx,
    name,
    seconds: seconds ?? this.seconds,
    speed: speed ?? this.speed,
    amount: amount ?? this.amount,
    hue: hue ?? this.hue,
    size: size ?? this.size,
    bright: bright ?? this.bright,
    mirror: mirror ?? this.mirror,
    reverse: reverse ?? this.reverse,
    photo: photo ?? this.photo,
    motion: motion ?? this.motion,
  );

  Map<String, dynamic> toJson() => {
    'fx': fx,
    'name': name,
    's': seconds,
    'sx': speed,
    'ix': amount,
    'hue': hue,
    'size': size,
    'bri': bright,
    'mi': mirror,
    'rev': reverse,
    if (photo != null) 'photo': base64Encode(photo!),
    if (photo != null) 'mo': motion.name,
  };

  factory ShowPiece.fromJson(Map<String, dynamic> j) {
    int b(String k, int d) => ((j[k] as num?)?.toInt() ?? d).clamp(0, 255);
    return ShowPiece(
      (j['fx'] as num?)?.toInt() ?? 0,
      '${j['name'] ?? ''}',
      seconds: ((j['s'] as num?)?.toInt() ?? 10).clamp(minPieceSeconds, maxPieceSeconds),
      speed: b('sx', 128),
      amount: b('ix', 128),
      hue: b('hue', 0),
      size: b('size', 128),
      bright: b('bri', 255).clamp(minPieceBright, 255),
      mirror: j['mi'] == true,
      reverse: j['rev'] == true,
      photo: _photoOf(j['photo']),
      motion: PhotoMotion.values.firstWhere((m) => m.name == j['mo'], orElse: () => PhotoMotion.left),
    );
  }

  static Uint8List? _photoOf(Object? v) {
    if (v is! String || v.isEmpty) return null;
    try {
      return base64Decode(v);
    } on FormatException {
      return null;
    }
  }

  /// The WLED segment state that shows this piece live on the sign, with
  /// EVERY PF option set. WLED keeps the palette, colour shift, size, zone
  /// and checkboxes of the effect before when only "fx" is sent, so a
  /// piece could look different on the sign than in the app.
  Map<String, dynamic> liveSegment(int boardFx) => {
    'id': 0,
    'fx': boardFx,
    'sx': speed,
    'ix': amount,
    'c1': (hue + 128) & 0xFF,
    'c2': size,
    'c3': pfZoneAll,
    'pal': 0,
    'o1': false,
    'o2': mirror,
    'o3': reverse,
    // Segment opacity, not the sign's master brightness: the level the
    // installer set for the power supply stays as it is.
    'bri': bright,
  };
}

/// PF effect "zone" slider (Custom 3) in the middle: logo and text.
const pfZoneAll = 16;

/// Most photo pieces in one show (the board keeps at most 64 pictures).
const maxPhotoPieces = 20;

/// Board timing of a photo clip of [durMs]: picture runs ([repeat]) and
/// the clip speed byte, so that one round of the motion lasts
/// [photoRoundAt] of [speed], as in the app's live preview. The board
/// plays local / dur * repeat * 2^((speed - 128) / 64) rounds.
(int, int) photoClipTiming(int durMs, int speed) {
  final rounds = durMs / photoRoundAt(speed);
  final repeat = rounds.ceil().clamp(1, 255);
  final byte = (128 + 64 * math.log(rounds / repeat) / math.ln2).round().clamp(0, 255);
  return (repeat, byte);
}

/// Name of a photo piece in the list.
const photoPieceName = 'Mi imagen';

/// A piece is never fully dark by mistake.
const minPieceBright = 10;

const minPieceSeconds = 2;
const maxPieceSeconds = 600;

/// Soft change between two pieces of the show.
const pieceFadeMs = 600;

/// "Mi show" as a Studio show: one track for all LEDs, the pieces one
/// after the other with a soft change, playing in a loop on the board.
/// The clip "sound" switch stays off: the music effects already follow
/// the microphone, and the switch would dim them twice.
StudioProject phoneShow(List<ShowPiece> steps, {String name = 'Mi show', List<math.Point<double>?>? leds}) {
  final clips = <StudioClip>[];
  final images = <StudioImage>[];
  final hasSign = leds != null && leds.any((p) => p != null);
  final fade = steps.length > 1 ? pieceFadeMs : 0;
  var t = 0;
  for (var i = 0; i < steps.length; i++) {
    final s = steps[i];
    final dur = s.seconds.clamp(minPieceSeconds, maxPieceSeconds) * 1000;
    if (s.isPhoto) {
      // A photo needs the LED positions of the real sign.
      final pic = hasSign && images.length < maxPhotoPieces ? img.decodeImage(s.photo!) : null;
      if (pic == null) continue;
      final id = 'photo$i';
      // Rows = the LEDs found by the scan, in strip order: the board lays
      // picture rows over mapped LEDs only.
      final found = leds!.whereType<math.Point<double>>().toList();
      // A still picture is one column: small, so the board keeps it whole.
      final frames = photoFrames(pic, found, s.motion, frames: s.motion == PhotoMotion.still ? 1 : photoFrameCount);
      images.add(recordingImage(id, s.name, frames, found.length));
      final (repeat, speed) = photoClipTiming(dur, s.speed);
      clips.add(
        StudioClip(
          id: 'step$i',
          track: 1,
          startMs: t,
          durMs: dur,
          kind: ClipKind.image,
          name: s.name,
          imageId: id,
          repeat: s.motion == PhotoMotion.still ? 1 : repeat,
          speed: s.motion == PhotoMotion.still ? 128 : speed,
          hue: s.hue,
          bright: s.bright,
          reverse: s.reverse,
          fadeInMs: fade,
          fadeOutMs: fade,
        ),
      );
    } else {
      clips.add(
        StudioClip(
          id: 'step$i',
          track: 1,
          startMs: t,
          durMs: dur,
          fx: s.fx,
          name: s.name,
          speed: s.speed,
          amount: s.amount,
          hue: s.hue,
          size: s.size,
          bright: s.bright,
          mirror: s.mirror,
          reverse: s.reverse,
          fadeInMs: fade,
          fadeOutMs: fade,
        ),
      );
    }
    t += dur;
  }
  return StudioProject(name: name, tracks: StudioProject.startTracks(), clips: clips, images: images);
}

/// A one-effect show for the gallery tile previews.
StudioProject effectPreview(int fx, String name, {int ms = 4000}) => StudioProject(
  name: name,
  tracks: StudioProject.startTracks(),
  clips: [StudioClip(id: 'p', track: 1, startMs: 0, durMs: ms, fx: fx, name: name)],
);

String encodePieces(List<ShowPiece> steps) => jsonEncode([for (final s in steps) s.toJson()]);

List<ShowPiece> decodePieces(String? text) {
  if (text == null || text.isEmpty) return const [];
  try {
    final l = jsonDecode(text);
    if (l is! List) return const [];
    return [
      for (final j in l)
        if (j is Map) ShowPiece.fromJson(j.cast<String, dynamic>()),
    ];
  } on FormatException {
    return const [];
  }
}

/// "1:05" for 65 seconds.
String showLength(List<ShowPiece> steps) {
  final s = steps.fold<int>(0, (a, b) => a + b.seconds);
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}
