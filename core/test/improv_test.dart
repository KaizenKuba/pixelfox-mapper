import 'dart:convert';
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

/// A board answer as WLED sends it.
Uint8List _packet(int type, List<int> data) {
  final b = [...ascii.encode('IMPROV'), 1, type, data.length, ...data];
  final sum = b.fold<int>(0, (s, v) => s + v) & 0xFF;
  return Uint8List.fromList([...b, sum, 10]);
}

void main() {
  test('Wi-Fi packet has header, command, ssid, password and checksum', () {
    final p = improvWifiPacket('Taller DTM', 'clave123');
    expect(ascii.decode(p.sublist(0, 6)), 'IMPROV');
    expect(p[6], 1); // version
    expect(p[7], 0x03); // RPC command
    final data = p.sublist(9, 9 + p[8]);
    expect(data[0], 0x01); // send Wi-Fi settings
    expect(data[1], data.length - 2);
    expect(utf8.decode(data.sublist(3, 3 + data[2])), 'Taller DTM');
    final pl = data[3 + data[2]];
    expect(utf8.decode(data.sublist(4 + data[2], 4 + data[2] + pl)), 'clave123');
    final sum = p.sublist(0, 9 + p[8]).fold<int>(0, (s, v) => s + v) & 0xFF;
    expect(p[9 + p[8]], sum);
    expect(p.last, 10);
  });

  test('too long Wi-Fi names are refused', () {
    expect(() => improvWifiPacket('x' * 33, 'p'), throwsArgumentError);
    expect(() => improvWifiPacket('', 'p'), throwsArgumentError);
    expect(() => improvWifiPacket('ok', 'p' * 64), throwsArgumentError);
  });

  test('reader finds the address the board joined, between log lines', () {
    final r = ImprovReader();
    final url = ascii.encode('http://192.168.1.115');
    final result = _packet(0x04, [0x01, url.length + 1, url.length, ...url]);
    final stream = [...ascii.encode('WLED boot log...\r\n'), ...result];
    // Arrives in two pieces, as a serial port does.
    expect(r.add(stream.sublist(0, 20)), isEmpty);
    final got = r.add(stream.sublist(20));
    expect(got.single, isA<ImprovResult>());
    expect((got.single as ImprovResult).urls, ['http://192.168.1.115']);
    expect(improvHost('http://192.168.1.115'), '192.168.1.115');
  });

  test('reader reports state and errors, and skips a bad checksum', () {
    final r = ImprovReader();
    final bad = _packet(0x01, [0x04])..[10] ^= 0xFF;
    final got = r.add([...bad, ..._packet(0x01, [0x04]), ..._packet(0x02, [0x03])]);
    expect(got.length, 2);
    expect((got[0] as ImprovState).state, ImprovState.provisioned);
    expect((got[1] as ImprovError).code, ImprovError.unableToConnect);
  });
}
