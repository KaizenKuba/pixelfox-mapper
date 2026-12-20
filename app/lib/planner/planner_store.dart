import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

/// Where the planner keeps its files on this computer:
/// `%APPDATA%\PixelFox\` on Windows, `~/.pixelfox/` elsewhere.
///
/// * `Componentes.json`: the installer's own and changed library items
///   plus the ids of default items he deleted (the defaults themselves
///   come with the app, so new versions can add items),
/// * `Empresa.json`: company data and logo for the quote,
/// * `Planificador-ultimo.pfplan`: the plan open when the app closed.
class PlannerStore {
  static Directory? get dir {
    if (kIsWeb) return null;
    try {
      final env = Platform.environment;
      if (Platform.isWindows) return Directory('${env['APPDATA'] ?? env['USERPROFILE'] ?? '.'}\\PixelFox');
      if (Platform.isAndroid || Platform.isIOS) return null;
      return Directory('${env['HOME'] ?? '.'}/.pixelfox');
    } catch (_) {
      return null;
    }
  }

  static File? _file(String name) {
    final d = dir;
    return d == null ? null : File('${d.path}${Platform.pathSeparator}$name');
  }

  static String get libraryPath => _file('Componentes.json')?.path ?? 'Componentes.json';

  static Set<String> _deleted = {};

  static Future<ComponentLibrary> loadLibrary() async {
    try {
      final f = _file('Componentes.json');
      if (f == null || !f.existsSync()) return defaultLibrary();
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      _deleted = {for (final d in (j['deleted'] as List? ?? const [])) '$d'};
      final items = [
        for (final e in (j['items'] as List? ?? const [])) Component.fromJson((e as Map).cast<String, dynamic>())
      ];
      return ComponentLibrary.merge(defaultComponents, items, _deleted);
    } catch (_) {
      return defaultLibrary();
    }
  }

  static Future<void> saveLibrary(ComponentLibrary lib) async {
    final f = _file('Componentes.json');
    if (f == null) return;
    final ids = {for (final c in lib.items) c.id};
    _deleted = {for (final d in defaultComponents) if (!ids.contains(d.id)) d.id};
    await f.parent.create(recursive: true);
    await f.writeAsString(const JsonEncoder.withIndent(' ').convert({
      'version': 1,
      'deleted': _deleted.toList(),
      'items': [for (final c in lib.items) if (c.custom) c.toJson()],
    }));
  }

  static Future<CompanyProfile> loadCompany() async {
    try {
      final f = _file('Empresa.json');
      if (f == null || !f.existsSync()) return const CompanyProfile();
      return CompanyProfile.fromJson((jsonDecode(await f.readAsString()) as Map).cast());
    } catch (_) {
      return const CompanyProfile();
    }
  }

  static Future<void> saveCompany(CompanyProfile c) async {
    final f = _file('Empresa.json');
    if (f == null) return;
    await f.parent.create(recursive: true);
    await f.writeAsString(jsonEncode(c.toJson()));
  }

  static Future<SignPlan?> loadLast() async {
    try {
      final f = _file('Planificador-ultimo.pfplan');
      if (f == null || !f.existsSync()) return null;
      return SignPlan.fromJsonText(await f.readAsString());
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveLast(SignPlan p) async {
    try {
      final f = _file('Planificador-ultimo.pfplan');
      if (f == null) return;
      await f.parent.create(recursive: true);
      await f.writeAsString(p.toJsonText());
    } catch (_) {}
  }
}
