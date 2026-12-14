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
    leds.addAll(List.generate(n, (i) {
      final p = pos[i];
      return p == null ? null : math.Point(p.x.toDouble(), p.y.toDouble());
    }));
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
      photo = jpg;
      photoLeds = signPhotoLeds(utf8.decode(spots));
    }
  } catch (_) {}
  return SignMap(leds, textFrom: textFrom, photo: photo, photoLeds: photoLeds);
}
