import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'color_image.dart';
import 'decoder.dart';
import 'rgb_scan.dart';

/// Brightness numbers of one scan photo, so a failed scan can be
/// understood from far away (instead of guessing).
class PhotoStats {
  final double meanY;
  final int maxY;

  /// Share of the LED pixels that are burnt out (a colour channel at
  /// 250 or more: the camera can't tell colours apart there).
  final double burnt;

  const PhotoStats(this.meanY, this.maxY, this.burnt);

  factory PhotoStats.of(ColorImage p, List<int> ledPixels) {
    var sum = 0, mx = 0;
    for (final v in p.y) {
      sum += v;
      if (v > mx) mx = v;
    }
    var hot = 0;
    for (final i in ledPixels) {
      final yy = p.y[i], du = p.u[i] - 128, dv = p.v[i] - 128;
      final r = yy + 1.402 * dv, g = yy - 0.344 * du - 0.714 * dv, b = yy + 1.772 * du;
      if (r >= 250 || g >= 250 || b >= 250) hot++;
    }
    return PhotoStats(sum / p.y.length, mx, ledPixels.isEmpty ? 0 : hot / ledPixels.length);
  }

  Map<String, Object> toJson() => {
        'meanY': double.parse(meanY.toStringAsFixed(1)),
        'maxY': maxY,
        'burnt': double.parse(burnt.toStringAsFixed(3)),
      };
}

/// The scan report the user can send ("Enviar informe del escaneo").
/// One look of the live preview: the exposure offset (EV) the camera had
/// and what the photo showed.
class ExposureSample {
  final double ev;
  final double room;
  final int spots;
  final double burnt;

  const ExposureSample(this.ev, this.room, this.spots, this.burnt);

  Map<String, Object?> toJson() => {
        'ev': double.parse(ev.toStringAsFixed(2)),
        'room': double.parse(room.toStringAsFixed(1)),
        'spots': spots,
        'burnt': double.parse(burnt.toStringAsFixed(3)),
      };
}

/// Does moving the exposure slider really change the picture?
///
/// Compares the room brightness at the darkest and the brightest EV seen.
/// True as soon as a move of at least [minMove] EV made the room [minDrop]
/// (as a share) darker: some phones (Samsung A34) only go down to -2 EV,
/// so a short move is all there is. False only after a move of [minSpan]
/// EV changed nothing: that camera ignores the exposure offset. Null when
/// it can't be told yet.
bool? sliderDarkens(
  List<ExposureSample> log, {
  double minSpan = 1.5,
  double minMove = 0.5,
  double minDrop = 0.2,
}) {
  if (log.isEmpty) return null;
  var lo = log.first, hi = log.first;
  for (final s in log) {
    if (s.ev < lo.ev) lo = s;
    if (s.ev > hi.ev) hi = s;
  }
  final span = hi.ev - lo.ev;
  if (span < minMove) return null;
  // A room already black at both ends tells nothing either.
  if (hi.room < 8) return null;
  if (lo.room <= hi.room * (1 - minDrop)) return true;
  return span >= minSpan ? false : null;
}

class ScanReport {
  final String appVersion;
  final String method;
  final int ledCount;
  final ScanResult result;
  final RgbScanOutcome? colour;
  final List<PhotoStats> photos;

  /// Camera exposure offset the user chose (EV), scan LED level.
  final double exposureOffset;
  final int level;
  final int tries;

  /// Phone make and model, e.g. "samsung SM-A346M (Android 14)".
  final String device;

  /// Lowest and highest EV the camera offers (equal = no exposure control).
  final (double, double)? exposureRange;

  /// How the preview looked while the user moved the slider.
  final List<ExposureSample> exposureLog;

  const ScanReport({
    required this.appVersion,
    required this.method,
    required this.ledCount,
    required this.result,
    required this.photos,
    this.colour,
    this.exposureOffset = 0,
    this.level = 0,
    this.tries = 1,
    this.device = '',
    this.exposureRange,
    this.exposureLog = const [],
  });

  /// See [sliderDarkens].
  bool? get sliderWorks => sliderDarkens(exposureLog);

  /// Short summary, e.g. "187 de 190 · 2 completados · se movió 3 px".
  int get guessed => result.found.values.where((p) => p.guessed).length;

  int get maxMove {
    var m = 0;
    for (final (dx, dy) in colour?.shifts ?? const <(int, int)>[]) {
      final d = dx.abs() > dy.abs() ? dx.abs() : dy.abs();
      if (d > m) m = d;
    }
    return m;
  }

