import 'dart:convert';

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
  'Música': ['PF Sound shapes', 'PF Music heart'],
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
  });

  ShowPiece copyWith({
    int? seconds,
    int? speed,
    int? amount,
    int? hue,
    int? size,
    int? bright,
    bool? mirror,
    bool? reverse,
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
    );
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
StudioProject phoneShow(List<ShowPiece> steps, {String name = 'Mi show'}) {
  final clips = <StudioClip>[];
  var t = 0;
  for (var i = 0; i < steps.length; i++) {
    final s = steps[i];
    final dur = s.seconds.clamp(minPieceSeconds, maxPieceSeconds) * 1000;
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
        fadeInMs: steps.length > 1 ? pieceFadeMs : 0,
        fadeOutMs: steps.length > 1 ? pieceFadeMs : 0,
      ),
    );
    t += dur;
  }
  return StudioProject(name: name, tracks: StudioProject.startTracks(), clips: clips);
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
