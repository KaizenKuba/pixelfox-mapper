import 'calc.dart';
import 'components.dart';
import 'money.dart';

/// The assembly guide: steps written from a [PlanResult], in Spanish or
/// English. Used by the planner screen and by the guide PDF.
class GuideStep {
  final String title;
  final List<String> lines;

  /// Optional table: header + rows.
  final List<String> tableHead;
  final List<List<String>> table;
  const GuideStep(this.title, this.lines, {this.tableHead = const [], this.table = const []});
}

/// Suggested data pins per controller (WLED GPIO numbers).
List<String> outputPins(Component? ctl) {
  final id = ctl?.id ?? '';
  if (id.startsWith('ctl-gledopto')) return const ['IO16', 'IO2'];
  if (id.startsWith('ctl-esp32')) return const ['GPIO 2', 'GPIO 16', 'GPIO 17', 'GPIO 18'];
  return const [];
}

String _v(double v) => '${v == v.roundToDouble() ? v.round() : v} V';

/// Minimum voltage to measure at the far end of a strip.
double minEndVolts(double v) => v <= 5 ? 4.6 : v <= 12 ? 11 : 22.5;

List<GuideStep> buildGuide(PlanResult r, {bool es = true}) {
  String t(String a, String b) => es ? a : b;
  String n(double v, [int d = 2]) => num2(v, decimals: d, spanish: es);
  final steps = <GuideStep>[];
  final pins = outputPins(r.controller);

  // 1. Before.
  steps.add(GuideStep(t('1. Antes de empezar', '1. Before you start'), [
    t('Compra todo lo de la lista de compra (se imprime aparte).', 'Buy everything on the shopping list (printed separately).'),
    t('Herramientas: cautín (soldador) 60 W, estaño, multímetro, pistola de calor, alicate, silicona.',
        'Tools: 60 W soldering iron, solder, multimeter, heat gun, pliers, silicone.'),
    t('Trabaja sin 220 V conectado. Conecta la red solo al final, con la fuente tapada.',
        'Work with mains unplugged. Plug in only at the end, with the supply covered.'),
    t('Resumen: ${r.pixels} píxeles (${r.leds} LED), ${n(r.metres)} m de cinta/neón, máx. ${r.maxWatts.round()} W.',
        'Summary: ${r.pixels} pixels (${r.leds} LEDs), ${n(r.metres)} m of strip/neon, max ${r.maxWatts.round()} W.'),
  ]));

  // 2. Groups.
  final rows = <List<String>>[];
  for (final g in r.groups) {
    if (g.light == null) continue;
    final size = g.light!.cat == CompCat.module ? '${g.units} ${t('unid.', 'units')}' : '${n(g.metres)} m';
    final range = g.addressable && g.pixels > 0 ? '${g.firstPixel} – ${g.lastPixel}' : t('un color', 'one colour');
    final outs = g.outputs.isEmpty ? '—' : g.outputs.map((o) => '${o + 1}').join(', ');
    rows.add([g.group.name, g.light!.name, size, g.addressable ? '${g.pixels}' : '—', range, outs]);
  }
  final cutLines = <String>[
    t('Pega cada grupo en el orden de la tabla. La flecha de la cinta (DIN → DOUT) va siempre hacia el grupo siguiente.',
        'Stick each group in table order. The strip arrow (DIN → DOUT) always points to the next group.'),
    t('Corta solo sobre las marcas de cobre.', 'Cut only on the copper marks.'),
  ];
  if (r.groups.any((g) => g.light != null && g.light!.spec('ledsPerM') > g.light!.spec('pixelsPerM') && g.addressable)) {
    cutLines.add(t('En cintas WS2811 de 12 V un píxel son 3 LED: corta cada 3 LED.',
        'On 12 V WS2811 strip one pixel is 3 LEDs: cut every 3 LEDs.'));
  }
  for (final g in r.groups) {
    if (g.outputs.length > 1) {
      final pieces = [for (final o in r.outputs) ...o.pieces.where((p) => p.groupIndex == r.groups.indexOf(g))];
      cutLines.add(t(
          '"${g.group.name}" se divide: ${pieces.map((p) => '${p.count} px en salida ${r.outputs.firstWhere((o) => o.pieces.contains(p)).index + 1}').join(', ')}. No unas los datos entre las partes.',
          '"${g.group.name}" is split: ${pieces.map((p) => '${p.count} px on output ${r.outputs.firstWhere((o) => o.pieces.contains(p)).index + 1}').join(', ')}. Do not join data between the parts.'));
    }
  }
  steps.add(GuideStep(t('2. Cinta en cada grupo', '2. Strip on each group'), cutLines,
      tableHead: [t('Grupo', 'Group'), t('Luz', 'Light'), t('Medida', 'Size'), t('Píxeles', 'Pixels'),
        t('N° en WLED', 'WLED no.'), t('Salida', 'Output')],
      table: rows));

  // 3. Jumps.
  final jump = r.lines.where((l) => l.comp.role == 'dataCable').map((l) => l.comp.name).firstOrNull;
  steps.add(GuideStep(t('3. Saltos entre grupos', '3. Jumps between groups'), [
    t('Une el final (DOUT) de cada grupo con el inicio (DIN) del siguiente con 3 hilos: +, datos y GND${jump != null ? ' ($jump)' : ''}.',
        'Join the end (DOUT) of each group to the start (DIN) of the next with 3 wires: +, data and GND${jump != null ? ' ($jump)' : ''}.'),
    if (r.plan.settings.connectors)
      t('Pon un conector JST de 3 pines en cada salto: así cada letra se desmonta sin cortar.',
          'Put a 3-pin JST connector on every jump so each letter can be removed without cutting.'),
    t('Cubre cada soldadura con termorretráctil. Total aprox. ${r.groups.where((g) => g.light != null).fold(0, (a, g) => a + g.group.copies) * 2 + r.feeds.length} soldaduras.',
        'Cover every joint with heat shrink. About ${r.groups.where((g) => g.light != null).fold(0, (a, g) => a + g.group.copies) * 2 + r.feeds.length} joints in total.'),
  ]));

  // 4. Controller and outputs.
  final ctl = r.controller;
  final outRows = <List<String>>[];
  for (final o in r.outputs) {
    final pin = o.port < pins.length ? pins[o.port] : t('ver placa', 'see board');
    final amps = r.groups.isEmpty
        ? 0.0
        : o.pieces.fold(0.0, (a, p) => a + r.groups[p.groupIndex].watts * p.count / r.groups[p.groupIndex].pixels) *
            r.plan.settings.brightness /
            o.volts;
    outRows.add([
      '${o.index + 1}',
      if (r.controllerCount > 1) '${o.controller + 1}',
      pin,
      _v(o.volts),
      '${o.first}',
      '${o.pixels}',
      o.pieces.map((p) => p.name).join(', '),
      '${(amps * 1000).round()} mA',
    ]);
  }
  steps.add(GuideStep(
      t('4. Controlador y salidas de datos', '4. Controller and data outputs'),
      [
        if (ctl != null)
          '${r.controllerCount} × ${ctl.name}${r.controllerCount > 1 ? t(' (reparte las salidas como dice la tabla)', ' (split outputs as in the table)') : ''}.',
        if (ctl != null && !ctl.flag('levelShifter'))
          t('Datos: ESP32 → adaptador de nivel (74AHCT125) → resistencia 330 Ω → DIN del primer grupo de cada salida.',
              'Data: ESP32 → level shifter (74AHCT125) → 330 Ω resistor → DIN of the first group of each output.')
        else
          t('Datos: salida de la placa → resistencia 330 Ω → DIN del primer grupo.',
              'Data: board output → 330 Ω resistor → DIN of the first group.'),
        t('Pon un condensador de 1000 µF entre + y GND al inicio de cada salida (la pata marcada "−" a GND).',
            'Put a 1000 µF capacitor across + and GND at the start of each output (the "−" leg to GND).'),
        t('El GND del controlador va unido al GND de todas las fuentes.', 'Controller GND joins the GND of every supply.'),
        if (ctl != null && ctl.spec('maxAmps') > 0)
          t('La placa soporta ${ctl.spec('maxAmps').round()} A: la corriente de las cintas va por los cables de inyección, directo de la fuente.',
              'The board handles ${ctl.spec('maxAmps').round()} A: strip current goes through the feed cables, straight from the supply.'),
      ],
      tableHead: [
        t('Salida', 'Output'),
        if (r.controllerCount > 1) t('Placa', 'Board'),
        'Pin',
        t('Voltaje', 'Voltage'),
        t('Inicio', 'Start'),
        t('Píxeles', 'Pixels'),
        t('Grupos', 'Groups'),
        t('Máx.', 'Max'),
      ],
      table: outRows));

  // 5. Power.
  final powerLines = <String>[];
  for (var b = 0; b < r.psus.length; b++) {
    final bank = r.psus[b];
    powerLines.add(t(
        '${bank.count} × ${bank.psu.name}: carga ${(bank.loadPct * 100).round()} % (máx. recomendado ${(r.plan.settings.psuLoad * 100).round()} %).',
        '${bank.count} × ${bank.psu.name}: load ${(bank.loadPct * 100).round()} % (recommended max ${(r.plan.settings.psuLoad * 100).round()} %).'));
  }
  powerLines.addAll([
    t('220 V: fase a L, neutro a N y tierra al borne de tierra (PE). Nunca toques los bornes con la fuente enchufada.',
        'Mains: live to L, neutral to N, earth to the earth terminal (PE). Never touch the terminals while it is plugged in.'),
    if (r.psus.any((b) => b.volts <= 5))
      t('Fuentes de 5 V: sube el potenciómetro a 5,1–5,2 V antes de conectar las cintas.',
          '5 V supplies: turn the trimmer to 5.1–5.2 V before connecting the strips.'),
    t('Cada inyección lleva su fusible cerca de la fuente, en el cable +.',
        'Each feed has its own fuse near the supply, on the + wire.'),
  ]);
  final feedRows = <List<String>>[];
  for (var i = 0; i < r.feeds.length; i++) {
    final f = r.feeds[i];
    final ps = psuOf(f);
    final g = r.groups[f.groupIndex];
    final where = f.offsetM > 0.01
        ? t('"${g.group.name}" a ${n(f.offsetM)} ${g.light?.cat == CompCat.module ? 'unid.' : 'm'} del inicio',
            '"${g.group.name}" ${n(f.offsetM)} ${g.light?.cat == CompCat.module ? 'units' : 'm'} from its start')
        : t('inicio de "${g.group.name}"', 'start of "${g.group.name}"');
    feedRows.add([
      '${i + 1}',
      ps.bank >= 0 && ps.bank < r.psus.length ? '${_v(r.psus[ps.bank].volts)} #${ps.unit + 1}' : '—',
      where,
      '${n(f.amps, 1)} A',
      f.cable?.name ?? '—',
      '${n(f.fuseAmps, 1)} A',
      '${n(f.dropPct * 100, 1)} %',
    ]);
  }
  steps.add(GuideStep(t('5. Fuentes e inyección de corriente', '5. Supplies and power feeds'), powerLines,
      tableHead: [
        '#',
        t('Fuente', 'Supply'),
        t('Dónde conectar', 'Where to connect'),
        t('Corriente', 'Current'),
        t('Cable', 'Cable'),
        t('Fusible', 'Fuse'),
        t('Caída', 'Drop'),
      ],
      table: feedRows));

  // 6. Modules.
  final ids = {for (final l in r.lines) l.comp.role};
  final mod = <String>[];
  if (ids.contains('mic') || (ctl?.flag('hasMic') ?? false)) {
    mod.add(ctl?.flag('hasMic') ?? false
        ? t('Micrófono incluido en la placa: actívalo en WLED → Usermods → AudioReactive y reinicia.',
            'Mic built into the board: enable it in WLED → Usermods → AudioReactive and reboot.')
        : t('Micrófono INMP441: SD → GPIO 32, WS → GPIO 15, SCK → GPIO 14, L/R → GND, VDD → 3,3 V. El agujero del micrófono queda libre.',
            'INMP441 mic: SD → GPIO 32, WS → GPIO 15, SCK → GPIO 14, L/R → GND, VDD → 3.3 V. Keep the mic hole free.'));
  }
  if (ids.contains('rtc')) {
    mod.add(t('Reloj DS3231: SDA → GPIO 21, SCL → GPIO 22, VCC → 3,3 V. Mantiene la hora del horario sin internet.',
        'DS3231 clock: SDA → GPIO 21, SCL → GPIO 22, VCC → 3.3 V. Keeps schedule time without internet.'));
  }
  if (ids.contains('relay')) {
    final relayGroups = [for (final g in r.groups) if (g.light != null && !g.addressable && g.group.onRelay) g.group.name];
    mod.add(t(
        'Relés: entrada IN1… a GPIO libres (por ej. 25, 26, 27, 33) y ponlos en WLED → Usermods → PixelFox (relayPins). ${relayGroups.isEmpty ? '' : 'Relé 1… = ${relayGroups.join(', ')}.'}',
        'Relays: IN1… to free GPIOs (e.g. 25, 26, 27, 33) and set them in WLED → Usermods → PixelFox (relayPins). ${relayGroups.isEmpty ? '' : 'Relay 1… = ${relayGroups.join(', ')}.'}'));
  }
  if (ids.contains('buck')) {
    mod.add(t('Conversor a 5 V: entrada a la fuente del letrero, salida 5 V al pin 5V/VIN del ESP32 (ajusta a 5,0 V antes).',
        '5 V converter: input from the sign supply, 5 V output to the ESP32 5V/VIN pin (set it to 5.0 V first).'));
  }
  if (mod.isNotEmpty) steps.add(GuideStep(t('6. Módulos', '6. Modules'), mod));

  // 7. WLED.
  steps.add(GuideStep(t('${mod.isNotEmpty ? 7 : 6}. Configurar WLED (Config → LED Preferences)', '${mod.isNotEmpty ? 7 : 6}. Set up WLED (Config → LED Preferences)'), [
    t('Instala el firmware Pixel Fox con la app (Instalar firmware) o por OTA.', 'Install the Pixel Fox firmware with the app or by OTA.'),
    for (final o in r.outputs)
      t('Salida ${o.index + 1}: pin ${o.port < pins.length ? pins[o.port] : '?'}, largo ${o.pixels}, inicio ${o.first}, tipo ${_type(r, o)}, orden de color GRB.',
          'Output ${o.index + 1}: pin ${o.port < pins.length ? pins[o.port] : '?'}, length ${o.pixels}, start ${o.first}, type ${_type(r, o)}, colour order GRB.'),
    t('Límite de corriente (ABL): usa la columna "Máx." de la tabla de salidas, o un poco menos.',
        'Current limit (ABL): use the "Max" column of the outputs table, or a bit less.'),
    if (r.plan.settings.brightness < 1)
      t('Brillo máximo ${(r.plan.settings.brightness * 100).round()} %: las fuentes están calculadas así.',
          'Max brightness ${(r.plan.settings.brightness * 100).round()} %: the supplies were sized for it.'),
  ]));

  // 8. Scan.
  final sg = r.scanGroups();
  if (sg.isNotEmpty) {
    steps.add(GuideStep(t('${mod.isNotEmpty ? 8 : 7}. Escanear con el teléfono', '${mod.isNotEmpty ? 8 : 7}. Scan with the phone'), [
      t('Total ${r.pixels} LED. En la app: "Escanear por grupos" → ${sg.length} grupos con estos LED (o abre este plan en el teléfono y elige "Escanear este plan").',
          'Total ${r.pixels} LEDs. In the app: "Scan by groups" → ${sg.length} groups with these LEDs (or open this plan on the phone and pick "Scan this plan").'),
      for (var i = 0; i < sg.length; i++) '${i + 1}. ${sg[i].name}: ${sg[i].count}',
    ]));
  }

  // 9. Test.
  steps.add(GuideStep(t('${steps.length + 1}. Prueba final', '${steps.length + 1}. Final test'), [
    t('Todo blanco al brillo máximo 5 minutos: mide el voltaje al final de cada grupo.', 'All white at max brightness for 5 minutes: measure the voltage at the end of each group.'),
    for (final v in {for (final b in r.psus) b.volts})
      t('${_v(v)}: no debe bajar de ${n(minEndVolts(v), 1)} V. Si baja, agrega una inyección ahí.',
          '${_v(v)}: must not drop below ${n(minEndVolts(v), 1)} V. If it does, add a feed there.'),
    t('Después de 30 minutos: fuentes y cables tibios, nunca calientes.', 'After 30 minutes: supplies and cables warm, never hot.'),
    t('Prueba el show, la música y el horario. Pega la etiqueta QR del letrero.', 'Test the show, music and schedule. Stick on the sign QR label.'),
  ]));
  return steps;
}

/// WLED 0.15 drives WS2812B, WS2811 and WS2815 with the same "WS281x" type.
String _type(PlanResult r, OutputResult o) => 'WS281x';
