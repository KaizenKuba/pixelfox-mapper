import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';

import 'wled_client.dart';

/// The sign as stored on the board: LED positions from /ledmap.json, the
/// first LED of the text and the scan photo with the LED spots (if the
/// phone sent them). Null when the sign has no map yet.
Future<SignMap?> signFromBoard(WledClient w) async {
  final info = await w.info();
  final text = await w.ledmap();
  var n = info.ledCount;
  final leds = <math.Point<double>?>[];
  if (text != null) {
    final m = LedMap.fromWledJson(text);
    final pos = m.positions();
    if (pos.isNotEmpty) n = math.max(n, pos.keys.reduce(math.max) + 1);
    leds.addAll(
      List.generate(n, (i) {
        final p = pos[i];
        return p == null ? null : math.Point(p.x.toDouble(), p.y.toDouble());
      }),
    );
  }
  if (leds.whereType<math.Point<double>>().isEmpty) return null;
  var textFrom = 0;
  try {
    textFrom = ((await w.pixelFoxConfig())['textFrom'] as num?)?.toInt() ?? 0;
  } catch (_) {}
  Uint8List? photo;
  List<math.Point<double>?>? photoLeds;
  try {
    final jpg = await w.file('/pfphoto.jpg');
    final spots = await w.file('/pfphoto.json');
    if (jpg != null && spots != null) {
      final spotsAt = signPhotoLeds(utf8.decode(spots));
      // An empty list = the photo shows another sign (a screen replaced it).
      // A photo that misses many mapped LEDs (a screen added beside the
      // sign) would hide them: draw dots then. A few unfound LEDs are fine.
      var mapped = 0, onPhoto = 0;
      for (var i = 0; i < leds.length; i++) {
        if (leds[i] == null) continue;
        mapped++;
        if (i < spotsAt.length && spotsAt[i] != null) onPhoto++;
      }
      final covered = onPhoto >= mapped * _photoCoverage;
      if (spotsAt.isNotEmpty && covered) {
        photo = jpg;
        photoLeds = spotsAt;
      }
    }
  } catch (_) {}
  return SignMap(leds, textFrom: textFrom, photo: photo, photoLeds: photoLeds);
}

/// Share of the mapped LEDs the scan photo must show to be used.
const _photoCoverage = 0.9;

/// LED groups stored on the board by the phone's scan by parts
/// (/pfgroups.json: {"groups": [{"name", "leds": "0-115"}]}). Empty when
/// there are none.
Future<List<StudioGroup>> groupsFromBoard(WledClient w) async {
  try {
    final b = await w.file('/pfgroups.json');
    if (b == null) return const [];
    final j = jsonDecode(utf8.decode(b)) as Map<String, dynamic>;
    final list = j['groups'] as List? ?? const [];
    return [
      for (var k = 0; k < list.length; k++)
        StudioGroup(
          'scan$k',
          '${list[k]['name'] ?? 'Parte ${k + 1}'}',
          StudioGroup.parseRanges('${list[k]['leds'] ?? ''}'),
          color: groupColors[k % groupColors.length],
        ),
    ];
  } catch (_) {
    return const [];
  }
}
