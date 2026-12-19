import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The look of the app (v0.12, chosen by the installer in the survey):
/// light like a Mac by default, dark on request (Ajustes), Apple blue.
const appleBlue = Color(0xFF007AFF);
const appleBlueDark = Color(0xFF0A84FF);

/// Light or dark, kept on the PC between sessions.
final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.light);

/// Name shown in the title bar.
const appName = 'Pixel Fox';

File? get _settingsFile {
  if (kIsWeb) return null;
  try {
    final env = Platform.environment;
    if (Platform.isWindows) return File('${env['APPDATA'] ?? env['USERPROFILE'] ?? '.'}\\PixelFox\\ajustes.json');
    if (Platform.isLinux || Platform.isMacOS) return File('${env['HOME'] ?? '.'}/.pixelfox/ajustes.json');
  } catch (_) {}
  return null;
}

Future<void> loadLook() async {
  try {
    final f = _settingsFile;
    if (f == null || !f.existsSync()) return;
    final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    themeMode.value = j['theme'] == 'dark' ? ThemeMode.dark : ThemeMode.light;
  } catch (_) {}
}

Future<void> setDark(bool dark) async {
  themeMode.value = dark ? ThemeMode.dark : ThemeMode.light;
  try {
    final f = _settingsFile;
    if (f == null) return;
    await f.parent.create(recursive: true);
    await f.writeAsString(jsonEncode({'theme': dark ? 'dark' : 'light'}));
  } catch (_) {}
}

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final accent = dark ? appleBlueDark : appleBlue;
  final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: b).copyWith(
    primary: accent,
    onPrimary: Colors.white,
    surface: dark ? const Color(0xFF1C1C1E) : Colors.white,
    surfaceContainerLowest: dark ? const Color(0xFF000000) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF1C1C1E) : const Color(0xFFF7F7F8),
    surfaceContainer: dark ? const Color(0xFF242426) : const Color(0xFFF2F2F4),
    surfaceContainerHigh: dark ? const Color(0xFF2C2C2E) : const Color(0xFFEBEBEE),
    surfaceContainerHighest: dark ? const Color(0xFF3A3A3C) : const Color(0xFFE3E3E7),
    outlineVariant: dark ? const Color(0xFF38383A) : const Color(0xFFE2E2E6),
    onSurfaceVariant: dark ? const Color(0xFFA1A1A6) : const Color(0xFF6E6E73),
  );
  final base = ThemeData(colorScheme: scheme, brightness: b, useMaterial3: true);
  final radius = BorderRadius.circular(9);
  return base.copyWith(
    scaffoldBackgroundColor: dark ? const Color(0xFF161618) : const Color(0xFFF5F5F7),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1, thickness: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? const Color(0xFF1C1C1E) : Colors.white,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: scheme.onSurface),
      shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: radius),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: radius),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainer,
      isDense: true,
      border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: accent, width: 1.5)),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      side: BorderSide(color: scheme.outlineVariant),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      trackHeight: 3,
      inactiveTrackColor: scheme.outlineVariant,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8, elevation: 1),
    ),
    dialogTheme: DialogThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    tooltipTheme: TooltipThemeData(waitDuration: const Duration(milliseconds: 500)),
  );
}
