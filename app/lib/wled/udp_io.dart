import 'dart:io';
import 'dart:typed_data';

/// UDP sender for DDP frames (Android, iPhone, Windows).
class UdpSender {
  RawDatagramSocket? _socket;

  Future<void> send(String host, int port, List<Uint8List> packets) async {
    _socket ??= await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final addr = InternetAddress(host);
    for (final p in packets) {
      _socket!.send(p, addr, port);
    }
  }

  void close() {
    _socket?.close();
    _socket = null;
  }
}

const bool udpSupported = true;
