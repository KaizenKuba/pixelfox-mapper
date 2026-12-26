import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pixelfox_mapper/usb/improv_setup.dart';
import 'package:pixelfox_mapper/usb/serial_port.dart';

Uint8List _packet(int type, List<int> data) {
  final b = [...ascii.encode('IMPROV'), 1, type, data.length, ...data];
  return Uint8List.fromList([...b, b.fold<int>(0, (s, v) => s + v) & 0xFF, 10]);
}

/// A board that answers after a few reads, like WLED joining the Wi-Fi.
class _FakeBoard implements SerialLink {
  final List<Uint8List> answers;
  final written = <Uint8List>[];
  int reads = 0;
  _FakeBoard(this.answers);

  @override
  void write(Uint8List bytes) => written.add(bytes);

  @override
  Uint8List read() => reads < answers.length ? answers[reads++] : Uint8List(0);

  @override
  void close() {}
}

void main() {
  const fast = Duration(milliseconds: 1);

  test('sends the Wi-Fi and returns the address the board reports', () async {
    final url = ascii.encode('http://192.168.1.115');
    final board = _FakeBoard([
      Uint8List.fromList(ascii.encode('boot...\n')),
      _packet(0x01, [0x03]),
      _packet(0x04, [0x01, url.length + 1, url.length, ...url]),
    ]);
    final r = await improvJoin(board, ssid: 'Taller', password: 'clave', poll: fast);
    expect(r, isA<WifiJoined>());
    expect((r as WifiJoined).host, '192.168.1.115');
    expect(board.written.first[7], 0x03);
    expect(board.written.first[9], 0x01); // Wi-Fi command first
  });

  test('a wrong password is reported as refused', () async {
    final board = _FakeBoard([
      _packet(0x01, [0x03]),
      _packet(0x02, [0x03]),
    ]);
    expect(await improvJoin(board, ssid: 'Taller', password: 'mala', poll: fast), isA<WifiRefused>());
  });

  test('a silent board times out as no answer', () async {
    final board = _FakeBoard([]);
    final r = await improvJoin(board, ssid: 'x', timeout: const Duration(milliseconds: 30), poll: fast);
    expect(r, isA<WifiNoAnswer>());
  });

  test('an old address answered before the new Wi-Fi is tried does not count', () async {
    final old = ascii.encode('http://10.0.0.9');
    final fresh = ascii.encode('http://192.168.1.115');
    final board = _FakeBoard([
      // Answer to a state request (command 0x02) with the board's old address.
      _packet(0x04, [0x02, old.length + 1, old.length, ...old]),
      _packet(0x01, [0x03]),
      _packet(0x04, [0x01, fresh.length + 1, fresh.length, ...fresh]),
    ]);
    final r = await improvJoin(board, ssid: 'Taller', password: 'clave', poll: fast);
    expect((r as WifiJoined).host, '192.168.1.115');
  });

  test('a board that already has Wi-Fi tells its address when only asked', () async {
    final url = ascii.encode('http://10.0.0.9');
    final board = _FakeBoard([
      _packet(0x01, [0x04]),
      _packet(0x04, [0x02, url.length + 1, url.length, ...url]),
    ]);
    final r = await improvJoin(board, poll: fast);
    expect((r as WifiJoined).host, '10.0.0.9');
  });
}
