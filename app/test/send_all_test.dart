import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pixelfox_mapper/wled/send_all.dart';

void main() {
  test('retries a packet the socket did not take, so no packet is lost', () async {
    final packets = [Uint8List(10), Uint8List(20), Uint8List(30)];
    final written = <int>[];
    var busy = 2; // the second packet finds the buffer full twice
    final ok = await sendAll(packets, (p) {
      if (p.length == 20 && busy > 0) {
        busy--;
        return 0;
      }
      written.add(p.length);
      return p.length;
    });
    expect(ok, isTrue);
    expect(written, [10, 20, 30]);
  });

  test('gives up on a frame when the socket never takes the packet', () async {
    final ok = await sendAll([Uint8List(10)], (_) => 0);
    expect(ok, isFalse);
  });
}
