import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pixelfox_core/pixelfox_core.dart';

import '../strings.dart';
import 'effects.dart';
import 'udp_stub.dart' if (dart.library.io) 'udp_io.dart';

/// What the sign told us about itself (GET /json/info).
class WledInfo {
  final String name;
  final String version;
  final int ledCount;
  final String arch;
  final bool is2D;

  WledInfo(this.name, this.version, this.ledCount, this.arch, this.is2D);

  /// Same sign with the real number of LEDs on the strip.
  WledInfo withLedCount(int count) => WledInfo(name, version, count, arch, is2D);

  /// LEDs on the strip from /json/cfg (sum of the LED outputs), or null.
  /// With a 2D map WLED's info says width x height of the map grid (e.g.
  /// 1000) instead of the LEDs really wired (e.g. 190).
  static int? stripLengthFromCfg(Map<String, dynamic> cfg) {
    final led = (cfg['hw'] as Map?)?['led'] as Map?;
    final ins = led?['ins'];
    if (ins is List && ins.isNotEmpty) {
      var n = 0;
      for (final o in ins) {
        n += ((o as Map?)?['len'] as num?)?.toInt() ?? 0;
      }
      if (n > 0) return n;
    }
    final total = (led?['total'] as num?)?.toInt();
    return total != null && total > 0 ? total : null;
  }

  factory WledInfo.fromJson(Map<String, dynamic> j) {
    final leds = (j['leds'] as Map?) ?? const {};
    return WledInfo(
      j['name'] as String? ?? 'WLED',
      j['ver'] as String? ?? '?',
      (leds['count'] as num?)?.toInt() ?? 0,
      j['arch'] as String? ?? '?',
      leds['matrix'] != null,
    );
  }
}

/// Talks to stock WLED (0.14 / 0.15). No custom firmware needed.
///
/// - JSON API over HTTP for info, settings and file upload.
/// - DDP over UDP (port 4048) for the scan frames.
/// The ESP32 hotspot address is 4.3.2.1 by default.
class WledClient {
  final String host;
  final UdpSender _udp = UdpSender();
  Timer? _keepAlive;
  int _liveGen = 0;
  int _seq = 1;

  WledClient(this.host);

  static bool get canStream => udpSupported;

  /// How far the clock is moved back to make WLED work out the sunset again.
  static const _clockNudgeSeconds = 120;

  Uri _u(String path) => Uri.parse('http://$host$path');

  Future<WledInfo> info() async {
    final r = await http.get(_u('/json/info')).timeout(const Duration(seconds: 4));
    if (r.statusCode != 200) throw Exception('WLED answered ${r.statusCode}');
    final info = WledInfo.fromJson(jsonDecode(r.body) as Map<String, dynamic>);
    if (!info.is2D) return info;
    try {
      final c = await http.get(_u('/json/cfg')).timeout(const Duration(seconds: 4));
      final j = c.statusCode == 200 ? jsonDecode(c.body) : null;
      final n = j is Map<String, dynamic> ? WledInfo.stripLengthFromCfg(j) : null;
      return n == null ? info : info.withLedCount(n);
    } on Exception {
      return info;
    }
  }

  /// The whole /json/info answer (for the health check).
  Future<Map<String, dynamic>> infoJson() async {
    final r = await http.get(_u('/json/info')).timeout(const Duration(seconds: 4));
    if (r.statusCode != 200) throw Exception('WLED answered ${r.statusCode}');
    final j = jsonDecode(r.body);
    if (j is! Map<String, dynamic>) throw const FormatException('json/info');
    return j;
  }

  /// Shows one frame and keeps re-sending it, because WLED drops back to
  /// its own effect when live data stops for ~2.5 s.
  Future<void> show(Uint8List rgb) async {
    _keepAlive?.cancel();
    _keepAlive = null;
    final gen = ++_liveGen;
    await _push(rgb);
    // A newer show() or a release() came while this frame was sent.
    if (gen != _liveGen) return;
    _keepAlive = Timer.periodic(const Duration(milliseconds: 900), (_) => _push(rgb));
  }

