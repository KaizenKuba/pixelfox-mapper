import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pixelfox_mapper/wled/board_finder.dart';

void main() {
  test('subnetHosts lists the 254 addresses of a home network', () {
    final h = subnetHosts('192.168.1.37');
    expect(h, hasLength(254));
    expect(h.first, '192.168.1.1');
    expect(h.last, '192.168.1.254');
  });

  test('subnetHosts skips public, broken and link-local addresses', () {
    expect(subnetHosts('8.8.8.8'), isEmpty);
    expect(subnetHosts('169.254.3.4'), isEmpty);
    expect(subnetHosts('300.1.1.1'), isEmpty);
    expect(subnetHosts('hello'), isEmpty);
    expect(subnetHosts('172.20.0.5'), hasLength(254));
    expect(subnetHosts('10.0.0.9'), hasLength(254));
  });

  test('findBoards finds the WLED board that moved to a new address', () async {
    final seen = <String>[];
    final client = MockClient((r) async {
      if (r.url.host == '192.168.1.77' && r.url.path == '/json/info') {
        return http.Response(
          jsonEncode({
            'brand': 'WLED',
            'name': 'Arbol',
            'ver': '16.0.1',
            'leds': {'count': 782},
          }),
          200,
        );
      }
      // A printer answers too, but is not a WLED board.
      if (r.url.host == '192.168.1.20') return http.Response('{"model":"printer"}', 200);
      throw http.ClientException('no answer');
    });
    final found = await findBoards(
      localIps: () async => ['192.168.1.37', '127.0.0.1'],
      client: client,
      onFound: (b) => seen.add(b.host),
    );
    expect(found.map((b) => b.host), ['192.168.1.77']);
    expect(found.single.name, 'Arbol');
    expect(found.single.leds, 782);
    expect(seen, ['192.168.1.77']);
  });

  test('findBoards stops asking once the dialog is closed', () async {
    var asked = 0;
    final client = MockClient((r) async {
      asked++;
      throw http.ClientException('no answer');
    });
    await findBoards(
      localIps: () async => ['192.168.1.37'],
      client: client,
      parallel: 1,
      cancelled: () => asked >= 5,
    );
    expect(asked, 5);
  });
}
