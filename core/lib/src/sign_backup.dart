import 'dart:convert';
import 'dart:typed_data';

/// Files the app asks for when the board does not list its files.
const knownSignFiles = [
  '/cfg.json',
  '/presets.json',
  '/ledmap.json',
  '/pfgroups.json',
  '/pfclient.json',
  '/pfshow.json',
  '/pfstudio.bin',
  '/pfpaint.txt',
  '/pfphoto.jpg',
  '/pfphoto.json',
];

/// Board files that never go in a backup: Wi-Fi passwords and the web UI.
const _neverBackUp = {'/wsec.json', '/edit.htm', '/edit.htm.gz', '/index.htm', '/skin.css'};

/// Biggest single file kept (the ESP32 file system is about 1 MB).
const _maxFileBytes = 2 * 1024 * 1024;

const _kind = 'pixelfox-backup';
const _formatVersion = 1;

/// A safe name for a file on the board: "/name.ext", no folders.
String? _safeName(String raw) {
  final n = raw.startsWith('/') ? raw : '/$raw';
  if (!RegExp(r'^/[A-Za-z0-9_.-]+$').hasMatch(n) || n.contains('..')) return null;
  return _neverBackUp.contains(n.toLowerCase()) ? null : n;
}

/// The board files to save, from WLED's file list (`/edit?list=/`, entries
/// with name and size). Without a list, the files the app itself writes.
List<String> backupFileNames(List<Map<String, dynamic>>? listing) {
  if (listing == null) return knownSignFiles;
  final out = <String>[];
  for (final f in listing) {
    final name = _safeName('${f['name'] ?? ''}');
    final size = (f['size'] as num?)?.toInt() ?? 0;
    if (name == null || size > _maxFileBytes) continue;
    if (!name.endsWith('.json') && !name.startsWith('/pf')) continue;
    out.add(name);
  }
  return out;
}

/// Everything that makes a sign: settings, presets, map, groups, show,
/// client mode and photo, in one file. Restoring it on a new or reset
/// board brings the sign back (Wi-Fi passwords are not included).
class SignBackup {
  final String signName;
  final String firmware;
  final int ledCount;
  final DateTime created;
  final Map<String, Uint8List> files;

  SignBackup({
    required this.signName,
    required this.firmware,
    required this.ledCount,
    required this.created,
    required Map<String, Uint8List> files,
  }) : files = Map.unmodifiable(files);

  Uint8List encode() => Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent(' ').convert({
        'kind': _kind,
        'version': _formatVersion,
        'sign': signName,
        'firmware': firmware,
        'leds': ledCount,
        'created': created.toUtc().toIso8601String(),
        'files': {for (final e in files.entries) e.key: base64.encode(e.value)},
      })));

  factory SignBackup.decode(Uint8List bytes) {
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const FormatException('No es un respaldo de Pixel Fox');
    }
    if (j is! Map || j['kind'] != _kind) throw const FormatException('No es un respaldo de Pixel Fox');
    final raw = j['files'];
    final files = <String, Uint8List>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        final name = _safeName('${e.key}');
        if (name == null || e.value is! String) continue;
        files[name] = base64.decode(e.value as String);
      }
    }
    return SignBackup(
      signName: '${j['sign'] ?? ''}',
      firmware: '${j['firmware'] ?? ''}',
      ledCount: (j['leds'] as num?)?.toInt() ?? 0,
      created: DateTime.tryParse('${j['created']}') ?? DateTime.utc(1970),
      files: files,
    );
  }

  /// Files to upload, settings (cfg.json) last because the board applies
  /// them at the reboot after the restore. [settings] false keeps the
  /// board's own settings (name, LED pins, Wi-Fi).
  List<String> restoreOrder({bool settings = true}) => [
        for (final n in files.keys)
          if (n != '/cfg.json') n,
        if (settings && files.containsKey('/cfg.json')) '/cfg.json',
      ];
}
