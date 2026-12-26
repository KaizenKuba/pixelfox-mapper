import 'dart:convert';
import 'dart:typed_data';

/// Improv Wi-Fi over the USB cable (the serial port), which WLED speaks:
/// the PC tells a freshly installed board the shop's Wi-Fi, and the board
/// answers with its new address, so nobody has to join "WLED-AP" first.
/// See improv-wifi.com/serial.

const _header = 'IMPROV';
const _version = 1;
const _typeState = 0x01, _typeError = 0x02, _typeRpc = 0x03, _typeResult = 0x04;
const _cmdWifi = improvCommandWifi;

/// The RPC command that gives the board a Wi-Fi; its result carries the address.
const improvCommandWifi = 0x01;

/// Longest Wi-Fi name and password the Wi-Fi standard (and WLED) allows.
const improvMaxSsid = 32, improvMaxPassword = 63;

Uint8List _packet(int type, List<int> data) {
  final b = [...ascii.encode(_header), _version, type, data.length, ...data];
  final sum = b.fold<int>(0, (s, v) => s + v) & 0xFF;
  return Uint8List.fromList([...b, sum, 10]);
}

/// The packet that gives the board the Wi-Fi [ssid] and [password].
Uint8List improvWifiPacket(String ssid, String password) {
  final s = utf8.encode(ssid), p = utf8.encode(password);
  if (s.isEmpty || s.length > improvMaxSsid) {
    throw ArgumentError.value(ssid, 'ssid', 'must be 1..$improvMaxSsid bytes');
  }
  if (p.length > improvMaxPassword) {
    throw ArgumentError.value('***', 'password', 'must be at most $improvMaxPassword bytes');
  }
  final body = [s.length, ...s, p.length, ...p];
  return _packet(_typeRpc, [_cmdWifi, body.length, ...body]);
}

/// The packet that asks the board how far it is (it answers with a state).
Uint8List improvStatePacket() => _packet(_typeRpc, const [0x02, 0]);

/// Something the board said.
sealed class ImprovMessage {
  const ImprovMessage();
}

final class ImprovState extends ImprovMessage {
  static const ready = 0x02, provisioning = 0x03, provisioned = 0x04;
  final int state;
  const ImprovState(this.state);
}

final class ImprovError extends ImprovMessage {
  static const invalidPacket = 0x01, unknownCommand = 0x02, unableToConnect = 0x03;
  final int code;
  const ImprovError(this.code);
}

/// The answer to a command: for the Wi-Fi command, the board's address.
final class ImprovResult extends ImprovMessage {
  final int command;
  final List<String> urls;
  const ImprovResult(this.command, this.urls);
}

/// Picks Improv packets out of what the serial port gives, which also has
/// the board's log text and arrives in pieces.
class ImprovReader {
  static const _maxBuffer = 4096;
  final _buf = <int>[];
  final _head = ascii.encode(_header);

  List<ImprovMessage> add(List<int> bytes) {
    _buf.addAll(bytes);
    final out = <ImprovMessage>[];
    while (true) {
      final at = _find();
      if (at < 0) {
        // Keep only a tail that could be the start of a header.
        if (_buf.length > _head.length) _buf.removeRange(0, _buf.length - _head.length);
        break;
      }
      if (at > 0) _buf.removeRange(0, at);
      if (_buf.length < 9) break;
      final len = _buf[8];
      if (_buf.length < 10 + len) break;
      final sum = _buf.sublist(0, 9 + len).fold<int>(0, (s, v) => s + v) & 0xFF;
      if (sum != _buf[9 + len]) {
        _buf.removeAt(0); // not a real packet: look further
        continue;
      }
      final msg = _decode(_buf[7], _buf.sublist(9, 9 + len));
      if (msg != null) out.add(msg);
      _buf.removeRange(0, 10 + len);
    }
    if (_buf.length > _maxBuffer) _buf.clear();
    return out;
  }

  int _find() {
    outer:
    for (var i = 0; i + _head.length <= _buf.length; i++) {
      for (var k = 0; k < _head.length; k++) {
        if (_buf[i + k] != _head[k]) continue outer;
      }
      return i;
    }
    return -1;
  }

  static ImprovMessage? _decode(int type, List<int> d) {
    switch (type) {
      case _typeState:
        return d.isEmpty ? null : ImprovState(d[0]);
      case _typeError:
        return d.isEmpty ? null : ImprovError(d[0]);
      case _typeResult:
        if (d.length < 2) return null;
        final urls = <String>[];
        var i = 2;
        while (i < d.length) {
          final n = d[i];
          if (i + 1 + n > d.length) break;
          urls.add(utf8.decode(d.sublist(i + 1, i + 1 + n), allowMalformed: true));
          i += 1 + n;
        }
        return ImprovResult(d[0], urls);
      default:
        return null;
    }
  }
}

/// The host part of the board's address ("http://192.168.1.115" -> the IP).
String? improvHost(String url) {
  final u = Uri.tryParse(url);
  if (u == null || u.host.isEmpty) return null;
  return u.hasPort ? '${u.host}:${u.port}' : u.host;
}
