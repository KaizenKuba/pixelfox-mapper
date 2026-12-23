import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../file_out.dart';
import '../scan/rig.dart';
import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../version.dart';
import '../wled/wled_client.dart';
import 'result_screen.dart';

/// Colour scan (v0.34): works with the workshop light on.
///
/// 1. Preparation: the sign shows all green and the user lowers the
///    camera light with the slider until the room looks black and only
///    the green dots are left; a live counter says how many dots the
///    camera sees.
/// 2. Scan: about 8 photos in red / green / blue ([RgbScanPlan]).
/// 3. Result: "scan only the missing ones" (keeps the camera as it is),
///    "completar" for short gaps and a report to send.
class RgbScanScreen extends StatefulWidget {
  final int ledCount;
  final ScanRig rig;
  final CameraController? camera;
  final WledClient? wled;

  const RgbScanScreen({
    super.key,
    required this.ledCount,
    required this.rig,
    this.camera,
    this.wled,
  });

  @override
  State<RgbScanScreen> createState() => _RgbScanScreenState();
}

class _RgbScanScreenState extends State<RgbScanScreen> with LangAware {
  /// Scan brightness of the LEDs (0..255): bright enough to see, dim
  /// enough not to burn out on the photo. Lowered by itself when the
  /// camera is at its darkest and the dots still come out white.
  int _level = scanLevelMax;

  /// Looks to skip after the LED light changed (the camera settles).
  int _settle = 0;
  static const _checkEvery = Duration(milliseconds: 700);

  late final RgbScanPlan _plan = RgbScanPlan(widget.ledCount);
  double _ev = -2, _lo = -4, _hi = 2;
  PreviewCheck? _check;

  /// What the preview showed at each slider position (for the report and
  /// to tell when this camera ignores the slider).
  final List<ExposureSample> _exposureLog = [];
  static const _maxSamples = 60;
  ui.Image? _simView;
  Timer? _timer;
  bool _ready = false;
  bool _running = false;
  bool _evChosen = false;

  /// Bumped on every preview start and on leaving: a stale start (or a
  /// scan still running when the screen closes) stops instead of
  /// touching the sign.
  int _gen = 0;
  String _status = '';
  int _done = 0, _total = 0, _tries = 0;

  // The scan so far (kept for "scan only the missing ones").
  ScanResult? _base;
  GrayImage? _background;
  List<ColorImage> _lastPhotos = const [];
  RgbScanOutcome? _lastOutcome;

  @override
  void initState() {
    super.initState();
    if (widget.camera != null) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    unawaited(_startPreview());
  }

  @override
  void dispose() {
    _gen++;
    _timer?.cancel();
    widget.wled?.release();
    unawaited(widget.rig.finish());
    SystemChrome.setPreferredOrientations([]);
    super.dispose();
  }

  Future<void> _startPreview() async {
    final gen = ++_gen;
    _timer?.cancel();
    if (mounted) setState(() => _ready = false);
    try {
      await widget.rig.startPreview(_plan.rgb(1, level: _level));
      if (gen != _gen) return;
      final (lo, hi) = await widget.rig.exposureRange();
      // First time: start well below the automatic exposure (in a lit
      // workshop that is where the dots stand out). Later: keep what the
      // user chose.
      final start = _evChosen ? _ev.clamp(lo, hi) : (lo * 0.6).clamp(lo, hi);
      await widget.rig.setExposure(start);
      if (!mounted || gen != _gen) return;
      setState(() {
        _lo = lo;
        _hi = hi;
        _ev = start;
        _evChosen = true;
        _ready = true;
        _status = '';
      });
      _timer?.cancel();
      _timer = Timer.periodic(_checkEvery, (_) => unawaited(_look()));
    } on Exception catch (e) {
      if (mounted && gen == _gen) {
        setState(() => _status = '${S.of('error')}: $e');
      }
    }
  }

