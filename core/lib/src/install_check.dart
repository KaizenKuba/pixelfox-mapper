import 'dart:typed_data';

import 'studio.dart';

/// Brightness of the white power test (30 %): enough to see dead LEDs and
/// colour drift at the end of the strip without overloading a small supply.
const _whiteLevel = 77;

/// Brightness of the colour steps (50 %): the colour order shows just as
/// well and a big sign stays within its power supply.
const _colourLevel = 128;

/// Brightness of the body of a group in the group step.
const _groupLevel = 90;

enum InstallStepKind { white, red, green, blue, group }

/// One check the installer does with the sign in front of them.
class InstallStep {
  final InstallStepKind kind;
  final StudioGroup? group;
  const InstallStep(this.kind, [this.group]);

  String title({bool es = true}) => switch (kind) {
        InstallStepKind.white => es ? 'Todo blanco (30 %)' : 'All white (30 %)',
        InstallStepKind.red => es ? 'Rojo' : 'Red',
        InstallStepKind.green => es ? 'Verde' : 'Green',
        InstallStepKind.blue => es ? 'Azul' : 'Blue',
        InstallStepKind.group => '${es ? 'Grupo' : 'Group'}: ${group?.name ?? ''}',
      };

  String question({bool es = true}) => switch (kind) {
        InstallStepKind.white => es
            ? '¿Se encienden todos los LED, con el mismo blanco hasta el final? (si al final se ven amarillos, falta inyectar corriente)'
            : 'Are all LEDs on, with the same white to the end? (yellow at the end = add a power feed)',
        InstallStepKind.red => es ? '¿Todo se ve rojo? (si se ve verde, cambia el orden de color a GRB)' : 'Is everything red? (green = set colour order to GRB)',
        InstallStepKind.green => es ? '¿Todo se ve verde?' : 'Is everything green?',
        InstallStepKind.blue => es ? '¿Todo se ve azul?' : 'Is everything blue?',
        InstallStepKind.group => es
            ? '¿Se enciende solo este grupo, con el primer LED verde y el último rojo?'
            : 'Is only this group on, with the first LED green and the last red?',
      };

  /// The colour of the whole sign for this step, or null when the step
  /// lights single LEDs (a group).
  (int, int, int)? get solidColour => switch (kind) {
        InstallStepKind.white => (_whiteLevel, _whiteLevel, _whiteLevel),
        InstallStepKind.red => (_colourLevel, 0, 0),
        InstallStepKind.green => (0, _colourLevel, 0),
        InstallStepKind.blue => (0, 0, _colourLevel),
        InstallStepKind.group => null,
      };

  /// The RGB frame for this step on a sign of [ledCount] LEDs.
  Uint8List frame(int ledCount) {
    final f = Uint8List(ledCount * 3);
    void set(int i, int r, int g, int b) {
      if (i < 0 || i >= ledCount) return;
      f[i * 3] = r;
      f[i * 3 + 1] = g;
      f[i * 3 + 2] = b;
    }

    void all(int r, int g, int b) {
      for (var i = 0; i < ledCount; i++) {
        set(i, r, g, b);
      }
    }

    switch (kind) {
      case InstallStepKind.white:
        all(_whiteLevel, _whiteLevel, _whiteLevel);
      case InstallStepKind.red:
        all(_colourLevel, 0, 0);
      case InstallStepKind.green:
        all(0, _colourLevel, 0);
      case InstallStepKind.blue:
        all(0, 0, _colourLevel);
      case InstallStepKind.group:
        final leds = [for (final i in group?.leds ?? const <int>[]) if (i >= 0 && i < ledCount) i];
        for (final i in leds) {
          set(i, _groupLevel, _groupLevel, _groupLevel);
        }
        if (leds.isNotEmpty) {
          set(leds.first, 0, 255, 0);
          set(leds.last, 255, 0, 0);
        }
    }
    return f;
  }
}

/// The install test: power, colour order, then every LED group (or the
/// whole strip when the sign has no groups).
List<InstallStep> installSteps(int ledCount, List<StudioGroup> groups) => [
      const InstallStep(InstallStepKind.white),
      const InstallStep(InstallStepKind.red),
      const InstallStep(InstallStepKind.green),
      const InstallStep(InstallStepKind.blue),
      if (groups.isEmpty)
        InstallStep(InstallStepKind.group, StudioGroup('all', 'Todos los LED', List.generate(ledCount, (i) => i)))
      else
        for (final g in groups) InstallStep(InstallStepKind.group, g),
    ];

class InstallResult {
  final InstallStep step;
  final bool ok;
  final String note;
  const InstallResult(this.step, this.ok, {this.note = ''});
}

/// What the installer saw, for the handover report.
class InstallReport {
  final String signName;
  final String firmware;
  final int ledCount;
  final DateTime date;
  final List<InstallResult> results;

  InstallReport({
    required this.signName,
    required this.firmware,
    required this.ledCount,
    required this.date,
    required List<InstallResult> results,
  }) : results = List.unmodifiable(results);

  bool get passed => results.isNotEmpty && results.every((r) => r.ok);
  List<InstallResult> get failures => [for (final r in results) if (!r.ok) r];

  InstallReport withResult(int index, InstallResult r) => InstallReport(
        signName: signName,
        firmware: firmware,
        ledCount: ledCount,
        date: date,
        results: [for (var k = 0; k < results.length; k++) k == index ? r : results[k]],
      );
}

/// What goes on the sticker inside the sign: name, how to reach it and
/// what powers it.
class SignLabel {
  final String signName;

  /// The board's address, such as 4.3.2.1 on its own hotspot.
  final String address;
  final String wifiName;

  /// Empty when the installer doesn't want it on the sticker.
  final String wifiPassword;
  final int ledCount;
  final String power;
  final String installed;

  const SignLabel({
    required this.signName,
    required this.address,
    this.wifiName = '',
    this.wifiPassword = '',
    this.ledCount = 0,
    this.power = '',
    this.installed = '',
  });

  String get url => RegExp(r'^https?://').hasMatch(address) ? address : 'http://$address';
}

/// The text of a "join this Wi-Fi" QR code (phones read it from the camera).
String wifiQrText(String ssid, String password) {
  String esc(String v) => v.replaceAllMapped(RegExp(r'[\\;,:"]'), (m) => '\\${m[0]}');
  return password.isEmpty ? 'WIFI:T:nopass;S:${esc(ssid)};;' : 'WIFI:T:WPA;S:${esc(ssid)};P:${esc(password)};;';
}
