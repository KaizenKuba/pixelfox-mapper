import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// A USB serial port (the ESP32's COM port), read without waiting.
abstract class SerialLink {
  void write(Uint8List bytes);

  /// What arrived since the last read (maybe nothing).
  Uint8List read();

  void close();
}

/// Opens [port] ("COM5") at 115200 baud, or throws.
typedef SerialOpener = SerialLink Function(String port);

SerialLink openSerial(String port) {
  if (!Platform.isWindows) throw UnsupportedError('USB serial is only on Windows');
  return _WinSerial.open(port);
}

typedef _CreateN = IntPtr Function(Pointer<Utf16>, Uint32, Uint32, Pointer<Void>, Uint32, Uint32, IntPtr);
typedef _CreateD = int Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int, int);
typedef _BuildDcbN = Int32 Function(Pointer<Utf16>, Pointer<Uint8>);
typedef _BuildDcbD = int Function(Pointer<Utf16>, Pointer<Uint8>);
typedef _HandlePtrN = Int32 Function(IntPtr, Pointer<Uint8>);
typedef _HandlePtrD = int Function(int, Pointer<Uint8>);
typedef _IoN = Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>);
typedef _IoD = int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>);
typedef _CloseN = Int32 Function(IntPtr);
typedef _CloseD = int Function(int);

class _WinSerial implements SerialLink {
  static const _genericReadWrite = 0xC0000000, _openExisting = 3;
  static const _dcbBytes = 28, _timeoutBytes = 20, _bufBytes = 4096;
  static const _maxDword = 0xFFFFFFFF;

  final int _h;
  final _IoD _write, _read;
  final _CloseD _close;
  final Pointer<Uint8> _buf = calloc<Uint8>(_bufBytes);
  final Pointer<Uint32> _done = calloc<Uint32>();
  bool _closed = false;

  _WinSerial(this._h, this._write, this._read, this._close);

  static _WinSerial open(String port) {
    final k = DynamicLibrary.open('kernel32.dll');
    final create = k.lookupFunction<_CreateN, _CreateD>('CreateFileW');
    final build = k.lookupFunction<_BuildDcbN, _BuildDcbD>('BuildCommDCBW');
    final getState = k.lookupFunction<_HandlePtrN, _HandlePtrD>('GetCommState');
    final setState = k.lookupFunction<_HandlePtrN, _HandlePtrD>('SetCommState');
    final setTimeouts = k.lookupFunction<_HandlePtrN, _HandlePtrD>('SetCommTimeouts');
    final close = k.lookupFunction<_CloseN, _CloseD>('CloseHandle');
    final name = '\\\\.\\$port'.toNativeUtf16();
    // DTR and RTS off: on an ESP32 board they are the reset / boot wires.
    final mode = 'baud=115200 parity=N data=8 stop=1 dtr=off rts=off'.toNativeUtf16();
    final dcb = calloc<Uint8>(_dcbBytes);
    final to = calloc<Uint8>(_timeoutBytes);
    try {
      final h = create(name, _genericReadWrite, 0, nullptr, _openExisting, 0, 0);
      if (h == 0 || h == -1) throw FileSystemException('Can not open the port (in use by another program?)', port);
      ByteData.sublistView(dcb.asTypedList(_dcbBytes)).setUint32(0, _dcbBytes, Endian.little);
      // Reads return at once with what is there (MAXDWORD, 0, 0).
      ByteData.sublistView(to.asTypedList(_timeoutBytes))
        ..setUint32(0, _maxDword, Endian.little)
        ..setUint32(16, 1000, Endian.little); // write total timeout constant (ms)
      // Start from the port's own settings (XON/XOFF characters, binary
      // mode): SetCommState refuses a DCB built from zeros.
      if (getState(h, dcb) == 0 || build(mode, dcb) == 0 || setState(h, dcb) == 0 || setTimeouts(h, to) == 0) {
        close(h);
        throw FileSystemException('Can not set up the port', port);
      }
      return _WinSerial(h, k.lookupFunction<_IoN, _IoD>('WriteFile'), k.lookupFunction<_IoN, _IoD>('ReadFile'), close);
    } finally {
      for (final p in [name, mode]) {
        calloc.free(p);
      }
      calloc.free(dcb);
      calloc.free(to);
    }
  }

  @override
  void write(Uint8List bytes) {
    if (_closed) throw StateError('closed');
    final p = calloc<Uint8>(bytes.length);
    try {
      p.asTypedList(bytes.length).setAll(0, bytes);
      if (_write(_h, p, bytes.length, _done, nullptr) == 0 || _done.value != bytes.length) {
        throw const FileSystemException('Could not write to the port');
      }
    } finally {
      calloc.free(p);
    }
  }

  @override
  Uint8List read() {
    if (_closed) return Uint8List(0);
    if (_read(_h, _buf, _bufBytes, _done, nullptr) == 0) {
      throw const FileSystemException('Could not read the port');
    }
    return Uint8List.fromList(_buf.asTypedList(_done.value));
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _close(_h);
    calloc.free(_buf);
    calloc.free(_done);
  }
}
