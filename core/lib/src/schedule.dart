import 'dart:math' as math;

/// Preset the schedule uses to switch the sign off (an API preset with
/// only {"on": false}). Presets 199 and 200 are the Studio show and the
/// timeline show; 250 is the last regular WLED preset.
const offPresetId = 250;

/// Every day, Monday (bit 0) to Sunday (bit 6), as WLED stores it.
const allDays = 127;

/// WLED keeps 8 timers at fixed times plus sunrise and sunset.
const _regularTimers = 8;

/// The sunset offset WLED can store (minutes before or after).
const _maxSunsetOffset = 59;

/// WLED's "hour" value that marks the sunrise and sunset timers.
const _sunHour = 255;

/// The API preset that switches the sign off.
Map<String, dynamic> offPresetJson() => {'psave': offPresetId, 'n': 'Apagar (horario)', 'o': true, 'on': false};

class Place {
  final String name;
  final double lat;
  final double lon;
  const Place(this.name, this.lat, this.lon);
}

const iquique = Place('Iquique', -20.2307, -70.1357);

/// Cities to pick from, so the sunset is right without typing coordinates.
const chileanPlaces = [
  Place('Arica', -18.4783, -70.3126),
  iquique,
  Place('Antofagasta', -23.6509, -70.3975),
  Place('Calama', -22.4544, -68.9294),
  Place('Copiapó', -27.3668, -70.3323),
  Place('La Serena', -29.9027, -71.2520),
  Place('Valparaíso', -33.0472, -71.6127),
  Place('Santiago', -33.4489, -70.6693),
  Place('Rancagua', -34.1708, -70.7444),
  Place('Talca', -35.4264, -71.6554),
  Place('Concepción', -36.8270, -73.0503),
  Place('Temuco', -38.7359, -72.5904),
  Place('Puerto Montt', -41.4693, -72.9424),
  Place('Punta Arenas', -53.1638, -70.9171),
];

enum ScheduleStart { sunset, time }

/// When the sign turns on and off by itself. Stored in the board's WLED
/// timers, so it works without a phone (the board needs the time: the app
/// sends it at every connection; WLED keeps it while powered).
class SignSchedule {
  final bool enabled;
  final ScheduleStart onAt;

  /// Minutes after (positive) or before sunset.
  final int sunsetOffsetMin;

  /// Minutes after midnight, for [ScheduleStart.time].
  final int onMinutes;

  /// The preset to start (199 Studio show, 200 timeline show, or any).
  final int onPreset;
  final bool offEnabled;
  final int offMinutes;

  /// Monday = 1, Tuesday = 2 ... Sunday = 64.
  final int days;

  const SignSchedule({
    this.enabled = true,
    this.onAt = ScheduleStart.sunset,
    this.sunsetOffsetMin = 0,
    this.onMinutes = 19 * 60,
    this.onPreset = 200,
    this.offEnabled = false,
    this.offMinutes = 23 * 60,
    this.days = allDays,
  });

  SignSchedule copyWith({
    bool? enabled,
    ScheduleStart? onAt,
    int? sunsetOffsetMin,
    int? onMinutes,
    int? onPreset,
    bool? offEnabled,
    int? offMinutes,
    int? days,
  }) =>
      SignSchedule(
        enabled: enabled ?? this.enabled,
        onAt: onAt ?? this.onAt,
        sunsetOffsetMin: sunsetOffsetMin ?? this.sunsetOffsetMin,
        onMinutes: onMinutes ?? this.onMinutes,
        onPreset: onPreset ?? this.onPreset,
        offEnabled: offEnabled ?? this.offEnabled,
        offMinutes: offMinutes ?? this.offMinutes,
        days: days ?? this.days,
      );

  static Map<String, dynamic> _timer({
    bool on = false,
    int hour = 0,
    int minute = 0,
    int macro = 0,
    int dow = allDays,
    bool dated = true,
  }) =>
      {
        'en': on ? 1 : 0,
        'hour': hour,
        'min': minute,
        'macro': macro,
        'dow': dow & allDays,
        if (dated) 'start': {'mon': 1, 'day': 1},
        if (dated) 'end': {'mon': 12, 'day': 31},
      };

  /// The `timers` part of WLED's cfg.json, all 10 slots, so no old timer
  /// is left behind.
  Map<String, dynamic> timersJson() {
    final fixedOn = enabled && onAt == ScheduleStart.time;
    final sunsetOn = enabled && onAt == ScheduleStart.sunset;
    final off = enabled && offEnabled;
    final ins = <Map<String, dynamic>>[
      _timer(on: fixedOn, hour: onMinutes ~/ 60, minute: onMinutes % 60, macro: fixedOn ? onPreset : 0, dow: days),
      _timer(on: off, hour: offMinutes ~/ 60, minute: offMinutes % 60, macro: off ? offPresetId : 0, dow: days),
      for (var i = 2; i < _regularTimers; i++) _timer(dow: 0),
      _timer(hour: _sunHour, dow: 0, dated: false), // sunrise: unused
      _timer(
        on: sunsetOn,
        hour: _sunHour,
        minute: sunsetOffsetMin.clamp(-_maxSunsetOffset, _maxSunsetOffset),
        macro: sunsetOn ? onPreset : 0,
        dow: days,
        dated: false,
      ),
    ];
    return {
      'timers': {'ins': ins}
    };
  }

