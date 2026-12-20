import 'dart:convert';

/// One sign the installer has connected to: its name and address.
class SavedSign {
  final String name;
  final String host;

  /// When the app last reached it (UTC), for sorting.
  final DateTime lastSeen;

  const SavedSign(this.name, this.host, this.lastSeen);

  Map<String, dynamic> toJson() => {'name': name, 'host': host, 'seen': lastSeen.toUtc().toIso8601String()};

  static SavedSign? fromJson(Object? j) {
    if (j is! Map) return null;
    final host = '${j['host'] ?? ''}'.trim();
    if (host.isEmpty) return null;
    final seen = DateTime.tryParse('${j['seen'] ?? ''}') ?? DateTime.utc(2000);
    return SavedSign('${j['name'] ?? host}', host, seen);
  }
}

/// Most signs kept in the list (oldest dropped first).
const maxSavedSigns = 200;

/// The installer's list of signs ("Mis letreros"). Immutable: every change
/// returns a new book. Signs are known by their address.
class SignBook {
  final List<SavedSign> signs;

  const SignBook([this.signs = const []]);

  /// Adds or refreshes [sign] (same address = same sign) and puts it first.
  /// A sign already in the list keeps the name the installer gave it.
  SignBook remember(SavedSign sign) {
    final old = signs.where((s) => s.host == sign.host).firstOrNull;
    final kept = old == null ? sign : SavedSign(old.name, sign.host, sign.lastSeen);
    final rest = [for (final s in signs) if (s.host != sign.host) s];
    final all = [kept, ...rest];
    return SignBook(List.unmodifiable(all.length > maxSavedSigns ? all.sublist(0, maxSavedSigns) : all));
  }

  SignBook rename(String host, String name) => SignBook(List.unmodifiable([
        for (final s in signs) s.host == host ? SavedSign(name.trim().isEmpty ? s.name : name.trim(), s.host, s.lastSeen) : s
      ]));

  SignBook forget(String host) => SignBook(List.unmodifiable([for (final s in signs) if (s.host != host) s]));

  String encode() => jsonEncode({'version': 1, 'signs': [for (final s in signs) s.toJson()]});

  /// Reads [text]; anything broken gives an empty book or skips that entry.
  static SignBook decode(String? text) {
    if (text == null || text.isEmpty) return const SignBook();
    try {
      final j = jsonDecode(text);
      final list = j is Map ? j['signs'] : null;
      if (list is! List) return const SignBook();
      final out = <SavedSign>[];
      final seen = <String>{};
      for (final e in list) {
        final s = SavedSign.fromJson(e);
        if (s != null && seen.add(s.host)) out.add(s);
      }
      return SignBook(List.unmodifiable(out));
    } on FormatException {
      return const SignBook();
    }
  }
}