  Future<void> _look() async {
    final f = widget.rig.previewFrame();
    if (f == null || _running) return;
    final small = f.width > 600 ? f.downscale(2) : f;
    final c = PreviewCheck.of(small);
    _logExposure(c);
    await _adjustLevel(c);
    final view = widget.camera == null ? await _toUiImage(small) : null;
    if (mounted) {
      setState(() {
        _check = c;
        if (view != null) _simView = view;
      });
    }
  }

  /// Dims the scan LEDs when even the darkest camera setting shows them
  /// white (see [nextScanLevel]).
  Future<void> _adjustLevel(PreviewCheck c) async {
    if (_settle > 0) {
      _settle--;
      return;
    }
    if (_running || _adjusting != null) return;
    final atMin = _noExposure || _ev <= _lo + 0.05;
    final next = nextScanLevel(_level, c, sliderAtMin: atMin);
    if (next == _level) return;
    setState(() => _level = next);
    _settle = 2;
    final job = _showLevel(_gen);
    _adjusting = job;
    try {
      await job;
    } finally {
      if (identical(_adjusting, job)) _adjusting = null;
    }
  }

  /// A level change still being sent to the sign (the scan waits for it).
  Future<void>? _adjusting;

  Future<void> _showLevel(int gen) async {
    try {
      await widget.rig.startPreview(_plan.rgb(1, level: _level));
      if (gen != _gen || _running || _noExposure) return;
      await widget.rig.setExposure(_ev);
    } on Exception {
      // Keep looking: the next preview frame tells again.
    } finally {
      // Left the screen meanwhile: the preview frame must not stay on.
      if (gen != _gen && !mounted) widget.wled?.release();
    }
  }

  /// Keeps one sample per slider position (the latest look there).
  void _logExposure(PreviewCheck c) {
    final ev = double.parse(_ev.toStringAsFixed(1));
    _exposureLog.removeWhere((e) => e.ev == ev);
    _exposureLog.add(ExposureSample(ev, c.room, c.spots, c.burnt));
    if (_exposureLog.length > _maxSamples) _exposureLog.removeAt(0);
  }

  /// The camera offers no exposure control at all.
  bool get _noExposure => _lo >= _hi;

  Future<void> _setEv(double v) async {
    setState(() => _ev = v);
    try {
      await widget.rig.setExposure(v);
    } on Exception {
      // This camera can't change it: the scan still works without.
    }
  }

  /// Scans all LEDs, or only [only] (keeping what was found before).
  Future<void> _scan({List<int>? only}) async {
    final base = only == null ? null : _base;
    if (only == null) {
      _base = null;
      _background = null;
    }
    // A re-scan lights a few found LEDs too, to line the two scans up.
    final anchors = base == null ? const <int>[] : anchorLeds(base);
    final leds = only == null ? null : ({...only, ...anchors}.toList()..sort());
    final plan = leds == null ? _plan : RgbScanPlan.only(leds, widget.ledCount);
    final gen = _gen;
    _timer?.cancel();
    setState(() {
      _running = true;
      _done = 0;
      _total = plan.photoCount;
      _status = S.of('locking');
    });
    try {
      // A dimmer LED light still on its way must land before the lock.
      final pending = _adjusting;
      if (pending != null) await pending;
      if (!mounted || gen != _gen) return;
      if (only == null) await widget.rig.lockForScan();
      final photos = <ColorImage>[];
      for (var i = 0; i < plan.photoCount; i++) {
        if (!mounted || gen != _gen) return;
        setState(
          () => _status =
              '${S.of('photo')} ${i + 1} ${S.of('of')} ${plan.photoCount}',
        );
        photos.add(
          await widget.rig.shootColor(
            plan.rgb(i, level: _level),
            i + 100 * _tries,
          ),
        );
        if (mounted) setState(() => _done = i + 1);
      }
      if (!mounted || gen != _gen) return;
      // Stop the scan colours on the sign while the result is shown.
      widget.wled?.release();
      setState(() => _status = S.of('decoding'));
      final outcome = await compute(_decode, (
        plan.leds,
        widget.ledCount,
        photos,
      ));
      if (!mounted || gen != _gen) return;
      _tries++;
      final result = base == null
          ? outcome.result
          : mergeScans(base, alignScan(base, outcome.result));
      _base = result;
      _background ??= photos[1].gray;
      _lastPhotos = photos;
      _lastOutcome = outcome;
      if (!mounted) return;
      await _showResult(result);
    } on Exception catch (e) {
      if (mounted && gen == _gen) {
        setState(() => _running = false);
        // Exposure was locked: free it and show the live view again.
        await _startPreview();
        if (mounted) setState(() => _status = '${S.of('error')}: $e');
      }
    }
  }

