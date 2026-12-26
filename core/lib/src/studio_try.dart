import 'phone_show.dart';
import 'studio.dart';

/// "Probar en el letrero": the WLED segment that plays one Studio effect clip
/// on the sign as its own PF effect, with every option the clip has. The
/// board's real microphone then drives it, so sound effects can be tuned
/// live instead of "send, listen, change, send again" (Mamfred, 26.12).
///
/// [boardFx] is the board's number of the clip's PF effect. Returns null for
/// clips that are not PF effects.
Map<String, dynamic>? tryOnSignSegment(StudioClip c, int boardFx) {
  if (c.kind != ClipKind.effect || !c.name.startsWith('PF ')) return null;
  int rgb(int argb) => argb & 0xFFFFFF;
  List<int> channels(int argb) => [(argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF];
  return {
    'id': 0,
    'fx': boardFx,
    'sx': c.speed,
    'ix': c.amount,
    'c1': (c.hue + 128) & 0xFF,
    'c2': c.size,
    'c3': pfZoneAll,
    'pal': 0,
    // "Mis colores": the PF effects recolour with colours 1 and 2.
    'o1': c.tint,
    'o2': c.mirror,
    'o3': c.reverse,
    if (c.tint) 'col': [channels(rgb(c.colorA)), channels(rgb(c.colorB))],
    'bri': c.bright,
  };
}
