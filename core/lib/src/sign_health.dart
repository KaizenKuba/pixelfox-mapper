/// "Salud del letrero": reads WLED's /json/info and says in plain words
/// what is fine and what needs a look (Wi-Fi, power limit, memory,
/// storage, restarts, speed, firmware, clock).
library;

enum HealthLevel { ok, info, warn, bad }

class HealthCheck {
  final HealthLevel level;
  final String titleEs;
  final String titleEn;
  final String detailEs;
  final String detailEn;

  const HealthCheck(this.level, this.titleEs, this.titleEn, this.detailEs, this.detailEn);

  String title(bool es) => es ? titleEs : titleEn;
  String detail(bool es) => es ? detailEs : detailEn;
}

/// Wi-Fi signal (WLED's 0-100 %) below which the remote control drops.
const weakSignal = 50;
const badSignal = 25;

/// Free memory (bytes) where WLED starts to fail (web page, presets).
const lowHeap = 40000;
const criticalHeap = 20000;
const lowHeap8266 = 10000;
const criticalHeap8266 = 6000;

/// Uptime (seconds) that means the board restarted not long ago.
const recentRestart = 600;

/// Frames per second below which effects look jerky.
const slowFps = 15;

/// Share of the power limit at which WLED is already dimming the sign.
const powerLimitShare = 0.95;

/// The first year the board's clock can be right (before it, no time set).
const _firstValidYear = 2024;

class SignHealth {
  final List<HealthCheck> checks;

  const SignHealth(this.checks);

  HealthLevel get worst => checks.fold(HealthLevel.ok, (w, c) => c.level.index > w.index ? c.level : w);

  /// [latestPf] is the Pixel Fox firmware version the app ships with
  /// (e.g. "0.22"); null skips that comparison.
  factory SignHealth.fromInfo(Map<String, dynamic> info, {String? latestPf}) {
    final checks = <HealthCheck?>[
      _firmware(info, latestPf),
      _clock(info),
      _restarts(info),
      _lastRestart(info),
      _wifi(info),
      _power(info),
      _speed(info),
      _memory(info),
      _storage(info),
    ];
    return SignHealth([for (final c in checks) if (c != null) c]);
  }

  /// Plain text of every check, to send to whoever gives support.
  String report({required bool es, String name = ''}) {
    final b = StringBuffer(es ? 'Salud del letrero $name\n' : 'Sign health $name\n');
    for (final c in checks) {
      b.writeln('[${c.level.name.toUpperCase()}] ${c.title(es)}: ${c.detail(es)}');
    }
    return b.toString();
  }
}

int? _int(Object? v) => v is num ? v.toInt() : null;

Map<String, dynamic> _map(Object? v) => v is Map<String, dynamic> ? v : const {};

/// "0.15.0-pf0.21" -> (0, 21); null when it is not a Pixel Fox build.
(int, int)? pfVersion(String ver) {
  final m = RegExp(r'pf(\d+)\.(\d+)').firstMatch(ver);
  if (m == null) return null;
  return (int.parse(m.group(1)!), int.parse(m.group(2)!));
}

HealthCheck? _firmware(Map<String, dynamic> info, String? latestPf) {
  final ver = '${info['ver'] ?? ''}';
  if (ver.isEmpty) return null;
  final pf = pfVersion(ver);
  if (pf == null) {
    return HealthCheck(HealthLevel.info, 'Firmware', 'Firmware', 'WLED $ver sin Pixel Fox: faltan los efectos PF y el show del Estudio. Instala el firmware Pixel Fox (OTA).',
        'WLED $ver without Pixel Fox: no PF effects or Studio show. Install the Pixel Fox firmware (OTA).');
  }
  final latest = latestPf == null ? null : pfVersion('pf$latestPf');
  final older = latest != null && (pf.$1 < latest.$1 || (pf.$1 == latest.$1 && pf.$2 < latest.$2));
  if (older) {
    return HealthCheck(HealthLevel.info, 'Firmware', 'Firmware', 'Pixel Fox ${pf.$1}.${pf.$2}; hay una versión más nueva ($latestPf). Actualiza cuando puedas (OTA).',
        'Pixel Fox ${pf.$1}.${pf.$2}; a newer one exists ($latestPf). Update when you can (OTA).');
  }
  return HealthCheck(HealthLevel.ok, 'Firmware', 'Firmware', 'Pixel Fox ${pf.$1}.${pf.$2}', 'Pixel Fox ${pf.$1}.${pf.$2}');
}

HealthCheck? _clock(Map<String, dynamic> info) {
  final t = info['time'];
  if (t is! String || t.length < 4) return null;
  final year = int.tryParse(t.substring(0, 4)) ?? 0;
  if (year < _firstValidYear) {
    return const HealthCheck(HealthLevel.warn, 'Hora', 'Clock', 'La placa no tiene la hora: el horario no funcionará. Conéctate con la app (envía la hora) o pon un reloj DS3231.',
        'The board has no time: the schedule won\'t work. Connect with the app (it sends the time) or fit a DS3231 clock.');
  }
  return HealthCheck(HealthLevel.ok, 'Hora', 'Clock', t, t);
}