  /// The same slots switched off with no days. WLED takes a timer's days
  /// and on/off only when the days byte (with the on bit) differs from the
  /// stored one, so this is sent first: after it every slot is stored as 0
  /// and any real days value (1 to 127) is new.
  Map<String, dynamic> clearedTimersJson() {
    final ins = (timersJson()['timers'] as Map)['ins'] as List<Map<String, dynamic>>;
    return {
      'timers': {
        'ins': [for (final t in ins) {...t, 'en': 0, 'dow': 0}]
      }
    };
  }

  /// Where the sign is (for the sunset) and the local time offset. WLED has
  /// no Chilean time zone, so it runs on UTC plus the phone's offset, which
  /// the app updates when daylight saving time changes.
  Map<String, dynamic> locationJson({required double lat, required double lon, required Duration utcOffset}) => {
        'if': {
          'ntp': {'lt': lat, 'ln': lon, 'tz': 0, 'offset': utcOffset.inSeconds}
        }
      };

  /// Reads the schedule from the board's cfg.json (what [timersJson] wrote).
  factory SignSchedule.fromCfg(Map<String, dynamic> cfg) {
    final ins = (cfg['timers'] as Map?)?['ins'];
    if (ins is! List || ins.isEmpty) return const SignSchedule(enabled: false);
    int v(Object? m, String k) => m is Map ? ((m[k] as num?)?.toInt() ?? 0) : 0;
    final regular = [for (final t in ins) if (v(t, 'hour') != _sunHour) t];
    final sun = [for (final t in ins) if (v(t, 'hour') == _sunHour) t];
    final sunset = sun.length > 1 ? sun[1] : null;
    final fixed = regular.isNotEmpty ? regular[0] : null;
    final off = regular.length > 1 ? regular[1] : null;
    final sunsetOn = v(sunset, 'en') == 1 && v(sunset, 'macro') > 0;
    final fixedOn = v(fixed, 'en') == 1 && v(fixed, 'macro') > 0;
    final offOn = v(off, 'en') == 1 && v(off, 'macro') == offPresetId;
    if (!sunsetOn && !fixedOn) return const SignSchedule(enabled: false);
    final on = sunsetOn ? sunset : fixed;
    return SignSchedule(
      onAt: sunsetOn ? ScheduleStart.sunset : ScheduleStart.time,
      sunsetOffsetMin: sunsetOn ? _signedOffset(v(sunset, 'min')) : 0,
      onMinutes: fixedOn ? v(fixed, 'hour') * 60 + v(fixed, 'min') : 19 * 60,
      onPreset: v(on, 'macro'),
      offEnabled: offOn,
      offMinutes: offOn ? v(off, 'hour') * 60 + v(off, 'min') : 23 * 60,
      days: v(on, 'dow') & allDays,
    );
  }
}

/// Older firmware reports the sunset offset as an unsigned byte.
int _signedOffset(int m) => (m > 127 ? m - 256 : m).clamp(-_maxSunsetOffset, _maxSunsetOffset);

/// Sunset in UTC for [day] at [lat], [lon] (null when the sun doesn't set
/// that day). Same sunrise equation WLED uses, so the app shows the time
/// the board will act on.
DateTime? sunsetUtc(DateTime day, double lat, double lon) {
  const zenith = 90.833 * math.pi / 180;
  double rad(double d) => d * math.pi / 180;
  double deg(double r) => r * 180 / math.pi;
  final n = day.difference(DateTime.utc(day.year)).inDays + 1;
  final lngHour = lon / 15;
  final t = n + ((18 - lngHour) / 24);
  final m = 0.9856 * t - 3.289;
  var l = m + 1.916 * math.sin(rad(m)) + 0.020 * math.sin(rad(2 * m)) + 282.634;
  l = (l % 360 + 360) % 360;
  var ra = deg(math.atan(0.91764 * math.tan(rad(l))));
  ra = (ra % 360 + 360) % 360;
  ra += (l / 90).floor() * 90 - (ra / 90).floor() * 90;
  ra /= 15;
  final sinDec = 0.39782 * math.sin(rad(l));
  final cosDec = math.cos(math.asin(sinDec));
  final cosH = (math.cos(zenith) - sinDec * math.sin(rad(lat))) / (cosDec * math.cos(rad(lat)));
  if (cosH > 1 || cosH < -1) return null;
  final h = deg(math.acos(cosH)) / 15;
  final localT = h + ra - 0.06571 * t - 6.622;
  // Local solar time of that day, then to UTC; past midnight UTC (west of
  // Greenwich, e.g. Punta Arenas in summer) it is the next UTC day.
  final ut = (localT % 24 + 24) % 24 - lngHour;
  final minutes = (ut * 60).round();
  return DateTime.utc(day.year, day.month, day.day).add(Duration(minutes: minutes));
}
