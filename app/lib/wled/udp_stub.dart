import 'dart:typed_data';

/// Browsers cannot send UDP. The web build only runs the simulator.
class UdpSender {
  Future<void> send(String host, int port, List<Uint8List> packets) async {
    throw UnsupportedError('UDP is not available in the browser');
  }

  void close() {}
}

const bool udpSupported = false;
