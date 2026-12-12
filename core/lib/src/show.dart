import 'dart:convert';

/// A light show: steps played one after another, like clips on a
/// timeline (Bekonix style). The board plays it on its own as a WLED
/// playlist, so the phone is only needed to edit it.
class ShowStep {
  /// WLED effect id and its name (the name keeps the show readable and lets
  /// the app find the effect again if ids change between firmware builds).
  int fx;
  String fxName;

  /// How long this step plays, in seconds.
  double seconds;

  /// Fade from the previous step, in seconds.
  double fade;
  int speed;
  int intensity;
  int palette;
  int brightness;
  List<int> color;

  ShowStep({
    required this.fx,
    required this.fxName,
    this.seconds = 10,
    this.fade = 1,
    this.speed = 128,
    this.intensity = 128,
    this.palette = 0,
    this.brightness = 200,
    List<int>? color,
  }) : color = color ?? [255, 120, 30];

  ShowStep copy() => ShowStep.fromJson(toJson());

  Map<String, dynamic> toJson() => {
        'fx': fx,
        'name': fxName,
        's': seconds,
        'fade': fade,
        'sx': speed,
        'ix': intensity,
        'pal': palette,
        'bri': brightness,
        'col': color,
      };

  factory ShowStep.fromJson(Map<String, dynamic> j) => ShowStep(
        fx: (j['fx'] as num?)?.toInt() ?? 0,
        fxName: j['name'] as String? ?? '?',
        seconds: (j['s'] as num?)?.toDouble() ?? 10,
        fade: (j['fade'] as num?)?.toDouble() ?? 1,
        speed: (j['sx'] as num?)?.toInt() ?? 128,
        intensity: (j['ix'] as num?)?.toInt() ?? 128,
        palette: (j['pal'] as num?)?.toInt() ?? 0,
        brightness: (j['bri'] as num?)?.toInt() ?? 200,
        color: ((j['col'] as List?) ?? const [255, 120, 30]).map((e) => (e as num).toInt()).toList(),
      );
}

class Show {
  static const int maxSteps = 40;

  /// Presets used on the board: [playlistId] is the show itself, the steps
  /// are [playlistId] + 1 ... + n. Chosen high so they don't overwrite the
  /// user's own presets.
  static const int playlistId = 200;

  /// File on the ESP32 with the editable show (so any phone or PC can open
  /// and change it later).
  static const String fileName = '/pfshow.json';

  String name;
  List<ShowStep> steps;

  Show({this.name = 'Pixel Fox show', List<ShowStep>? steps}) : steps = steps ?? [];

  double get totalSeconds => steps.fold(0.0, (a, s) => a + s.seconds);

  String encode() => jsonEncode({'v': 1, 'name': name, 'steps': [for (final s in steps) s.toJson()]});

  static Show decode(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    return Show(
      name: j['name'] as String? ?? 'Pixel Fox show',
      steps: [
        for (final s in (j['steps'] as List? ?? const [])) ShowStep.fromJson(s as Map<String, dynamic>)
      ],
    );
  }

  static int _clamp(num v, int lo, int hi) => v.round().clamp(lo, hi);

  /// WLED JSON-API bodies (POST /json/state) that store the show on the
  /// board, in order: one preset per step, then the looping playlist.
  /// With [startAtBoot] the board starts the show when it powers on.
  List<Map<String, dynamic>> wledPresets({bool startAtBoot = true}) {
    final n = steps.length.clamp(0, maxSteps);
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < n; i++) {
      final s = steps[i];
      out.add({
        'psave': playlistId + 1 + i,
        'n': 'PF ${i + 1}: ${s.fxName}',
        'o': true, // store exactly this call, right away
        'on': true,
        'bri': _clamp(s.brightness, 1, 255),
        'seg': [
          {
            'id': 0,
            'fx': s.fx,
            'sx': _clamp(s.speed, 0, 255),
            'ix': _clamp(s.intensity, 0, 255),
            'pal': s.palette,
            'col': [s.color.map((c) => _clamp(c, 0, 255)).toList()],
          }
        ],
      });
    }
    out.add({
      'psave': playlistId,
      'n': name.isEmpty ? 'Pixel Fox show' : name,
      'o': true,
      'on': true,
      'playlist': {
        'ps': [for (var i = 0; i < n; i++) playlistId + 1 + i],
        // WLED counts in tenths of a second.
        'dur': [for (var i = 0; i < n; i++) _clamp(steps[i].seconds * 10, 10, 65000)],
        'transition': [for (var i = 0; i < n; i++) _clamp(steps[i].fade * 10, 0, 650)],
        'repeat': 0, // forever
        'end': 0,
      },
      if (startAtBoot) 'bootps': playlistId,
    });
    return out;
  }

  /// Presets left over from a longer, older show (to delete them).
  static List<int> staleIds(int oldCount, int newCount) =>
      [for (var i = newCount; i < oldCount; i++) playlistId + 1 + i];
}
