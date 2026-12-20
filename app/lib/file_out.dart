import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart' as share;

bool get isDesktop => !kIsWeb && !(Platform.isAndroid || Platform.isIOS);

/// Saves [bytes] where the user picks (PC) or hands them to the share
/// sheet (phone: WhatsApp, mail, Drive). Returns the saved path on a PC,
/// null when cancelled or shared.
Future<String?> saveOrShare(BuildContext context, Uint8List bytes, String name,
    {required String mime, required String extension}) async {
  if (!isDesktop) {
    await _share(context, bytes, name, mime);
    return null;
  }
  final loc = await getSaveLocation(
      suggestedName: name, acceptedTypeGroups: [XTypeGroup(label: extension.toUpperCase(), extensions: [extension])]);
  if (loc == null) return null;
  final path = loc.path.toLowerCase().endsWith('.$extension') ? loc.path : '${loc.path}.$extension';
  await File(path).writeAsBytes(bytes);
  return path;
}

Future<void> _share(BuildContext context, Uint8List bytes, String name, String mime) async {
  final dir = await Directory.systemTemp.createTemp('pfshare');
  try {
    final path = '${dir.path}/$name';
    await File(path).writeAsBytes(bytes);
    if (!context.mounted) return;
    // iPad shows the sheet as a popover and needs a place to point at.
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null ? const Rect.fromLTWH(0, 0, 1, 1) : box.localToGlobal(Offset.zero) & box.size;
    await share.SharePlus.instance
        .share(share.ShareParams(files: [share.XFile(path, mimeType: mime)], subject: name, sharePositionOrigin: origin));
  } finally {
    // iOS does not clean its temp folder; on Android the target app may
    // still read the file after the sheet closes, and the cache is cleaned.
    if (Platform.isIOS) await dir.delete(recursive: true);
  }
}

/// A name safe for any file system.
String safeFileName(String s) {
  final t = s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim();
  return t.isEmpty ? 'letrero' : t;
}