  Map<String, Object?> toJson() => {
        'app': appVersion,
        'method': method,
        'leds': ledCount,
        'found': result.found.length - guessed,
        'guessed': guessed,
        'missing': result.missing,
        'invalidCodes': result.invalidCodes,
        'tries': tries,
        'device': device,
        'exposureOffset': exposureOffset,
        if (exposureRange != null) 'exposureRange': [exposureRange!.$1, exposureRange!.$2],
        'sliderDarkens': sliderWorks,
        'exposureLog': [for (final e in exposureLog) e.toJson()],
        'level': level,
        'photoSize': [result.imageWidth, result.imageHeight],
        if (colour != null) ...{
          'litThreshold': colour!.litThreshold,
          'litPixels': colour!.litPixels,
          'checkFailures': colour!.checkFailures,
          'moved': [for (final (dx, dy) in colour!.shifts) [dx, dy]],
          'colours': colour!.calibration.toJson(),
        },
        'photos': [for (final p in photos) p.toJson()],
        'points': {
          for (final e in result.found.entries)
            '${e.key}': [
              double.parse(e.value.x.toStringAsFixed(1)),
              double.parse(e.value.y.toStringAsFixed(1)),
              double.parse(e.value.confidence.toStringAsFixed(2)),
              if (e.value.guessed) 'g',
            ],
        },
      };

  String toJsonText() => const JsonEncoder.withIndent(' ').convert(toJson());
}

/// All scan photos side by side in one JPEG (4 per row, numbered by
/// position), small enough to send by e-mail.
Uint8List scanContactSheet(List<ColorImage> photos, {int tileWidth = 320}) {
  if (photos.isEmpty) throw ArgumentError('no photos');
  final first = photos.first;
  final th = (first.height * tileWidth / first.width).round();
  const cols = 4;
  final rows = (photos.length + cols - 1) ~/ cols;
  final sheet = img.Image(width: cols * tileWidth, height: rows * th);
  for (var k = 0; k < photos.length; k++) {
    final p = photos[k];
    final rgb = p.toRgb();
    final src = img.Image.fromBytes(width: p.width, height: p.height, bytes: rgb.buffer, numChannels: 3);
    final t = img.copyResize(src, width: tileWidth, height: th);
    img.compositeImage(sheet, t, dstX: (k % cols) * tileWidth, dstY: (k ~/ cols) * th);
    img.drawString(sheet, '${k + 1}',
        font: img.arial14, x: (k % cols) * tileWidth + 4, y: (k ~/ cols) * th + 2,
        color: img.ColorRgb8(255, 255, 0));
  }
  return img.encodeJpg(sheet, quality: 82);
}

/// One HTML file with the photo sheet and the numbers, easy to send by
/// WhatsApp or e-mail and to open on any computer.
String _exposureLine(ScanReport r) {
  final range = r.exposureRange;
  if (range == null) return 'barrita ☀: sin datos';
  if (range.$1 >= range.$2) return 'este teléfono <b>no deja</b> cambiar la luz de la cámara';
  final head = 'barrita ☀ de ${range.$1.toStringAsFixed(1)} a ${range.$2.toStringAsFixed(1)}, '
      'escaneó en ${r.exposureOffset.toStringAsFixed(1)}';
  return switch (r.sliderWorks) {
    true => '$head · la barrita <b>sí oscurece</b> la imagen',
    false => '$head · la barrita <b>no oscurece</b> la imagen',
    null => '$head · no se movió la barrita lo bastante para saber si oscurece',
  };
}

String scanReportHtml(ScanReport r, Uint8List sheetJpg) {
  final j = r.toJson();
  String esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  final missing = (j['missing'] as List).length;
  return '''<!DOCTYPE html>
<html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Pixel Fox · informe del escaneo</title>
<style>body{font-family:system-ui,sans-serif;margin:16px;background:#14110f;color:#f3ede6}
img{max-width:100%;border-radius:8px}pre{background:#221d19;padding:12px;border-radius:8px;overflow:auto;font-size:12px}
b{color:#ff8a3d}</style></head><body>
<h2>Pixel Fox · informe del escaneo</h2>
<p><b>${j['found']}</b> encontrados, <b>${j['guessed']}</b> completados, <b>$missing</b> faltan de ${j['leds']} LED ·
método ${esc('${j['method']}')} · app ${esc(r.appVersion)} · intento ${r.tries} · se movió ${r.maxMove} px</p>
<p>Teléfono: <b>${esc(r.device.isEmpty ? '?' : r.device)}</b> · ${_exposureLine(r)}</p>
<img src="data:image/jpeg;base64,${base64Encode(sheetJpg)}" alt="fotos del escaneo">
<pre>${esc(r.toJsonText())}</pre>
</body></html>
''';
}
