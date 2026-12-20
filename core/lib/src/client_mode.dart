import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

/// One big button of the client remote: starts a WLED preset.
class ClientButton {
  final String label;
  final int presetId;

  /// Icon key for the app ('star', 'xmas', 'heart', 'music', 'sun', ...).
  final String icon;
  const ClientButton(this.label, this.presetId, {this.icon = 'star'});

  Map<String, dynamic> toJson() => {'label': label, 'ps': presetId, 'icon': icon};

  /// Null when the entry is not usable.
  static ClientButton? fromJson(Object? j) {
    if (j is! Map) return null;
    final label = '${j['label'] ?? ''}'.trim();
    final ps = j['ps'];
    if (label.isEmpty || ps is! num || ps < 1 || ps > 250) return null;
    return ClientButton(label, ps.toInt(), icon: '${j['icon'] ?? 'star'}');
  }
}

/// Client mode: the shop owner gets a simple remote (on/off, brightness,
/// a few big buttons). Everything else needs the installer's PIN.
///
/// Kept on the sign as [fileName], so any phone with the app opens the
/// client remote first. The PIN is stored as a salted SHA-256 hash. This
/// keeps curious hands out of the app; it is not a security barrier for
/// the WLED web page, which has its own settings PIN.
class ClientSetup {
  static const String fileName = '/pfclient.json';
  static const int minPin = 4;
  static const int maxPin = 8;

  final String name;
  final String salt;
  final String pinHash;
  final int maxBrightness;
  final List<ClientButton> buttons;

  ClientSetup({
    this.name = '',
    this.salt = '',
    this.pinHash = '',
    this.maxBrightness = 255,
    List<ClientButton> buttons = const [],
  }) : buttons = List.unmodifiable(buttons);

  /// A new setup with [pin] (4 to 8 digits). [salt] only for tests.
  factory ClientSetup.create({
    required String name,
    required String pin,
    int maxBrightness = 255,
    List<ClientButton> buttons = const [],
    String? salt,
  }) {
    if (!validPin(pin)) throw ArgumentError('PIN: $minPin-$maxPin digits');
    final s = salt ?? _newSalt();
    return ClientSetup(
      name: name.trim(),
      salt: s,
      pinHash: _hash(s, pin),
      maxBrightness: maxBrightness.clamp(1, 255),
      buttons: buttons,
    );
  }

  bool get hasPin => pinHash.isNotEmpty;

  static bool validPin(String pin) => RegExp('^[0-9]{$minPin,$maxPin}\$').hasMatch(pin);

  bool checkPin(String pin) => hasPin && _hash(salt, pin) == pinHash;

  int clampBrightness(int b) => b.clamp(0, maxBrightness);

  /// Same setup with other values; the PIN stays unless [pin] is given.
  ClientSetup copyWith({String? name, String? pin, int? maxBrightness, List<ClientButton>? buttons}) {
    if (pin != null) {
      return ClientSetup.create(
        name: name ?? this.name,
        pin: pin,
        maxBrightness: maxBrightness ?? this.maxBrightness,
        buttons: buttons ?? this.buttons,
      );
    }
    return ClientSetup(
      name: name ?? this.name,
      salt: salt,
      pinHash: pinHash,
      maxBrightness: (maxBrightness ?? this.maxBrightness).clamp(1, 255),
      buttons: buttons ?? this.buttons,
    );
  }

  String encode() => jsonEncode({
        'v': 1,
        'name': name,
        'salt': salt,
        'pin': pinHash,
        'maxBri': maxBrightness,
        'buttons': [for (final b in buttons) b.toJson()],
      });

  /// Reads /pfclient.json; anything broken gives a setup without PIN.
  factory ClientSetup.decode(String text) {
    Object? j;
    try {
      j = jsonDecode(text);
    } on FormatException {
      return ClientSetup();
    }
    if (j is! Map) return ClientSetup();
    final bri = j['maxBri'];
    final list = j['buttons'];
    return ClientSetup(
      name: '${j['name'] ?? ''}',
      salt: '${j['salt'] ?? ''}',
      pinHash: '${j['pin'] ?? ''}',
      maxBrightness: bri is num ? bri.toInt().clamp(1, 255) : 255,
      buttons: [
        if (list is List)
          for (final b in list.map(ClientButton.fromJson))
            if (b != null) b,
      ],
    );
  }

  /// Buttons from the named WLED presets (presets.json): the studio show
  /// (199) and the timeline show (200) first, without the show's steps
  /// (201 ... 200 + [showStepCount]).
  static List<ClientButton> buttonsFromPresets(Map<String, dynamic> presets, {int showStepCount = 0}) {
    final out = <ClientButton>[];
    for (final e in presets.entries) {
      final id = int.tryParse(e.key) ?? 0;
      final v = e.value;
      if (id < 1 || v is! Map) continue;
      if (id > 200 && id <= 200 + showStepCount) continue;
      final n = '${v['n'] ?? ''}'.trim();
      if (n.isEmpty) continue;
      out.add(ClientButton(n, id, icon: id == 200 || id == 199 ? 'show' : 'star'));
    }
    int rank(ClientButton b) => b.presetId == 199 ? 0 : (b.presetId == 200 ? 1 : 2);
    out.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : a.presetId.compareTo(b.presetId);
    });
    return out;
  }

  static String _hash(String salt, String pin) => sha256.convert(utf8.encode('pixelfox:$salt:$pin')).toString();

  static String _newSalt() {
    final r = math.Random.secure();
    return [for (var i = 0; i < 8; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }
}
