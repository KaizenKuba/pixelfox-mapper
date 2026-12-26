import 'dart:typed_data';

/// How many times one packet is tried before the frame is given up.
const _maxTries = 20;

/// Waits between tries while the socket's send buffer drains.
const _retryDelay = Duration(milliseconds: 1);

/// Sends every packet with [send], which returns the bytes it wrote.
///
/// `RawDatagramSocket.send` writes nothing and returns 0 while the socket's
/// buffer is full. On Windows that happens to the second packet sent right
/// after the first, so a frame over 480 LEDs lost everything after the
/// first packet (Mamfred's 23 x 34 tree lit only 14 columns live). Each
/// packet is now retried until it is written.
///
/// Returns false when a packet still could not be written; the caller's next
/// frame replaces this one.
Future<bool> sendAll(List<Uint8List> packets, int Function(Uint8List packet) send) async {
  for (final p in packets) {
    var tries = 0;
    while (send(p) == 0) {
      if (++tries >= _maxTries) return false;
      await Future<void>.delayed(_retryDelay);
    }
  }
  return true;
}
