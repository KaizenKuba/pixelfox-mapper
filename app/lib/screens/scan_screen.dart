import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../scan/rig.dart';
import '../strings.dart';
import '../wled/wled_client.dart';
import 'result_screen.dart';

class ScanScreen extends StatefulWidget {
  final int ledCount;
  final ScanRig rig;
  final CameraController? camera;
  final WledClient? wled;

  const ScanScreen(
      {super.key, required this.ledCount, required this.rig, this.camera, this.wled});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> with LangAware {
  late final ScanPlan plan = ScanPlan(widget.ledCount);
  String _status = '';
  int _done = 0;
  bool _running = false;
  ui.Image? _preview;

  @override
  void initState() {
    super.initState();
    // Keep the screen upright during the scan, so the preview and the
    // map match how the phone stands.
    if (widget.camera != null) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([]);
    super.dispose();
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _done = 0;
      _status = S.of('locking');
    });
    final photos = <GrayImage>[];
    try {
      await widget.rig.prepare();
      for (var i = 0; i < plan.frames.length; i++) {
        setState(() => _status = '${S.of('photo')} ${i + 1} ${S.of('of')} ${plan.photoCount}');
        final img = await widget.rig.shoot(plan, plan.frames[i], i);
        photos.add(img);
        if (widget.camera == null) _preview = await _toUiImage(img);
        if (mounted) setState(() => _done = i + 1);
      }
      await widget.rig.finish();
      setState(() => _status = S.of('decoding'));
      final result = await compute(_decode, (plan.ledCount, photos));
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => ResultScreen(
          result: result,
          fullPhoto: widget.rig.backgroundFor(1) ?? photos[1],
          wled: widget.wled,
        ),
      ));
    } catch (e) {
      await widget.rig.finish();
      if (mounted) {
        setState(() {
          _running = false;
          _status = '${S.of('error')}: $e';
        });
      }
    }
  }

  static ScanResult _decode((int, List<GrayImage>) a) =>
      ScanDecoder(ScanPlan(a.$1)).decode(a.$2);

  static Future<ui.Image> _toUiImage(GrayImage g) async {
    final rgba = Uint8List(g.width * g.height * 4);
    for (var i = 0; i < g.data.length; i++) {
      final v = g.data[i];
      rgba[i * 4] = v;
      rgba[i * 4 + 1] = v;
      rgba[i * 4 + 2] = v;
      rgba[i * 4 + 3] = 255;
    }
    final buf = await ui.ImmutableBuffer.fromUint8List(rgba);
    final desc = ui.ImageDescriptor.raw(buf,
        width: g.width, height: g.height, pixelFormat: ui.PixelFormat.rgba8888);
    final codec = await desc.instantiateCodec();
    return (await codec.getNextFrame()).image;
  }

  @override
  Widget build(BuildContext context) {
    final cam = widget.camera;
    return Scaffold(
      appBar: AppBar(title: Text('${widget.ledCount} LEDs · ${plan.photoCount} ${S.of('photos')}')),
      body: Column(children: [
        Expanded(
          child: Container(
            color: Colors.black,
            alignment: Alignment.center,
            child: cam != null
                ? CameraPreview(cam)
                : _preview != null
                    ? RawImage(image: _preview, fit: BoxFit.contain)
                    : const Icon(Icons.pets, size: 96, color: Colors.white24),
          ),
        ),
        LinearProgressIndicator(value: plan.photoCount == 0 ? 0 : _done / plan.photoCount),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Text(_running || _status.isNotEmpty ? _status : S.of('scanTip'),
                textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.play_arrow),
              label: Text(S.of('start')),
              onPressed: _running ? null : _run,
            ),
          ]),
        ),
      ]),
    );
  }
}
