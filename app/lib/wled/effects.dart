/// One WLED effect, parsed from /json/effects + /json/fxdata.
class WledEffect {
  final int id;
  final String name;
  final bool is2D;
  final bool audio;
  final String? speedLabel;
  final String? intensityLabel;

  const WledEffect(this.id, this.name,
      {this.is2D = false, this.audio = false, this.speedLabel, this.intensityLabel});

  /// [data] is the fxdata string, e.g. "@Speed,Size;!,!;!;2".
  /// Fields: sliders ; colours ; palette ; flags ; defaults.
  /// Flag '1' = 1D, '2' = 2D, 'v'/'f' = audio reactive.
  factory WledEffect.parse(int id, String name, String data) {
    final parts = data.startsWith('@') ? data.substring(1).split(';') : const <String>[];
    final sliders = parts.isNotEmpty ? parts[0].split(',') : const <String>[];
    final flags = parts.length > 3 ? parts[3] : '';
    String? label(int i) {
      if (i >= sliders.length) return null;
      final s = sliders[i].trim();
      if (s.isEmpty) return null;
      return s; // '!' = WLED default name (speed / intensity)
    }

    return WledEffect(id, name,
        is2D: flags.contains('2'),
        audio: flags.contains('v') || flags.contains('f'),
        speedLabel: parts.isEmpty ? '!' : label(0),
        intensityLabel: parts.isEmpty ? '!' : label(1));
  }

  static List<WledEffect> fromLists(List<dynamic> names, List<dynamic> data) {
    final out = <WledEffect>[];
    for (var i = 0; i < names.length; i++) {
      final n = '${names[i]}';
      if (n.isEmpty || n == 'RSVD' || n == '-') continue;
      out.add(WledEffect.parse(i, n, i < data.length ? '${data[i]}' : ''));
    }
    return out;
  }
}


/// PF effects use their own colours unless a palette is chosen. When the
/// user taps a colour on a PF effect with the "Default" palette, switch to
/// the "* Color 1" palette so the picked colour shows on the sign.
int paletteForPickedColor(String fxName, int palette, List<String> palettes) {
  if (palette != 0 || !fxName.startsWith('PF ')) return palette;
  final i = palettes.indexWhere((p) => p.trim() == '* Color 1');
  return i > 0 ? i : palette;
}