String _duration(int s, bool es) {
  final d = s ~/ 86400, h = (s % 86400) ~/ 3600, m = (s % 3600) ~/ 60;
  if (d > 0) return es ? '$d d $h h' : '$d d $h h';
  if (h > 0) return '$h h $m min';
  return '$m min';
}

HealthCheck? _restarts(Map<String, dynamic> info) {
  final up = _int(info['uptime']);
  if (up == null) return null;
  if (up < recentRestart) {
    return HealthCheck(HealthLevel.info, 'Encendido', 'Uptime', 'Encendido hace ${_duration(up, true)}. Si nadie lo apagó ni lo actualizó, puede ser un corte de luz o la fuente.',
        'On for ${_duration(up, false)}. If nobody switched it off or updated it, it may be a power cut or the power supply.');
  }
  return HealthCheck(HealthLevel.ok, 'Encendido', 'Uptime', 'Funcionando sin parar desde hace ${_duration(up, true)}', 'Running for ${_duration(up, false)}');
}

/// What the Pixel Fox firmware (0.41+) remembers from before its last
/// restart: /json/info u["Pixel Fox board"] = "memory 41 kB (lowest 18 kB,
/// block 20 kB) - last restart: hung, the watchdog restarted it after 12
/// min, lowest memory 3 kB, effect 45". Null on older firmware.
class BoardRecord {
  final int freeKb;
  final int lowestKb;
  final int blockKb;

  /// 'hung', 'crashed' or 'power' when the board restarted by itself.
  final String? restart;
  final int? afterMin;
  final int? lowestBeforeKb;

  const BoardRecord(this.freeKb, this.lowestKb, this.blockKb, {this.restart, this.afterMin, this.lowestBeforeKb});

  static BoardRecord? fromInfo(Map<String, dynamic> info) {
    final line = _map(info['u'])['Pixel Fox board'];
    final text = line is List && line.isNotEmpty ? '${line.first}' : null;
    if (text == null) return null;
    final m = RegExp(r'memory (\d+) kB \(lowest (\d+) kB, block (\d+) kB\)').firstMatch(text);
    if (m == null) return null;
    final why = text.contains('watchdog')
        ? 'hung'
        : text.contains('crashed')
        ? 'crashed'
        : text.contains('brownout')
        ? 'power'
        : null;
    final before = RegExp(r'after (\d+) min, lowest memory (\d+) kB').firstMatch(text);
    return BoardRecord(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
      restart: why,
      afterMin: before == null ? null : int.parse(before.group(1)!),
      lowestBeforeKb: before == null ? null : int.parse(before.group(2)!),
    );
  }

  /// Plain words for the last restart, or null when it was a normal start.
  String? restartText(bool es) {
    if (restart == null) return null;
    final what = switch (restart) {
      'hung' => es ? 'se colgó y el vigilante la reinició sola' : 'it hung and the watchdog restarted it',
      'crashed' => es ? 'tuvo un error y se reinició sola' : 'it crashed and restarted',
      _ => es ? 'le faltó corriente (bajón de voltaje): revisa la fuente y los cables' : 'the power dipped (brownout): check the supply and the wires',
    };
    final when = afterMin == null ? '' : (es ? ' a los $afterMin min' : ' after $afterMin min');
    final mem = lowestBeforeKb == null ? '' : (es ? '; memoria mínima antes: $lowestBeforeKb KB' : '; lowest memory before: $lowestBeforeKb KB');
    return es ? 'Último reinicio: $what$when$mem.' : 'Last restart: $what$when$mem.';
  }
}

HealthCheck? _lastRestart(Map<String, dynamic> info) {
  final r = BoardRecord.fromInfo(info);
  final es = r?.restartText(true);
  if (r == null || es == null) return null;
  return HealthCheck(r.restart == 'power' ? HealthLevel.bad : HealthLevel.warn, 'Reinicio', 'Restart', es, r.restartText(false)!);
}

HealthCheck? _wifi(Map<String, dynamic> info) {
  final w = _map(info['wifi']);
  final rssi = _int(w['rssi']);
  final signal = _int(w['signal']);
  if (rssi == null || signal == null) return null;
  if (rssi == 0) {
    return const HealthCheck(HealthLevel.info, 'Wi-Fi', 'Wi-Fi', 'Sin conexión al Wi-Fi del local (se usa el punto de acceso del letrero).',
        'Not connected to the shop Wi-Fi (the sign\'s own hotspot is used).');
  }
  final ch = _int(w['channel']);
  final where = ch == null ? '' : ' (canal $ch)';
  final whereEn = ch == null ? '' : ' (channel $ch)';
  if (signal < badSignal) {
    return HealthCheck(HealthLevel.bad, 'Wi-Fi', 'Wi-Fi', 'Señal muy débil: $signal %$where. Acerca el router, pon un repetidor o saca la antena del gabinete metálico.',
        'Very weak signal: $signal %$whereEn. Move the router closer, add a repeater or get the antenna out of the metal box.');
  }
  if (signal < weakSignal) {
    return HealthCheck(HealthLevel.warn, 'Wi-Fi', 'Wi-Fi', 'Señal débil: $signal %$where. El control remoto puede cortarse.',
        'Weak signal: $signal %$whereEn. Remote control may drop.');
  }
  return HealthCheck(HealthLevel.ok, 'Wi-Fi', 'Wi-Fi', 'Señal $signal %$where', 'Signal $signal %$whereEn');
}