  Future<void> _push(Uint8List rgb) async {
    _seq = _seq % 15 + 1;
    await _udp.send(host, Ddp.port, Ddp.packets(rgb, sequence: _seq));
  }

  /// Sends one frame of an animation (no keep-alive: the next frame
  /// follows within a few ms).
  Future<void> stream(Uint8List rgb) {
    _liveGen++;
    _keepAlive?.cancel();
    _keepAlive = null;
    return _push(rgb);
  }

  /// Downloads /ledmap.json from the board (null when there is none or
  /// it was wiped).
  Future<String?> ledmap() async {
    final r = await http.get(_u('/ledmap.json')).timeout(const Duration(seconds: 6));
    if (r.statusCode != 200 || !r.body.contains('map')) return null;
    try {
      final j = jsonDecode(r.body);
      if (j is! Map || j['map'] is! List || (j['map'] as List).isEmpty) return null;
    } catch (_) {
      return null;
    }
    return r.body;
  }

  /// Makes live (DDP) pixels land on the physical LED number.
  ///
  /// WLED's default "Respect LED maps" option sends live pixels through
  /// ledmap.json. Once a 2D map is on the board, pixel 5 of our frame then
  /// lands on grid cell 5 (mostly empty), so the scan finds only a few
  /// LEDs and the Pixel Fox effects show nothing. We always send LEDs in
  /// strip order, so this must be off.
  Future<void> prepareLive() async {
    final r = await http
        .post(_u('/json/cfg'), headers: {'Content-Type': 'application/json'}, body: '{"if":{"live":{"rlm":false}}}')
        .timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) throw Exception('Settings failed (${r.statusCode})');
  }

  /// Removes the scanned map and the 2D matrix so the sign is back to a
  /// plain strip, without reflashing. The board restarts.
  Future<void> wipeMap() async {
    release();
    // An empty map = no mapping (WLED has no plain "delete file" call).
    await _retry(() => uploadLedmap('{"n":"empty","map":[]}'));
    // 2D off (same as Config > 2D Configuration > 1D). WLED rebuilds its
    // segments before it answers, which can take a while: a slow answer
    // is fine, the check below says whether it worked.
    try {
      final r = await http
          .post(_u('/settings/2D'), headers: {'Content-Type': 'application/x-www-form-urlencoded'}, body: 'SOMP=0')
          .timeout(const Duration(seconds: 15));
      if (r.statusCode == 401) {
        throw Exception(
          _es
              ? 'El letrero tiene PIN de ajustes: desbloquéalo en WLED (Config → Security).'
              : 'The sign has a settings PIN: unlock it in WLED (Config → Security).',
        );
      }
    } on TimeoutException {
      // Checked below.
    } on http.ClientException {
      // The board dropped the answer while rebuilding: checked below.
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    final still2D = await _retry(() async => (await info()).is2D);
    if (still2D) {
      throw Exception(
        _es
            ? 'El mapa no se pudo borrar. Abre WLED → Config → 2D Configuration, elige 1D y guarda.'
            : 'The map could not be deleted. Open WLED → Config → 2D Configuration, pick 1D and save.',
      );
    }
    await reboot();
  }

  static bool get _es => S.lang.value == 'es';

  /// One more try after a short pause (the hotspot drops a request now
  /// and then, mostly right after a settings change).
  static Future<T> _retry<T>(Future<T> Function() job) async {
    try {
      return await job();
    } on Exception {
      await Future<void>.delayed(const Duration(seconds: 2));
      return job();
    }
  }

  /// Stops live mode; WLED goes back to its normal effect.
  void release() {
    _liveGen++;
    _keepAlive?.cancel();
    _keepAlive = null;
  }

  /// Uploads ledmap.json to the ESP32 file system.
  Future<void> uploadLedmap(String json, {String fileName = '/ledmap.json'}) async {
    final req = http.MultipartRequest('POST', _u('/upload'))
      ..files.add(http.MultipartFile.fromBytes('data', utf8.encode(json), filename: fileName));
    final r = await req.send().timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) throw Exception('Upload failed (${r.statusCode})');
  }

  /// Uploads any file to the ESP32 file system.
  Future<void> uploadFile(Uint8List bytes, String fileName, {Duration timeout = const Duration(seconds: 60)}) async {
    final req = http.MultipartRequest('POST', _u('/upload'))
      ..files.add(http.MultipartFile.fromBytes('data', bytes, filename: fileName));
    final r = await req.send().timeout(timeout);
    if (r.statusCode != 200) throw Exception('Upload failed (${r.statusCode})');
  }

  /// A file from the ESP32 file system (null when it is not there).
  Future<Uint8List?> file(String path) async {
    final r = await http.get(_u(path)).timeout(const Duration(seconds: 20));
    return r.statusCode == 200 ? r.bodyBytes : null;
  }

  /// The board's file list (WLED file editor), or null when the board
  /// doesn't give one.
  Future<List<Map<String, dynamic>>?> listFiles() async {
    try {
      final r = await http.get(_u('/edit?list=/')).timeout(const Duration(seconds: 6));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body);
      return j is List
          ? [
              for (final e in j)
                if (e is Map) e.cast<String, dynamic>(),
            ]
          : null;
    } on FormatException {
      return null;
    } on TimeoutException {
      return null;
    }
  }

  /// Name of the board's own hotspot and of the shop Wi-Fi it joins
  /// (empty when not set). Passwords are never readable.
  Future<({String hotspot, String shop})> wifiNames() async {
    final r = await http.get(_u('/json/cfg')).timeout(const Duration(seconds: 6));
    if (r.statusCode != 200) throw Exception('WLED answered ${r.statusCode}');
    final j = jsonDecode(r.body);
    String ssid(Object? m) => m is Map && m['ssid'] is String ? m['ssid'] as String : '';
    final ap = j is Map ? ssid(j['ap']) : '';
    final ins = j is Map && j['nw'] is Map ? (j['nw'] as Map)['ins'] : null;
    final shop = ins is List && ins.isNotEmpty ? ssid(ins.first) : '';
    return (hotspot: ap, shop: shop);
  }

  /// The board's cfg.json as JSON.
  Future<Map<String, dynamic>> config() async {
    final r = await http.get(_u('/json/cfg')).timeout(const Duration(seconds: 6));
    if (r.statusCode != 200) throw Exception('WLED answered ${r.statusCode}');
    final j = jsonDecode(r.body);
    if (j is! Map<String, dynamic>) throw const FormatException('cfg.json');
    return j;
  }

  Future<void> _postConfig(Map<String, dynamic> body) async {
    final r = await http
        .post(_u('/json/cfg'), headers: {'Content-Type': 'application/json'}, body: jsonEncode(body))
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) throw Exception('Settings failed (${r.statusCode})');
  }

  /// Writes part of cfg.json (e.g. the sync settings from sign_sync.dart).
  Future<void> setConfig(Map<String, dynamic> part) => _postConfig(part);

  /// Gives the board the phone's time. Without internet it has no other
  /// clock, and the schedule needs it. When the board runs on UTC plus an
  /// offset (how the schedule sets it), the offset follows the phone, so
  /// daylight saving time changes are picked up at the next connection.
  Future<void> syncClock({DateTime? now}) async {
    final t = now ?? DateTime.now();
    await _state({'time': t.millisecondsSinceEpoch ~/ 1000});
    final ntp = ((await config())['if'] as Map?)?['ntp'] as Map?;
    final offset = t.timeZoneOffset.inSeconds;
    // Only boards the schedule set up (place saved, tz 0): a plain WLED
    // board keeps its own time zone.
    final placed = ntp != null && ((ntp['lt'] as num?) ?? 0) != 0 && ((ntp['ln'] as num?) ?? 0) != 0;
    if (placed && (ntp['tz'] as num?)?.toInt() == 0 && (ntp['offset'] as num?)?.toInt() != offset) {
      await _postConfig({
        'if': {
          'ntp': {'offset': offset},
        },
      });
      await _setClockAndSunset(t);
    }
  }

  /// WLED works out today's sunset only when its clock moves by a minute
  /// or more (or at midnight), so after changing the place or the offset
  /// the clock is set a little back, then to the right time.
  Future<void> _setClockAndSunset(DateTime t) async {
    final s = t.millisecondsSinceEpoch ~/ 1000;
    await _state({'time': s - _clockNudgeSeconds});
    await _state({'time': s});
  }

  /// Stores the schedule in the board's timers, with the place (sunset)
  /// and the phone's time offset. The off preset is written first.
  Future<void> saveSchedule(SignSchedule s, Place place, {DateTime? now}) async {
    final t = now ?? DateTime.now();
    if (s.enabled && s.offEnabled) {
      // Saving an API preset also runs it (the sign goes dark), so the
      // power is put back whatever happens.
      final was = await power();
      try {
        await _state(offPresetJson());
        await Future<void>.delayed(const Duration(milliseconds: 400));
      } finally {
        await _state({'on': was.on});
      }
    }
    await _postConfig(s.locationJson(lat: place.lat, lon: place.lon, utcOffset: t.timeZoneOffset));
    // Clock first (WLED works out the sunset for the new place), timers
    // after, so moving the clock can't fire the new timers.
    await _setClockAndSunset(t);
    await _postConfig(s.clearedTimersJson());
    await _postConfig(s.timersJson());
  }

  /// Pixel Fox settings from the firmware (textFrom, studioFx, ...).
  Future<Map<String, dynamic>> pixelFoxConfig() async {
    final r = await http.get(_u('/json/cfg')).timeout(const Duration(seconds: 6));
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    return ((j['um'] as Map?)?['PixelFox'] as Map?)?.cast<String, dynamic>() ?? const {};
  }

  /// Stores where the text starts (PixelFox:textFrom).
  Future<void> setTextFrom(int led) async {
    final r = await http
        .post(
          _u('/json/cfg'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'um': {
              'PixelFox': {'textFrom': led},
            },
          }),
        )
        .timeout(const Duration(seconds: 6));
    if (r.statusCode != 200) throw Exception('Settings failed (${r.statusCode})');
  }

  /// Longer than the firmware's 300 ms before it unloads a stopped show.
  static const _showStopWait = Duration(milliseconds: 600);

  /// Studio preset: plays /pfstudio.bin, also after a power cut.
  static const int studioPreset = 199;

  /// Sends a studio show (/pfstudio.bin), stores it as the boot preset and
  /// starts it. [fx] = WLED number of "PF Studio show".
  Future<void> sendStudio(Uint8List show, int fx, {void Function(String)? onStep}) async {
    release();
    // Stop the show first: the board closes /pfstudio.bin when the show stops
    // (firmware 0.38), so the upload doesn't rewrite a file it is reading.
    // No fade ('tt': 0): during a transition WLED keeps running the old
    // effect, so the show would stay open through the upload. Dark while
    // the file goes up.
    await _state({
      'on': true,
      'tt': 0,
      'seg': [
        {
          'id': 0,
          'fx': 0,
          'col': [
            [0, 0, 0],
          ],
        },
      ],
    });
    await Future<void>.delayed(_showStopWait);
    onStep?.call('upload');
    try {
      await uploadFile(show, '/pfstudio.bin');
    } on Object {
      // Upload failed: the old show (still on the board) plays again.
      await playStudioShow().catchError((Object _) {});
      rethrow;
    }
    onStep?.call('preset');
    await _state({
      'psave': studioPreset,
      'n': 'Pixel Fox Studio',
      'o': true,
      'on': true,
      'seg': [
        // Full opacity: a dimmed preview in Mi show must not dim the show.
        {'id': 0, 'fx': fx, 'sx': 128, 'bri': 255},
      ],
      'bootps': studioPreset,
    });
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await _state({'ps': studioPreset});
  }

  /// Plays the saved Studio show again (after "Probar en el letrero").
  Future<void> playStudioShow() => _state({'ps': studioPreset});

  /// Effect number of "PF Studio show" on this board, or null when the
  /// firmware has none (older than 0.10).
  Future<int?> studioFxId() async {
    final fx = ((await pixelFoxConfig())['studioFx'] as num?)?.toInt() ?? 255;
    if (fx != 255) return fx;
    final st = (await effects()).where((e) => e.name == 'PF Studio show');
    return st.isEmpty ? null : st.first.id;
  }

  /// The state that saves preset [studioPreset] again with effect [fx],
  /// or null when it is fine or missing. Effect numbers moved with WLED 16
  /// (PF Studio show is no longer 207), so a preset saved by an older
  /// version would start the wrong effect at power on.
  static Map<String, dynamic>? studioPresetRepair(Map<String, dynamic> presets, int fx) {
    final p = presets['$studioPreset'];
    if (p is! Map) return null;
    final seg = p['seg'];
    final first = seg is List && seg.isNotEmpty && seg.first is Map ? seg.first as Map : null;
    final saved = (first?['fx'] as num?)?.toInt();
    if (saved == null || saved == fx) return null;
    return {
      'psave': studioPreset,
      'n': 'Pixel Fox Studio',
      'o': true,
      'on': true,
      'seg': [
        {'id': 0, 'fx': fx, 'sx': 128},
      ],
      'bootps': studioPreset,
    };
  }

  /// Fixes the power-on show preset after a firmware update changed the
  /// effect numbers. True when it had to be fixed.
  Future<bool> repairStudioPreset() async {
    final fx = await studioFxId();
    if (fx == null) return false;
    final body = studioPresetRepair(await presets(), fx);
    if (body == null) return false;
    await _state(body);
    return true;
  }

  /// Turns the strip into one W x H matrix panel so 2D effects use the map.
  /// [panel]: WLED's panel settings of a board that is one matrix, so its
  /// 2D page shows the real wiring (the ledmap still decides every LED).
  Future<void> setMatrix(int width, int height, {Map<String, dynamic>? panel}) async {
    final body = jsonEncode({
      'hw': {
        'led': {
          'matrix': {
            'mpc': 1,
            'panels': [
              panel ?? {'b': false, 'r': false, 'v': false, 's': false, 'x': 0, 'y': 0, 'w': width, 'h': height},
            ],
          },
        },
      },
    });
    final r = await http
        .post(_u('/json/cfg'), headers: {'Content-Type': 'application/json'}, body: body)
        .timeout(const Duration(seconds: 6));
    if (r.statusCode != 200) throw Exception('Settings failed (${r.statusCode})');
  }

  /// All effects with their 2D / audio flags.
  Future<List<WledEffect>> effects() async {
    final names = await http.get(_u('/json/effects')).timeout(const Duration(seconds: 5));
    final data = await http.get(_u('/json/fxdata')).timeout(const Duration(seconds: 5));
    return WledEffect.fromLists(
      jsonDecode(names.body) as List,
      data.statusCode == 200 ? jsonDecode(data.body) as List : const [],
    );
  }

  Future<List<String>> palettes() async {
    final r = await http.get(_u('/json/palettes')).timeout(const Duration(seconds: 5));
    return (jsonDecode(r.body) as List).map((e) => '$e').toList();
  }

  /// Shows [text] with WLED's Scrolling Text on segment 0. When [saveAs]
  /// is given it is also stored as a preset with that name (a button for
  /// the client remote); returns the preset number, or null.
  Future<int?> showText(String text, {int speed = 128, int size = 3, int rgb = 0xFFFFFF, String? saveAs}) async {
    final fx = (await effects()).where((e) => e.name == scrollingTextEffect).firstOrNull;
    if (fx == null) throw Exception('This WLED has no $scrollingTextEffect effect');
    release();
    await _state(liveTextState(fxId: fx.id, text: text, speed: speed, size: size, rgb: rgb));
    if (saveAs == null) return null;
    // A failed read must not look like "no presets" (it would overwrite 1).
    final r = await http.get(_u('/presets.json')).timeout(const Duration(seconds: 6));
    if (r.statusCode != 200) throw Exception('Could not read the presets (${r.statusCode})');
    final all = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
    if (all is! Map<String, dynamic>) throw const FormatException('presets.json');
    final id = freePresetId(all);
    if (id == null) throw Exception('No free preset left (1-198)');
    // Without "o" WLED saves what is showing now.
    await _state({'psave': id, 'n': saveAs, 'ib': true, 'sb': true});
    return id;
  }

  /// Changes the running effect on every segment.
  /// Sets segment 0 exactly as given (every key is sent), e.g. a PF effect
  /// with all its options so nothing is left from the effect before.
  Future<void> setSegment(Map<String, dynamic> seg) async {
    release(); // leave live mode so WLED shows its own effect
    await http
        .post(
          _u('/json/state'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'on': true,
            'seg': [seg],
          }),
        )
        .timeout(const Duration(seconds: 4));
  }

  Future<void> setEffect({
    int? fx,
    int? speed,
    int? intensity,
    int? palette,
    int? brightness,
    List<int>? color,
    bool on = true,
  }) async {
    release(); // leave live mode so WLED shows its own effect
    final seg = <String, dynamic>{
      'fx': ?fx,
      'sx': ?speed,
      'ix': ?intensity,
      'pal': ?palette,
      if (color != null) 'col': [color],
    };
    final body = jsonEncode({
      'on': on,
      'bri': ?brightness,
      'seg': [seg],
    });
    await http
        .post(_u('/json/state'), headers: {'Content-Type': 'application/json'}, body: body)
        .timeout(const Duration(seconds: 4));
  }

  /// Makes segment 0 cover the whole W x H grid and removes the others.
  /// After a new map the old segment can be smaller than the new grid, and
  /// the uncovered part of the sign (e.g. the text) stays frozen.
  Future<void> fullSegment(int width, int height) async {
    final body = jsonEncode({
      'seg': [
        {'id': 0, 'start': 0, 'stop': width, 'startY': 0, 'stopY': height},
        for (var i = 1; i < 16; i++) {'id': i, 'stop': 0},
      ],
    });
    final r = await http
        .post(_u('/json/state'), headers: {'Content-Type': 'application/json'}, body: body)
        .timeout(const Duration(seconds: 4));
    if (r.statusCode != 200) throw Exception('Segment failed (${r.statusCode})');
  }

  Future<void> _state(Map<String, dynamic> body) async {
    final r = await http
        .post(_u('/json/state'), headers: {'Content-Type': 'application/json'}, body: jsonEncode(body))
        .timeout(const Duration(seconds: 6));
    if (r.statusCode != 200) throw Exception('WLED answered ${r.statusCode}');
  }

  /// The show saved on the board (null when there is none yet).
  Future<Show?> loadShow() async {
    final r = await http.get(_u(Show.fileName)).timeout(const Duration(seconds: 6));
    if (r.statusCode != 200) return null;
    try {
      return Show.decode(r.body);
    } catch (_) {
      return null;
    }
  }

  /// Stores the show on the board as WLED presets + a looping playlist
  /// (so it plays without the phone, also after a power cut) and keeps the
  /// editable copy in /pfshow.json. The show starts right away.
  /// [onStep] reports progress (done, total).
  Future<void> saveShow(
    Show show, {
    int oldStepCount = 0,
    bool startAtBoot = true,
    void Function(int, int)? onStep,
  }) async {
    release();
    final calls = show.wledPresets(startAtBoot: startAtBoot);
    final stale = Show.staleIds(oldStepCount, show.steps.length);
    final total = calls.length + stale.length + 1;
    var done = 0;
    for (final id in stale) {
      await _state({'pdel': id});
      onStep?.call(++done, total);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    for (final c in calls) {
      await _state(c);
      onStep?.call(++done, total);
      // WLED writes presets.json one at a time; give it a moment.
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    await uploadLedmap(show.encode(), fileName: Show.fileName);
    onStep?.call(++done, total);
  }

  /// Starts the saved show (the playlist preset).
  Future<void> playShow() => _state({'ps': Show.playlistId});

  /// Shows one step live (for trying it while editing).
  Future<void> previewStep(ShowStep s) => setEffect(
    fx: s.fx,
    speed: s.speed,
    intensity: s.intensity,
    palette: s.palette,
    brightness: s.brightness,
    color: s.color,
  );

  /// Client mode setup on the sign: null when there is none (no file, or
  /// the "off" marker `{}`). Throws when the sign can't be read or the file
  /// is broken, so callers never open the installer screens by mistake.
  Future<ClientSetup?> clientSetup() async {
    final r = await http.get(_u(ClientSetup.fileName)).timeout(const Duration(seconds: 6));
    if (r.statusCode == 404) return null;
    if (r.statusCode != 200) throw Exception('WLED answered ${r.statusCode}');
    final text = utf8.decode(r.bodyBytes, allowMalformed: true).trim();
    if (text.isEmpty || text == '{}') return null;
    final c = ClientSetup.decode(text);
    if (!c.hasPin) throw const FormatException('Broken client mode file');
    return c;
  }

  /// Stores the client setup; [setup] null turns client mode off.
  Future<void> saveClientSetup(ClientSetup? setup) =>
      uploadFile(utf8.encode(setup?.encode() ?? '{}'), ClientSetup.fileName, timeout: const Duration(seconds: 15));

  /// WLED presets (presets.json), empty when there are none.
  Future<Map<String, dynamic>> presets() async {
    final r = await http.get(_u('/presets.json')).timeout(const Duration(seconds: 6));
    if (r.statusCode != 200) return const {};
    final j = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
    return j is Map ? j.cast<String, dynamic>() : const {};
  }

  /// On/off and brightness right now.
  Future<({bool on, int brightness})> power() async {
    final r = await http.get(_u('/json/state')).timeout(const Duration(seconds: 4));
    if (r.statusCode != 200) throw Exception('WLED answered ${r.statusCode}');
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    return (on: j['on'] == true, brightness: (j['bri'] as num?)?.toInt() ?? 128);
  }

  /// What the sign shows now, as a state that [restoreState] puts back:
  /// power, brightness, each segment's effect and colours, and the
  /// playlist or preset that was playing.
  Future<Map<String, dynamic>> stateSnapshot() async {
    final r = await http.get(_u('/json/state')).timeout(const Duration(seconds: 4));
    if (r.statusCode != 200) throw Exception('WLED answered ${r.statusCode}');
    final j = jsonDecode(r.body);
    if (j is! Map) return const {};
    // While a playlist runs, "ps" is only its current step.
    final pl = (j['pl'] as num?)?.toInt() ?? -1;
    final ps = (j['ps'] as num?)?.toInt() ?? -1;
    return {
      'on': j['on'] == true,
      'bri': (j['bri'] as num?)?.toInt() ?? 128,
      'seg': [
        for (final g in (j['seg'] as List?) ?? const [])
          if (g is Map)
            {
              for (final k in const ['id', 'fx', 'col', 'pal', 'sx', 'ix', 'c1', 'c2', 'c3', 'o1', 'o2', 'o3'])
                if (g.containsKey(k)) k: g[k],
            },
      ],
      if (pl > 0) 'ps': pl else if (ps > 0) 'ps': ps,
    };
  }

  /// Puts back a [stateSnapshot]: the look first, then the show.
  Future<void> restoreState(Map<String, dynamic> snapshot) async {
    release();
    if (snapshot.isEmpty) return;
    final show = snapshot['ps'];
    await _state({...snapshot}..remove('ps'));
    if (show is int && show > 0) await _state({'ps': show});
  }

  /// Whole sign in one colour through the normal settings (no live data,
  /// so it works even where the live stream does not get through).
  Future<void> solidColour(int r, int g, int b) {
    release();
    return _state({
      'on': true,
      'bri': 255,
      'seg': {
        'fx': 0,
        'col': [
          [r, g, b],
        ],
      },
    });
  }

  Future<void> setPower(bool on) {
    release();
    return _state({'on': on});
  }

  Future<void> setBrightness(int brightness) => _state({'on': true, 'bri': brightness.clamp(1, 255)});

  /// Starts a saved preset (or playlist).
  Future<void> playPreset(int id) {
    release();
    return _state({'on': true, 'ps': id});
  }

  /// WLED reads ledmap.json at boot.
  Future<void> reboot() async {
    try {
      await http
          .post(_u('/json/state'), headers: {'Content-Type': 'application/json'}, body: '{"rb":true}')
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      // The board restarts before answering; that's fine.
    }
  }

  void close() {
    release();
    _udp.close();
  }
}
