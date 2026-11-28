import 'dart:typed_data';

/// DDP (Distributed Display Protocol) packets, the fast way to push raw
/// colours to WLED. UDP port 4048. WLED shows DDP frames live and goes
/// back to its own effects a few seconds after they stop.
class Ddp {
  static const port = 4048;

  /// 480 RGB pixels per packet keeps it under a normal Wi-Fi MTU.
  static const maxPayload = 1440;

  static const _ver1 = 0x40;
  static const _push = 0x01;
  static const _typeRgb8 = 0x0B; // RGB, 8 bits per channel
  static const _idDisplay = 0x01;

  /// Splits one frame of RGB bytes into DDP packets. The last packet has
  /// the PUSH flag so WLED shows the whole frame at once.
  static List<Uint8List> packets(Uint8List rgb, {int sequence = 1}) {
    final out = <Uint8List>[];
    final seq = sequence & 0x0F;
    for (var off = 0; off < rgb.length || out.isEmpty; off += maxPayload) {
      final len =
          (rgb.length - off) < maxPayload ? rgb.length - off : maxPayload;
      final last = off + len >= rgb.length;
      final p = Uint8List(10 + len);
      p[0] = _ver1 | (last ? _push : 0);
      p[1] = seq;
      p[2] = _typeRgb8;
      p[3] = _idDisplay;
      p[4] = (off >> 24) & 0xFF;
      p[5] = (off >> 16) & 0xFF;
      p[6] = (off >> 8) & 0xFF;
      p[7] = off & 0xFF;
      p[8] = (len >> 8) & 0xFF;
      p[9] = len & 0xFF;
      p.setRange(10, 10 + len, rgb, off);
      out.add(p);
      if (len == 0) break;
    }
    return out;
  }
}