String _amps(int mA) => (mA / 1000).toStringAsFixed(1);

HealthCheck? _power(Map<String, dynamic> info) {
  final leds = _map(info['leds']);
  final pwr = _int(leds['pwr']);
  final max = _int(leds['maxpwr']);
  if (pwr == null || max == null) return null;
  // WLED reports 0 / 0 both when its current limiter (ABL) is off and
  // when the sign is dark, so nothing can be said then.
  if (max == 0) return null;
  if (pwr >= max * powerLimitShare) {
    return HealthCheck(HealthLevel.warn, 'Corriente', 'Power', 'Al límite: ${_amps(pwr)} de ${_amps(max)} A. WLED está bajando el brillo. Normal en blanco total; si pasa siempre, sube la fuente o baja el brillo.',
        'At the limit: ${_amps(pwr)} of ${_amps(max)} A. WLED is dimming the sign. Normal on full white; if it always happens, use a bigger supply or lower brightness.');
  }
  return HealthCheck(HealthLevel.ok, 'Corriente', 'Power', '~${_amps(pwr)} A de ${_amps(max)} A permitidos', '~${_amps(pwr)} A of ${_amps(max)} A allowed');
}

HealthCheck? _speed(Map<String, dynamic> info) {
  final fps = _int(_map(info['leds'])['fps']);
  if (fps == null || fps == 0) return null;
  if (fps < slowFps) {
    // Still effects (one colour) refresh slowly on purpose.
    return HealthCheck(HealthLevel.info, 'Velocidad', 'Speed', '$fps cuadros/s. Normal con un color fijo; si un efecto en movimiento se ve a saltos, usa uno más simple o divide el letrero en dos placas.',
        '$fps frames/s. Normal for a still colour; if a moving effect looks jerky, use a simpler one or split the sign over two boards.');
  }
  return HealthCheck(HealthLevel.ok, 'Velocidad', 'Speed', '$fps cuadros/s', '$fps frames/s');
}

HealthCheck? _memory(Map<String, dynamic> info) {
  final heap = _int(info['freeheap']);
  if (heap == null) return null;
  // Pixel Fox 0.41+: the lowest free memory since the board started says
  // more than one look now (a show upload needs extra for a moment).
  final lowest = BoardRecord.fromInfo(info)?.lowestKb;
  final lowestEs = lowest == null ? '' : ' (mínimo desde que encendió: $lowest KB)';
  final lowestEn = lowest == null ? '' : ' (lowest since it started: $lowest KB)';
  final kb = heap ~/ 1024;
  // ESP8266 boards always run with much less free memory.
  final small = '${info['arch'] ?? ''}'.contains('8266');
  final critical = small ? criticalHeap8266 : criticalHeap;
  final low = small ? lowHeap8266 : lowHeap;
  if (heap < critical) {
    return HealthCheck(HealthLevel.bad, 'Memoria', 'Memory', 'Solo $kb KB libres$lowestEs: la placa puede colgarse. Usa menos segmentos o presets, o un show más corto.',
        'Only $kb KB free$lowestEn: the board may hang. Use fewer segments or presets, or a shorter show.');
  }
  if (heap < low || (lowest != null && lowest * 1024 < critical)) {
    return HealthCheck(HealthLevel.warn, 'Memoria', 'Memory', '$kb KB libres$lowestEs (algo justo).', '$kb KB free$lowestEn (a bit low).');
  }
  return HealthCheck(HealthLevel.ok, 'Memoria', 'Memory', '$kb KB libres$lowestEs', '$kb KB free$lowestEn');
}

HealthCheck? _storage(Map<String, dynamic> info) {
  final fs = _map(info['fs']);
  final used = _int(fs['u']);
  final total = _int(fs['t']);
  if (used == null || total == null || total <= 0) return null;
  final pct = (used * 100 / total).round();
  if (pct > 90) {
    return HealthCheck(HealthLevel.bad, 'Archivos', 'Storage', '$pct % lleno ($used de $total KB): un show nuevo puede no caber. Borra imágenes o presets que no uses.',
        '$pct % full ($used of $total KB): a new show may not fit. Delete unused pictures or presets.');
  }
  if (pct > 75) {
    return HealthCheck(HealthLevel.warn, 'Archivos', 'Storage', '$pct % lleno ($used de $total KB).', '$pct % full ($used of $total KB).');
  }
  return HealthCheck(HealthLevel.ok, 'Archivos', 'Storage', '$pct % usado ($used de $total KB)', '$pct % used ($used of $total KB)');
}
