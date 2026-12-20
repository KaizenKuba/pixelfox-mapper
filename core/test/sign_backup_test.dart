import 'dart:convert';
import 'dart:typed_data';

import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

Uint8List _b(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  group('which files go in the backup', () {
    test('takes the sign files from the board listing', () {
      final names = backupFileNames([
        {'name': 'cfg.json', 'size': 3000},
        {'name': '/presets.json', 'size': 900},
        {'name': 'ledmap.json', 'size': 20000},
        {'name': 'pfstudio.bin', 'size': 60000},
        {'name': 'pfphoto.jpg', 'size': 90000},
        {'name': 'wsec.json', 'size': 200},
        {'name': 'edit.htm', 'size': 30000},
      ]);
      expect(names, containsAll(['/cfg.json', '/presets.json', '/ledmap.json', '/pfstudio.bin', '/pfphoto.jpg']));
      // Wi-Fi passwords never leave the board.
      expect(names, isNot(contains('/wsec.json')));
      expect(names, isNot(contains('/edit.htm')));
    });

    test('without a listing it asks for the known files', () {
      final names = backupFileNames(null);
      expect(names, containsAll(['/cfg.json', '/presets.json', '/ledmap.json', '/pfgroups.json', '/pfclient.json']));
      expect(names, isNot(contains('/wsec.json')));
    });

    test('ignores folders, odd names and huge files', () {
      final names = backupFileNames([
        {'name': '../x.json', 'size': 10},
        {'name': 'a/b.json', 'size': 10},
        {'name': 'ledmap2.json', 'size': 10},
        {'name': 'big.json', 'size': 5 * 1024 * 1024},
      ]);
      expect(names, ['/ledmap2.json']);
    });
  });

  group('backup file', () {
    final b = SignBackup(
      signName: 'PIXEL FOX',
      firmware: '0.15.0-pf0.20',
      ledCount: 190,
      created: DateTime.utc(2026, 12, 20, 21),
      files: {'/cfg.json': _b('{"id":{"name":"PIXEL FOX"}}'), '/pfstudio.bin': Uint8List.fromList([0, 1, 2, 255])},
    );

    test('saves and opens with every byte', () {
      final back = SignBackup.decode(b.encode());
      expect(back.signName, 'PIXEL FOX');
      expect(back.ledCount, 190);
      expect(back.firmware, '0.15.0-pf0.20');
      expect(back.created, DateTime.utc(2026, 12, 20, 21));
      expect(back.files.keys, ['/cfg.json', '/pfstudio.bin']);
      expect(back.files['/pfstudio.bin'], [0, 1, 2, 255]);
    });

    test('a file that is not a backup gives a clear error', () {
      expect(() => SignBackup.decode(_b('hello')), throwsFormatException);
      expect(() => SignBackup.decode(_b('{"kind":"other"}')), throwsFormatException);
    });

    test('opening drops unsafe names', () {
      final text = utf8.decode(b.encode()).replaceFirst('/pfstudio.bin', '/../../wsec.json');
      final back = SignBackup.decode(_b(text));
      expect(back.files.keys, ['/cfg.json']);
    });

    test('restore order puts the settings last, so the board reboots with everything in place', () {
      final full = SignBackup(
          signName: 's',
          firmware: '',
          ledCount: 0,
          created: DateTime.utc(2026),
          files: {'/cfg.json': _b('{}'), '/ledmap.json': _b('{}'), '/presets.json': _b('{}')});
      expect(full.restoreOrder(), ['/ledmap.json', '/presets.json', '/cfg.json']);
      expect(full.restoreOrder(settings: false), ['/ledmap.json', '/presets.json']);
    });
  });

  group('opening a backup from someone else', () {
    Uint8List backupWith(Map<String, Object> files) => _b(jsonEncode({'kind': 'pixelfox-backup', 'files': files}));

    test('keeps only sign data', () {
      final back = SignBackup.decode(backupWith({
        '/ledmap.json': base64.encode([1]),
        '/pfstudio.bin': base64.encode([2]),
        '/index.htm': base64.encode([3]),
        '/favicon.ico': base64.encode([4]),
        '/.': base64.encode([5]),
        '/${'a' * 40}.json': base64.encode([6]),
      }));
      expect(back.files.keys, ['/ledmap.json', '/pfstudio.bin']);
    });

    test('skips a file bigger than the board and refuses a backup bigger than its memory', () {
      final big = base64.encode(Uint8List(1024 * 1024 + 10));
      expect(SignBackup.decode(backupWith({'/pfstudio.bin': big})).files, isEmpty);
      final part = base64.encode(Uint8List(800 * 1024));
      expect(() => SignBackup.decode(backupWith({'/pfa.bin': part, '/pfb.bin': part})), throwsFormatException);
    });
  });
}
