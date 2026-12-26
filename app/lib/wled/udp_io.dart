import 'dart:io';
import 'dart:typed_data';

import 'send_all.dart';

/// UDP sender for DDP frames (Android, iPhone, Windows).
class UdpSender {
  RawDatagramSocket? _socket;
  final Map<String, InternetAddress> _addresses = {};

  /// Returns false when the socket could not take a packet (the frame is
  /// incomplete; the next one replaces it).
  Future<bool> send(String host, int port, List<Uint8List> packets) async {
    _socket ??= await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    // The sign can be saved by name (e.g. wled-cartel.local) as well as by
    // address; InternetAddress() alone only reads numbers.
    final addr = _addresses[host] ??=
        InternetAddress.tryParse(host) ?? (await InternetAddress.lookup(host, type: InternetAddressType.IPv4)).first;
    final socket = _socket!;
    return sendAll(packets, (p) => socket.send(p, addr, port));
  }

  void close() {
    _socket?.close();
    _socket = null;
  }
}

const bool udpSupported = true;
