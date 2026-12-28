import 'dart:async';

import 'paint_screen.dart';

import 'dart:convert';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../scan/rig.dart';
import '../signs/sign_book_store.dart';
import '../gallery/my_show_screen.dart';
import '../planner/planner_screen.dart';
import '../strings.dart';
import '../studio/studio_common.dart' show tr;
import '../studio/studio_screen.dart';
import '../wled/wled_client.dart';
import 'client_remote_screen.dart';
import 'client_setup_screen.dart';
import 'effects_screen.dart';
import 'parts_scan_screen.dart';
import 'rgb_scan_screen.dart';
import 'scan_screen.dart';
import 'show_screen.dart';
import 'signs_screen.dart';
import 'board_led_screen.dart';
import 'find_board_dialog.dart';
import 'live_text_screen.dart';
import 'screen_capture_screen.dart';
import '../capture/screen_grab.dart';
import 'schedule_screen.dart';
import 'sign_care_screen.dart';
import 'timeline_screen.dart';
import 'usb_install_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with LangAware {
  final _host = TextEditingController(text: '4.3.2.1');
  final _count = TextEditingController(text: '586');
  WledClient? _wled;
  WledInfo? _info;
  String? _error;
  bool _busy = false;
  bool _hard = false;

  /// Colour scan (green, works with the room lights on). On by default.
  bool _colorScan = true;
  static const _colorScanKey = 'pf_color_scan';

  @override
  void initState() {
    super.initState();
    unawaited(_loadColorScan());
  }

  Future<void> _loadColorScan() async {
    try {
      final v = (await SharedPreferences.getInstance()).getBool(_colorScanKey);
      if (v != null && mounted) setState(() => _colorScan = v);
    } on Exception {
      // Keep the default.
    }
  }

  Future<void> _setColorScan(bool v) async {
    setState(() => _colorScan = v);
    try {
      await (await SharedPreferences.getInstance()).setBool(_colorScanKey, v);
    } on Exception {
      // Only this session then.
    }
  }

  bool get _cameraPlatform =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  int get _leds => int.tryParse(_count.text.trim()) ?? 0;

  Future<void> _openSigns() async {
    final host = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const SignsScreen()));
    if (host == null || !mounted) return;
    _host.text = host;
    await _connect();
  }

  /// A board that got a new address (restart, update) is found again
  /// without reinstalling it.
  Future<void> _findBoard() async {
    final host = await showFindBoardDialog(context);
    if (host == null || !mounted) return;
    _host.text = host;
    await _connect();
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    _wled?.close();
    final c = WledClient(_host.text.trim());
    try {
      final info = await c.info();
      final client = await _readClientMode(c);
      if (!mounted) return;
      if (client != null) {
        await Navigator.of(context).push(
          MaterialPageRoute<bool>(
            builder: (_) => ClientRemoteScreen(wled: c, setup: client),
          ),
        );
      }
      unawaited(c.syncClock().catchError((_) {}));
      unawaited(c.repairStudioPreset().then((_) {}, onError: (_) {}));
      unawaited(SignBookStore.remember(info.name, c.host).catchError((_) {}));
      if (!mounted) return;
      setState(() {
        _wled = c;
        _info = info;
        if (info.ledCount > 0) _count.text = '${info.ledCount}';
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The sign's client mode (null = none). Tries twice; when it still
  /// can't be read it throws, so a client never lands on these screens.
  Future<ClientSetup?> _readClientMode(WledClient c) async {
    try {
      return await c.clientSetup();
    } on Exception {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      try {
        return await c.clientSetup();
      } on Exception {
        throw Exception(
          tr(
            'No se pudo leer el letrero. Acércate al Wi‑Fi y pulsa Conectar otra vez.',
            'Could not read the sign. Move closer to the Wi‑Fi and press Connect again.',
          ),
        );
      }
    }
  }

  Future<void> _scanCamera({bool parts = false, List<({String name, int count})>? planGroups}) async {
    if (planGroups != null) {
      final total = planGroups.fold(0, (a, g) => a + g.count);
      if (total > _leds) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'El plan tiene $total LED y el letrero $_leds. Cambia el largo en WLED (Config → LED Preferences) o el número de LEDs aquí.',
                'The plan has $total LEDs and the sign $_leds. Change the length in WLED (Config → LED Preferences) or the LED number here.',
              ),
            ),
          ),
        );
        return;
      }
    }
    final cams = await availableCameras();
    final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
    final cam = CameraController(
      back,
      ResolutionPreset.veryHigh,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    await cam.initialize();
    // Phone stands upright on the stand: preview and photos stay upright.
    await cam.lockCaptureOrientation(DeviceOrientation.portraitUp);
    // The stream arrives in sensor orientation (Android back camera:
    // usually 90 degrees); turn it so the map is not sideways.
    final turns = defaultTargetPlatform == TargetPlatform.android ? (back.sensorOrientation ~/ 90) % 4 : 0;
    if (!mounted) return;
    final rig = CameraRig(cam, _wled!, quarterTurns: turns, colour: _colorScan);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => parts
            ? PartsScanScreen(
                ledCount: planGroups == null ? _leds : planGroups.fold(0, (a, g) => a + g.count),
                rig: rig,
                camera: cam,
                wled: _wled,
                planGroups: planGroups,
              )
            : _colorScan
            ? RgbScanScreen(ledCount: _leds, rig: rig, camera: cam, wled: _wled)
            : ScanScreen(ledCount: _leds, rig: rig, camera: cam, wled: _wled),
      ),
    );
    await cam.dispose();
  }

  Future<void> _scanDemo({bool parts = false}) async {
    final pts = await _demoPoints();
    if (!mounted) return;
    final rig = SimRig.fromPoints(pts, hard: _hard);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => parts
            ? PartsScanScreen(ledCount: pts.length, rig: rig)
            : _colorScan
            ? RgbScanScreen(ledCount: pts.length, rig: rig)
            : ScanScreen(ledCount: pts.length, rig: rig),
      ),
    );
  }

  Future<List<math.Point<double>>> _demoPoints() async {
    final raw = await rootBundle.loadString('assets/fox_map.json');
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return [for (final p in j['leds'] as List) math.Point((p[0] as num).toDouble(), (p[1] as num).toDouble())];
  }

  Future<void> _showDemo() async {
    final pts = await _demoPoints();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ShowScreen(ledCount: pts.length, points: {for (var i = 0; i < pts.length; i++) i: pts[i]}),
      ),
    );
  }

  Future<void> _wipe() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(S.of('wipeTitle')),
        content: Text(S.of('wipeText')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.of('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(S.of('wipe'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final msg = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await _wled!.wipeMap();
      msg.showSnackBar(SnackBar(content: Text(S.of('wiped'))));
    } catch (e) {
      msg.showSnackBar(SnackBar(content: Text('${S.of('error')}: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final plan = _leds > 0 ? ScanPlan(_leds) : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(S.of('title')),
        actions: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'es', label: Text('ES')),
              ButtonSegment(value: 'en', label: Text('EN')),
            ],
            selected: {S.lang.value},
            onSelectionChanged: (s) => S.lang.value = s.first,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            tr(
              'Sigue los pasos en orden. Los pasos con ✓ ya están listos.',
              'Follow the steps in order. Steps with ✓ are done.',
            ),
            style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          _step(
            1,
            tr('Antes de fabricar: planificar y cotizar', 'Before building: plan and quote'),
            tr(
              'Opcional. Materiales, LED, fuente, cotización en PDF y guía de armado.',
              'Optional. Parts, LEDs, power supply, PDF quote and assembly guide.',
            ),
            [
              FilledButton.tonalIcon(
                icon: const Icon(Icons.calculate_outlined),
                label: Text(tr('Planificador', 'Planner')),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PlannerScreen(
                      wled: _wled,
                      onScanGroups: _cameraPlatform && _wled != null
                          ? (groups) => _scanCamera(parts: true, planGroups: groups)
                          : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
          _step(
            2,
            tr('La placa: conectar, LED y brillo', 'The board: connect, LEDs and brightness'),
            _isWindows
                ? tr(
                    'Placa nueva o borrada: instálala por USB. Placa con Wi‑Fi: escribe su dirección y conecta. '
                        'Después, en «Placa y LED», cada pin con sus cintas y matrices.',
                    'New or erased board: install it over USB. Board with Wi‑Fi: type its address and connect. '
                        'Then, in "Board and LEDs", every pin with its strips and matrices.',
                  )
                : tr(
                    'Escribe la dirección del letrero (4.3.2.1 en su propio Wi‑Fi) y conecta. Una placa nueva se '
                        'instala desde el PC (botón USB).',
                    'Type the sign address (4.3.2.1 on its own Wi‑Fi) and connect. A new board is installed from '
                        'the PC (USB button).',
                  ),
            [
              if (_isWindows)
                OutlinedButton.icon(
                  icon: const Icon(Icons.usb),
                  label: Text(tr('Instalar en una placa nueva (USB)', 'Install on a new board (USB)')),
                  onPressed: () async {
                    final host = await Navigator.of(context)
                        .push<String>(MaterialPageRoute(builder: (_) => UsbInstallScreen()));
                    if (host == null || !mounted) return;
                    _host.text = host;
                    await _connect();
                    // A new board: set its LEDs, matrices and brightness next.
                    if (mounted && _wled != null) await _openBoard();
                  },
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _host,
                      decoration: InputDecoration(labelText: S.of('address'), helperText: S.of('addressHint')),
                      keyboardType: TextInputType.url,
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: _busy ? null : _connect,
                    child: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(S.of('connect')),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.wifi_find),
                    label: Text(tr('Buscar placas en la red', 'Find boards on the network')),
                    onPressed: _busy ? null : _findBoard,
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.storefront_outlined),
                    label: Text(tr('Mis letreros', 'My signs')),
                    onPressed: _busy ? null : _openSigns,
                  ),
                ],
              ),
              if (_info != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.check_circle, color: Colors.green),
                  title: Text('${S.of('connected')}: ${_info!.name}'),
                  subtitle: Text('WLED ${_info!.version} · ${_info!.arch} · ${_info!.ledCount} LEDs'),
                )
              else
                Text(
                  _error ?? S.of('notConnected'),
                  style: t.bodyMedium?.copyWith(color: _error != null ? Theme.of(context).colorScheme.error : null),
                ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.developer_board),
                label: Text(
                  tr(
                    'Placa y LED: pines, cintas, matrices, brillo, micrófono',
                    'Board and LEDs: pins, strips, matrices, brightness, microphone',
                  ),
                ),
                onPressed: _wled == null ? null : _openBoard,
              ),
            ],
            done: _info != null,
          ),
          _step(
            3,
            tr('Mapa: dónde está cada LED', 'Map: where every LED is'),
            tr(
              'Cintas con forma: escanéalas con el teléfono. Las matrices no se escanean: van en «Placa y LED» (paso 2).',
              'Shaped strips: scan them with the phone. Matrices are not scanned: they go in "Board and LEDs" (step 2).',
            ),
            [
              TextField(
                controller: _count,
                decoration: InputDecoration(
                  labelText: S.of('ledCount'),
                  helperText: plan == null ? null : '${plan.bits} bits → ${plan.photoCount} ${S.of('photos')}',
                ),
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
              ),
              if (_cameraPlatform)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _colorScan,
                  onChanged: _setColorScan,
                  title: Text(tr('Escaneo a color (funciona con luz)', 'Colour scan (works with the lights on)')),
                  subtitle: Text(
                    tr(
                      'Rojo, verde y azul: ${RgbScanPlan(_leds > 0 ? _leds : 1).photoCount} fotos. Apagado = escaneo blanco antiguo, a oscuras.',
                      'Red, green and blue: ${RgbScanPlan(_leds > 0 ? _leds : 1).photoCount} photos. Off = old white scan, in the dark.',
                    ),
                  ),
                ),
              FilledButton.icon(
                icon: const Icon(Icons.camera_alt),
                label: Text(S.of('scan')),
                onPressed: _cameraPlatform && _wled != null && _leds > 0 ? _scanCamera : null,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.grid_view),
                label: Text(tr('Escanear por grupos (letrero grande)', 'Scan by groups (big sign)')),
                onPressed: _cameraPlatform && _wled != null && _leds > 0 ? () => _scanCamera(parts: true) : null,
              ),
              if (!_cameraPlatform) Text(S.of('noCamera'), style: t.bodySmall),
              TextButton.icon(
                icon: const Icon(Icons.delete_sweep),
                label: Text(S.of('wipe')),
                onPressed: _busy || _wled == null ? null : _wipe,
              ),
            ],
            done: _info?.is2D ?? false,
          ),
          _step(
            4,
            tr('Luces y show', 'Lights and show'),
            _cameraPlatform
                ? tr(
                    'Elige efectos, arma tu show y píntalo con el dedo.',
                    'Pick effects, build your show and paint with your finger.',
                  )
                : tr(
                    'El Estudio arma el show completo: efectos, imágenes, grabaciones, música y relés.',
                    'The Studio builds the whole show: effects, pictures, recordings, music and relays.',
                  ),
            [
              if (!_cameraPlatform) ...[
                FilledButton.icon(
                  icon: const Icon(Icons.movie_edit),
                  label: Text(S.of('studio')),
                  onPressed: () =>
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => StudioScreen(wled: _wled))),
                ),
                if (_wled == null) Text(S.of('studioDemo'), style: t.bodySmall),
              ],
              if (_cameraPlatform) ...[
                // Phone: effects as animated tiles + "Mi show" list (Mamfred,
                // 23.12: the old timeline editor was too cumbersome on a phone).
                FilledButton.icon(
                  icon: const Icon(Icons.view_module),
                  label: Text(tr('Efectos y Mi show', 'Effects and My show')),
                  onPressed: _wled == null
                      ? null
                      : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => MyShowScreen(wled: _wled))),
                ),
              ],
              FilledButton.tonalIcon(
                icon: const Icon(Icons.brush),
                label: Text(S.of('paint')),
                onPressed: _wled == null
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaintScreen(wled: _wled!))),
              ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.auto_awesome),
                label: Text(S.of('openEffects')),
                onPressed: _wled == null
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => EffectsScreen(wled: _wled!))),
              ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.text_fields),
                label: Text(tr('Texto en vivo (letreros de píxeles)', 'Live text (pixel signs)')),
                onPressed: _wled == null
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => LiveTextScreen(wled: _wled!))),
              ),
              if (ScreenGrabber.supported)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.screen_share),
                  label: Text(tr('Pantalla al letrero (video en vivo)', 'Screen to sign (live video)')),
                  onPressed: _wled == null
                      ? null
                      : () =>
                            Navigator.of(context)
                                .push(MaterialPageRoute(builder: (_) => ScreenCaptureScreen(wled: _wled!))),
                ),
              if (_cameraPlatform)
                TextButton.icon(
                  icon: const Icon(Icons.view_timeline),
                  label: Text(
                    tr(
                      'Editor de línea de tiempo (antiguo, shows de temporada)',
                      'Timeline editor (old, seasonal shows)',
                    ),
                  ),
                  onPressed: _wled == null
                      ? null
                      : () =>
                            Navigator.of(context).push(MaterialPageRoute(builder: (_) => TimelineScreen(wled: _wled!))),
                ),
            ],
          ),
          _step(
            5,
            tr('Entregar al cliente', 'Hand over to the client'),
            tr(
              'Horario de encendido, prueba de instalación con acta, etiqueta QR y control con PIN.',
              'On/off schedule, install test with report, QR label and PIN control.',
            ),
            [
              FilledButton.tonalIcon(
                icon: const Icon(Icons.wb_twilight),
                label: Text(tr('Horario inteligente', 'Smart schedule')),
                onPressed: _wled == null
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ScheduleScreen(wled: _wled!))),
              ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.build_circle_outlined),
                label: Text(tr('Instalación y mantenimiento', 'Install and care')),
                onPressed: _wled == null || _info == null
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => SignCareScreen(wled: _wled!, info: _info!),
                        ),
                      ),
              ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.storefront),
                label: Text(tr('Modo cliente (PIN)', 'Client mode (PIN)')),
                onPressed: _wled == null
                    ? null
                    : () =>
                          Navigator.of(context)
                              .push(MaterialPageRoute(builder: (_) => ClientSetupScreen(wled: _wled!))),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(tr('Probar sin letrero (demo)', 'Try without a sign (demo)')),
            children: [
              OutlinedButton.icon(icon: const Icon(Icons.pets), label: Text(S.of('demo')), onPressed: _scanDemo),
              TextButton.icon(
                icon: const Icon(Icons.grid_view),
                label: Text(tr('Demo: escanear por grupos', 'Demo: scan by groups')),
                onPressed: () => _scanDemo(parts: true),
              ),
              SwitchListTile(value: _hard, onChanged: (v) => setState(() => _hard = v), title: Text(S.of('demoHard'))),
              OutlinedButton.icon(
                icon: const Icon(Icons.auto_awesome),
                label: Text(S.of('pfDemo')),
                onPressed: _showDemo,
              ),
            ],
          ),
          const SizedBox(height: 24),
          Center(
            child: Text(
              'Pixel Fox · ${tr('desarrollado con', 'developed with')} DTM Innova',
              style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openBoard() async {
    final w = _wled;
    if (w == null) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => BoardLedScreen(wled: w)));
    // LEDs or the map may have changed: read the sign again.
    if (mounted) await _connect();
  }

  bool get _isWindows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// One numbered step of the start screen: number (✓ when [done]),
  /// title, one line on what it is for, and its buttons. Steps that need a
  /// connected sign say so until there is one.
  Widget _step(int n, String title, String hint, List<Widget> children, {bool done = false, bool needsSign = false}) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final waiting = needsSign && _wled == null;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: done ? Colors.green : cs.primaryContainer,
                  child: Text('$n', style: t.labelLarge?.copyWith(color: done ? Colors.white : cs.onPrimaryContainer)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(title, style: t.titleMedium)),
                if (done) const Icon(Icons.check_circle, color: Colors.green, size: 20),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              waiting ? tr('Primero conecta el letrero (paso 2).', 'Connect the sign first (step 2).') : hint,
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (children.isNotEmpty) const SizedBox(height: 10),
            for (final c in children) Padding(padding: const EdgeInsets.only(bottom: 8), child: c),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _wled?.close();
    super.dispose();
  }
}