  static RgbScanOutcome _decode((List<int>, int, List<ColorImage>) a) =>
      RgbScanDecoder(RgbScanPlan.only(a.$1, a.$2)).decode(a.$3);

  Future<void> _showResult(ScanResult result) async {
    final completed = fillGaps(result);
    final next = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => ResultScreen(
          result: result,
          completed: guessedCount(completed) > 0 ? completed : null,
          fullPhoto: _background!,
          wled: widget.wled,
          canScanMissing: true,
          onReport: (ctx, shown) => _sendReport(ctx, shown),
        ),
      ),
    );
    if (!mounted) return;
    final missing = result.missing;
    if (next == ResultScreen.scanMissing && missing.isNotEmpty) {
      await _scan(only: missing);
      return;
    }
    // Back = start again: new preview, exposure free again.
    setState(() {
      _running = false;
      _base = null;
      _background = null;
      _status = '';
    });
    await _startPreview();
  }

  Future<void> _sendReport(BuildContext ctx, ScanResult shown) async {
    final photos = _lastPhotos;
    if (photos.isEmpty) return;
    final lit = _litPixels(photos);
    final report = ScanReport(
      appVersion: appVersion,
      method: 'rgb',
      ledCount: widget.ledCount,
      result: shown,
      colour: _lastOutcome,
      photos: [for (final p in photos) PhotoStats.of(p, lit)],
      exposureOffset: double.parse(_ev.toStringAsFixed(2)),
      level: _level,
      tries: _tries,
      device: await widget.rig.deviceName(),
      exposureRange: (_lo, _hi),
      exposureLog: List.of(_exposureLog),
    );
    if (!ctx.mounted) return;
    final html = scanReportHtml(report, scanContactSheet(photos));
    await saveOrShare(
      ctx,
      Uint8List.fromList(utf8.encode(html)),
      'informe-escaneo.html',
      mime: 'text/html',
      extension: 'html',
    );
  }

  /// Pixels clearly lit in the all-green photo.
  static List<int> _litPixels(List<ColorImage> photos) {
    final dark = photos[0], full = photos[1];
    return [
      for (var i = 0; i < full.y.length; i++)
        if (full.y[i] - dark.y[i] > 40) i,
    ];
  }

  static Future<ui.Image> _toUiImage(ColorImage c) async {
    final rgb = c.toRgb();
    final n = c.width * c.height;
    final rgba = Uint8List(n * 4);
    for (var i = 0; i < n; i++) {
      rgba[i * 4] = rgb[i * 3];
      rgba[i * 4 + 1] = rgb[i * 3 + 1];
      rgba[i * 4 + 2] = rgb[i * 3 + 2];
      rgba[i * 4 + 3] = 255;
    }
    final buf = await ui.ImmutableBuffer.fromUint8List(rgba);
    final desc = ui.ImageDescriptor.raw(
      buf,
      width: c.width,
      height: c.height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await desc.instantiateCodec();
    return (await codec.getNextFrame()).image;
  }

  String _hint(PreviewCheck? c) {
    if (c == null) return tr('Mirando…', 'Looking…');
    if (!c.roomDark && (_noExposure || sliderDarkens(_exposureLog) == false)) {
      return tr(
        'Este teléfono no oscurece la cámara con la barrita: apaga la luz del taller o tapa la ventana',
        'This phone does not darken the camera with the slider: switch off the workshop light',
      );
    }
    if (!c.roomDark) {
      return tr(
        'El taller todavía se ve claro: baja la barrita ☀',
        'The room still looks bright: lower the slider ☀',
      );
    }
    if (c.tooBright) {
      final atMin = _noExposure || _ev <= _lo + 0.05;
      if (atMin && _level > scanLevelMin) {
        return tr(
          'Los LED salen muy fuertes (blancos): los bajo un poco solo, espera un momento',
          'The LEDs come out too strong (white): dimming them by itself, wait a moment',
        );
      }
      if (atMin) {
        return tr(
          'Los LED siguen muy fuertes: aleja un poco el teléfono o apaga una luz que dé al letrero',
          'The LEDs are still too strong: move the phone back a little or switch off a light on the sign',
        );
      }
      return tr(
        'Los LED salen muy fuertes (blancos): baja un poco más la barrita',
        'The LEDs come out too strong (white): lower the slider a bit more',
      );
    }
    if (c.spots < widget.ledCount * 0.75) {
      return tr(
        'Faltan puntos: sube un poco la barrita o acerca el teléfono',
        'Dots are missing: raise the slider a little or move the phone closer',
      );
    }
    return tr(
      '¡Bien! Taller oscuro y puntos claros. Ya puedes escanear.',
      'Good! Dark room, clear dots. You can scan now.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final cam = widget.camera;
    final c = _check;
    final good =
        c != null &&
        c.roomDark &&
        !c.tooBright &&
        c.spots >= widget.ledCount * 0.75;
    return PopScope(
      // Leaving stops a running scan at once (dispose comes only after the
      // closing animation).
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        _gen++;
        _timer?.cancel();
        widget.wled?.release();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            tr(
              'Escaneo a color · ${_plan.photoCount} fotos',
              'Colour scan · ${_plan.photoCount} photos',
            ),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Container(
                      color: Colors.black,
                      alignment: Alignment.center,
                      child: cam != null
                          ? CameraPreview(cam)
                          : _simView != null
                          ? RawImage(image: _simView, fit: BoxFit.contain)
                          : const Icon(
                              Icons.pets,
                              size: 96,
                              color: Colors.white24,
                            ),
                    ),
                  ),
                  if (!_running)
                    Positioned(
                      left: 12,
                      top: 12,
                      child: Chip(
                        avatar: Icon(
                          good ? Icons.check_circle : Icons.blur_on,
                          color: good ? Colors.green : Colors.orange,
                        ),
                        label: Text(
                          c == null
                              ? '…'
                              : tr(
                                  'Veo ${c.spots} puntos de ${widget.ledCount}',
                                  'I see ${c.spots} dots of ${widget.ledCount}',
                                ),
                        ),
                      ),
                    ),
                  if (_ready && !_running && !_noExposure)
                    Positioned(
                      right: 4,
                      top: 24,
                      bottom: 24,
                      child: Column(
                        children: [
                          const Icon(Icons.wb_sunny, color: Colors.white),
                          Expanded(
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: Slider(
                                value: _ev.clamp(_lo, _hi),
                                min: _lo,
                                max: _hi,
                                onChanged: (v) => unawaited(_setEv(v)),
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.nightlight_round,
                            color: Colors.white70,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (_running)
              LinearProgressIndicator(value: _total == 0 ? 0 : _done / _total),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(
                    _running || _status.isNotEmpty
                        ? _status
                        : '${tr('Pon el teléfono quieto (en un soporte o apoyado). Baja la barrita ☀ hasta que el taller se vea negro y sólo queden los puntos verdes.', 'Keep the phone still (on a stand or leaning). Lower the ☀ slider until the room looks black and only the green dots are left.')}\n${_hint(c)}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    icon: const Icon(Icons.play_arrow),
                    label: Text(tr('Escanear', 'Scan')),
                    onPressed: _running || !_ready
                        ? null
                        : () => unawaited(_scan()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
