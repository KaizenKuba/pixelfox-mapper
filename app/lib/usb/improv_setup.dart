import 'dart:async';

import 'package:pixelfox_core/pixelfox_core.dart';

import 'serial_port.dart';

/// How giving the board the Wi-Fi over USB ended.
sealed class WifiSetupResult {
  const WifiSetupResult();
}

/// The board joined the Wi-Fi and has this address.
final class WifiJoined extends WifiSetupResult {
  final String host;
  const WifiJoined(this.host);
}

/// The board could not join: wrong name or password, or out of reach.
final class WifiRefused extends WifiSetupResult {
  const WifiRefused();
}

/// The board did not answer (not running Pixel Fox / WLED yet, other cable).
final class WifiNoAnswer extends WifiSetupResult {
  const WifiNoAnswer();
}

/// Gives the board on [link] the shop Wi-Fi (Improv over USB) and waits for
/// its new address. With [ssid] null it only asks for the address of a
/// board that already has its Wi-Fi.
Future<WifiSetupResult> improvJoin(
  SerialLink link, {
  String? ssid,
  String password = '',
  Duration timeout = const Duration(seconds: 45),
  Duration poll = const Duration(milliseconds: 200),
  Duration askEvery = const Duration(seconds: 2),
}) async {
  final reader = ImprovReader();
  final clock = Stopwatch()..start();
  var asked = -askEvery.inMilliseconds;
  var heard = false;
  if (ssid != null) link.write(improvWifiPacket(ssid, password));
  while (clock.elapsed < timeout) {
    if (clock.elapsedMilliseconds - asked >= askEvery.inMilliseconds) {
      asked = clock.elapsedMilliseconds;
      link.write(improvStatePacket());
    }
    for (final m in reader.add(link.read())) {
      heard = true;
      switch (m) {
        case ImprovResult(:final urls):
          for (final u in urls) {
            final h = improvHost(u);
            if (h != null) return WifiJoined(h);
          }
        case ImprovError(:final code) when code == ImprovError.unableToConnect:
          return const WifiRefused();
        case ImprovState() || ImprovError():
          break;
      }
    }
    await Future<void>.delayed(poll);
  }
  return heard ? const WifiRefused() : const WifiNoAnswer();
}
