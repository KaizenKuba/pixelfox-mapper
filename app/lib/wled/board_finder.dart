import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// A WLED board that answered on the network.
class FoundBoard {
  final String host;
  final String name;
  final int leds;
  final String version;
  const FoundBoard({required this.host, required this.name, required this.leds, required this.version});
}

/// WLED's own Wi-Fi (access point) address.
const wledApHost = '4.3.2.1';

/// The 254 addresses of [ip]'s /24 network ("192.168.1.37" ->
/// 192.168.1.1 … 192.168.1.254), or none when [ip] is not a private IPv4
/// address. A home router puts a board on the same /24 as the PC.
List<String> subnetHosts(String ip) {
  final p = ip.split('.').map(int.tryParse).toList();
  if (p.length != 4 || p.any((v) => v == null || v < 0 || v > 255)) return const [];
  final a = p[0]!, b = p[1]!;
  final private = a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
  if (!private) return const [];
  final base = '${p[0]}.${p[1]}.${p[2]}';
  return [for (var i = 1; i < 255; i++) '$base.$i'];
}

/// Looks for WLED boards on every private network of this PC (and on
/// WLED's own Wi-Fi), so a board that got a new address after a restart
/// or an update is found again without reinstalling it (Mamfred 28.12:
/// he had to "go back to the installation" to connect, which erases it).
/// [onFound] is called for each board as it answers.
Future<List<FoundBoard>> findBoards({
  void Function(FoundBoard b)? onFound,
  Duration timeout = const Duration(milliseconds: 900),
  int parallel = 48,
  Future<List<String>> Function()? localIps,
  http.Client? client,
  bool Function()? cancelled,
}) async {
  final ips = await (localIps ?? _localIps)();
  final hosts = <String>{wledApHost, for (final ip in ips) ...subnetHosts(ip)}.toList();
  final c = client ?? http.Client();
  final found = <FoundBoard>[];
  var next = 0;
  Future<void> worker() async {
    while (next < hosts.length && !(cancelled?.call() ?? false)) {
      final h = hosts[next++];
      final b = await _ask(c, h, timeout);
      if (b == null) continue;
      found.add(b);
      onFound?.call(b);
    }
  }

  try {
    await Future.wait([for (var k = 0; k < parallel; k++) worker()]);
  } finally {
    if (client == null) c.close();
  }
  found.sort((a, b) => a.host.compareTo(b.host));
  return found;
}

Future<FoundBoard?> _ask(http.Client c, String host, Duration timeout) async {
  try {
    final r = await c.get(Uri.parse('http://$host/json/info')).timeout(timeout);
    if (r.statusCode != 200) return null;
    final j = jsonDecode(r.body);
    if (j is! Map || j['brand'] != 'WLED') return null;
    return FoundBoard(
      host: host,
      name: '${j['name'] ?? 'WLED'}',
      leds: ((j['leds'] as Map?)?['count'] as num?)?.toInt() ?? 0,
      version: '${j['ver'] ?? ''}',
    );
  } on Exception {
    return null;
  }
}

/// Virtual adapters (Hyper-V, WSL, VirtualBox, VMware, VPNs): no LED
/// boards there, and scanning them only makes the search slower.
final _virtual = RegExp(r'vEthernet|WSL|VirtualBox|VMware|Hyper-V|TAP|Tailscale|ZeroTier|docker|vboxnet|utun', caseSensitive: false);

Future<List<String>> _localIps() async {
  try {
    final list = await NetworkInterface.list(type: InternetAddressType.IPv4);
    return [
      for (final i in list)
        if (!_virtual.hasMatch(i.name)) for (final a in i.addresses) a.address,
    ];
  } on SocketException {
    return const [];
  }
}
