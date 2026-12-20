/// Live text on pixel signs (screens of 12 mm pixels or modules): the text
/// runs with WLED's own "Scrolling Text" effect, so it keeps running
/// without the phone. Outline signs (letters, logos) can't show it.
library;

/// WLED keeps up to 64 characters of a segment name (ESP32) and drops
/// everything outside plain ASCII.
const maxSignText = 64;

/// Name of WLED's effect, looked up by name because effect numbers move.
const scrollingTextEffect = 'Scrolling Text';

/// WLED's live tokens: replaced on the board by the time or date.
const timeToken = '#HHMM';
const dateToken = '#DDMM';

const _accents = {
  'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'Á': 'A', 'À': 'A', 'Ä': 'A', 'Â': 'A',
  'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e', 'É': 'E', 'È': 'E', 'Ë': 'E', 'Ê': 'E',
  'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i', 'Í': 'I', 'Ì': 'I', 'Ï': 'I', 'Î': 'I',
  'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'Ó': 'O', 'Ò': 'O', 'Ö': 'O', 'Ô': 'O',
  'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u', 'Ú': 'U', 'Ù': 'U', 'Ü': 'U', 'Û': 'U',
  'ã': 'a', 'Ã': 'A', 'å': 'a', 'Å': 'A', 'õ': 'o', 'Õ': 'O', 'ø': 'o', 'Ø': 'O',
  'š': 's', 'Š': 'S', 'ž': 'z', 'Ž': 'Z', 'ß': 'ss', 'æ': 'ae', 'Æ': 'AE', 'œ': 'oe', 'Œ': 'OE',
  'ñ': 'n', 'Ñ': 'N', 'ç': 'c', 'Ç': 'C', '¡': '!', '¿': '?', '°': 'o',
  '“': '"', '”': '"', '‘': "'", '’': "'", '–': '-', '—': '-',
};

/// The text as the board can show it: accents become plain letters, other
/// characters it can't draw are dropped, at most [maxSignText] long.
String signText(String text) {
  final b = StringBuffer();
  for (final ch in text.replaceAll(RegExp(r'\s+'), ' ').trim().split('')) {
    final c = _accents[ch] ?? ch;
    for (final u in c.codeUnits) {
      if (u >= 32 && u < 127) b.writeCharCode(u);
    }
  }
  final s = b.toString().replaceAll(RegExp(r' +'), ' ').trim();
  if (s.length <= maxSignText) return s;
  var cut = s.substring(0, maxSignText);
  // Don't leave half a live token (#HHMM -> "#HH" would show literally).
  final hash = cut.lastIndexOf('#');
  if (hash >= 0 && hash > maxSignText - 5 && RegExp(r'^#[A-Z]*$').hasMatch(cut.substring(hash))) {
    cut = cut.substring(0, hash);
  }
  return cut.trimRight();
}

/// Letter sizes WLED offers (custom2 slider, 1..5).
const textSizes = 5;

/// The /json/state body that shows [text] on the whole sign.
/// [speed] 0..255, [size] 1..[textSizes], [rgb] 0xRRGGBB.
Map<String, dynamic> liveTextState({
  required int fxId,
  required String text,
  int speed = 128,
  int size = 3,
  int rgb = 0xFFFFFF,
  int? brightness,
}) {
  final s = size.clamp(1, textSizes);
  return {
    'on': true,
    'bri': ?brightness,
    'seg': [
      {
        'id': 0,
        'fx': fxId,
        'n': signText(text),
        'sx': speed.clamp(0, 255),
        'ix': 128, // centred vertically
        'on': true,
        // WLED maps 0..255 to sizes 1..5 with whole numbers: round up.
        'c2': ((s - 1) * 255 / (textSizes - 1)).ceil(),
        'col': [
          [(rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF]
        ],
      }
    ],
  };
}

/// Short preset name for a saved text (WLED cuts long preset names).
const _maxPresetName = 24;
String textPresetName(String text) {
  final name = 'Texto: ${signText(text)}';
  return name.length > _maxPresetName ? name.substring(0, _maxPresetName).trimRight() : name;
}

/// First preset number from [from] that [presets] (presets.json) doesn't
/// use, or null when they are all taken.
int? freePresetId(Map<String, dynamic> presets, {int from = 1, int to = 198}) {
  for (var id = from; id <= to; id++) {
    if (!presets.containsKey('$id')) return id;
  }
  return null;
}
