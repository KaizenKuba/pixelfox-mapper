import 'dart:math' as math;

import 'components.dart';
import 'fill.dart';
import 'strip_draw.dart';
import 'plan.dart';

/// The hardware planner: from a [SignPlan] and the [ComponentLibrary] to
/// LEDs, power, controller outputs, a shopping list and prices.
///
/// Rules used (all editable through the plan settings or the library):
/// * power supplies are loaded to at most [PlanSettings.psuLoad] (80 %),
/// * every group gets a power feed every `maxRunM` metres of strip,
/// * power cables are sized for [PlanSettings.maxDrop] voltage drop
///   (copper, there and back) and for their current rating,
/// * each feed gets a fuse of 1.25 x its current (next standard value),
/// * a data output carries at most `maxPixelsPerOutput` pixels (800 =
///   ~40 frames per second in WLED) and only one voltage.

const double copperResistivity = 0.0175; // ohm * mm2 / m

const List<double> standardFuses = [1, 2, 3, 5, 7.5, 10, 15, 20, 25, 30, 40];

/// Message for the installer (Spanish + English).
class PlanWarning {
  final String es;
  final String en;
  final bool serious;
  const PlanWarning(this.es, this.en, {this.serious = false});
  String text(bool spanish) => spanish ? es : en;
}

/// A power feed: where the supply cable connects to the strip.
class Feed {
  /// Group where the feed connects, and how far into it (strip metres or
  /// modules from the group's start).
  final int groupIndex;
  final double offsetM;

  /// Chain (= data output, or a single-colour group) and feed number on it.
  final int chain;
  final int run;
  final double volts;

  /// Power and length of strip this feed powers.
  double watts;
  double metres;
  double get amps => watts / volts;

  /// Groups this feed powers (the first is [groupIndex]).
  final List<int> groupsFed = [];

  /// Filled in by the planner.
  int psu = -1;
  Component? cable;
  double fuseAmps = 0;
  double dropPct = 0;

  Feed(this.groupIndex, this.chain, this.run, this.volts, this.watts, this.metres, {this.offsetM = 0});
}

class GroupResult {
  final PlanGroup group;
  final Component? light;

  /// Metres of strip / neon (all copies), or 0 for modules.
  final double metres;
  final int units;
  final int pixels;
  final int leds;
  final double watts;
  final double volts;
  final bool addressable;

  /// First pixel number in WLED (all outputs counted one after another)
  /// or -1 when not addressable.
  int firstPixel = -1;

  /// Data outputs (global numbers, from 0) the group is on.
  final List<int> outputs = [];

  GroupResult(this.group, this.light, this.metres, this.units, this.pixels, this.leds, this.watts, this.volts,
      this.addressable);

  int get lastPixel => firstPixel < 0 ? -1 : firstPixel + pixels - 1;
}

/// A piece of a group on one data output.
class OutputPiece {
  final int groupIndex;
  final String name;
  final int first;
  final int count;
  const OutputPiece(this.groupIndex, this.name, this.first, this.count);
}

class OutputResult {
  final int index;
  final int controller;

  /// Output number on its controller (from 0).
  final int port;
  final double volts;
  final List<OutputPiece> pieces = [];
  OutputResult(this.index, this.controller, this.port, this.volts);
  int get pixels => pieces.fold(0, (s, p) => s + p.count);
  int get first => pieces.isEmpty ? 0 : pieces.first.first;
}

class PsuBank {
  final double volts;
  final Component psu;
  final int count;
  final double needWatts;
  const PsuBank(this.volts, this.psu, this.count, this.needWatts);
  double get capacity => psu.spec('watts') * count;
  double get loadPct => capacity > 0 ? needWatts / capacity : 0;
}

/// One line of the shopping list.
class BuyLine {
  final Component comp;

  /// Quantity the sign uses, in the item's unit.
  final double qty;
  final String why;
  const BuyLine(this.comp, this.qty, this.why);

  /// Packs (rolls, bags...) to buy.
  int get packs => comp.pack > 0 ? (qty / comp.pack - 1e-9).ceil().clamp(1, 1 << 30) : qty.ceil();

  /// Materials (sheets per m²) and services are charged for what is
  /// used; rolls, bags and boxes are bought whole when [fullPacks].
  bool chargedWhole(bool fullPacks) =>
      fullPacks && comp.cat != CompCat.material && comp.cat != CompCat.service;

  double costClp(double usdRate, bool fullPacks) =>
      toClp(chargedWhole(fullPacks) ? packs * comp.price : qty * comp.unitPrice, comp.currency, usdRate);
}

/// Sections of the client quote.
enum QuoteSection {
  light('Iluminación LED', 'LED lighting'),
  control('Control y electrónica', 'Control and electronics'),
  power('Energía y cableado', 'Power and wiring'),
  material('Materiales', 'Materials'),
  labour('Mano de obra y servicios', 'Labour and services');

  final String es;
  final String en;
  const QuoteSection(this.es, this.en);
  String label(bool spanish) => spanish ? es : en;

  static QuoteSection of(CompCat c) => switch (c) {
        CompCat.led || CompCat.neon || CompCat.module => light,
        CompCat.controller || CompCat.accessory || CompCat.protection => control,
        CompCat.psu || CompCat.cable => power,
        CompCat.material => material,
        CompCat.service => labour,
      };
}

class QuoteLine {
  final QuoteSection section;
  final String text;
  final double qty;
  final String unit;
  final double price;
  const QuoteLine(this.section, this.text, this.qty, this.unit, this.price);
}

class PlanResult {
  final SignPlan plan;
  final List<GroupResult> groups;
  final List<OutputResult> outputs;
  final Component? controller;
  final int controllerCount;
  final List<PsuBank> psus;
  final List<Feed> feeds;
  final List<BuyLine> lines;
  final List<PlanWarning> warnings;
  final double labourHours;

  PlanResult({
    required this.plan,
    required this.groups,
    required this.outputs,
    required this.controller,
    required this.controllerCount,
    required this.psus,
    required this.feeds,
    required this.lines,
    required this.warnings,
    required this.labourHours,
  });

  PlanSettings get s => plan.settings;

  int get pixels => groups.fold(0, (a, g) => a + (g.addressable ? g.pixels : 0));
  int get leds => groups.fold(0, (a, g) => a + g.leds);
  double get metres => groups.fold(0.0, (a, g) => a + g.metres);

  /// Max power with every LED white at the WLED brightness limit.
  double get maxWatts => groups.fold(0.0, (a, g) => a + g.watts) * s.brightness;

  double get avgWatts => maxWatts * s.avgLoad;
  double get kwhPerMonth => avgWatts * s.hoursPerDay * 30 / 1000;
  double get energyCostPerMonth => kwhPerMonth * s.kwhPrice;

  /// What the parts cost the installer (CLP).
  double get partsCost => lines
      .where((l) => l.comp.cat != CompCat.service)
      .fold(0.0, (a, l) => a + l.costClp(s.usdRate, s.chargeFullPacks));

  double get servicesCost => lines
      .where((l) => l.comp.cat == CompCat.service)
      .fold(0.0, (a, l) => a + l.costClp(s.usdRate, s.chargeFullPacks));

  double get labourCost => labourHours * s.hourRate + s.designFee;
  double get partsPrice => partsCost * (1 + s.margin);
  double get subtotal => partsPrice + labourCost + servicesCost;
  double get taxAmount => subtotal * s.tax;
  double get total => subtotal + taxAmount;
  double get profit => partsPrice - partsCost + labourCost;

  /// Shopping list split by supplier ("Local", "AliExpress"...).
  Map<String, List<BuyLine>> bySupplier() {
    final out = <String, List<BuyLine>>{};
    for (final l in lines) {
      if (l.comp.cat == CompCat.service) continue;
      out.putIfAbsent(l.comp.supplier.isEmpty ? 'Otro' : l.comp.supplier, () => []).add(l);
    }
    return out;
  }

  /// Lines for the client (prices with margin, in CLP).
  List<QuoteLine> quoteLines(bool spanish) {
    final out = <QuoteLine>[];
    for (final l in lines) {
      final sec = QuoteSection.of(l.comp.cat);
      final cost = l.costClp(s.usdRate, s.chargeFullPacks);
      final price = sec == QuoteSection.labour ? cost : cost * (1 + s.margin);
      final qty = l.chargedWhole(s.chargeFullPacks) && l.comp.pack > 0 ? l.packs * l.comp.pack : l.qty;
      out.add(QuoteLine(sec, l.comp.name, qty, l.comp.unitOrDefault, price));
    }
    if (labourHours > 0) {
      out.add(QuoteLine(QuoteSection.labour, spanish ? 'Fabricación, armado y pruebas' : 'Building, assembly and tests',
          labourHours, spanish ? 'hora' : 'hour', labourHours * s.hourRate));
    }
    if (s.designFee > 0) {
      out.add(QuoteLine(QuoteSection.labour, spanish ? 'Diseño' : 'Design', 1, '', s.designFee));
    }
    return out;
  }

  Map<QuoteSection, double> sectionTotals(bool spanish) {
    final m = <QuoteSection, double>{};
    for (final q in quoteLines(spanish)) {
      m[q.section] = (m[q.section] ?? 0) + q.price;
    }
    return m;
  }

  /// Groups for "scan by groups": addressable groups in strip order.
  List<({String name, int count})> scanGroups() => [
        for (final g in groups)
          if (g.addressable && g.pixels > 0) (name: g.group.name, count: g.pixels)
      ];
}

double _fuseFor(double amps) {
  final need = amps * 1.25;
  for (final f in standardFuses) {
    if (f >= need) return f;
  }
  return standardFuses.last;
}

/// Group sizes before any wiring decision.
GroupResult measureGroup(PlanGroup g, ComponentLibrary lib) {
  final c = lib.byId(g.componentId);
  final copies = math.max(1, g.copies);
  if (c == null || !c.cat.isLight || c.spec('volts') <= 0) {
    return GroupResult(g, null, 0, 0, 0, 0, 0, 5, false);
  }
  if (c.cat == CompCat.module) {
    final u = math.max(0, g.units) * copies;
    return GroupResult(g, c, 0, u, (u * c.spec('pixelsPerUnit')).round(), (u * c.spec('ledsPerUnit', 1)).round(),
        u * c.spec('wattsPerUnit'), c.volts, c.addressable);
  }
  final pitch = c.spec('pixelsPerM') > 0 ? 1000 / c.spec('pixelsPerM') : 0.0;
  final perCopy = switch (g.mode) {
    // Drawn by hand: whole pixels on the drawn pieces.
    _ when g.hasStrip && pitch > 0 => StripDrawing.of(g.strip, pitch, endGapMm: g.stripGapMm).stripM,
    GroupMode.fill => _fillMetres(g),
    _ => g.lengthM,
  };
  final m = math.max(0.0, perCopy) * copies;
  // Pixels are counted per copy so each copy has whole pixels.
  final px = (perCopy * c.spec('pixelsPerM')).round() * copies;
  final leds = (perCopy * c.spec('ledsPerM')).round() * copies;
  return GroupResult(g, c, m, 0, px, leds, m * c.spec('wattsPerM'), c.volts, c.addressable);
}

/// Splits the addressable groups over data outputs of [maxPerOutput]
/// pixels. Returns the outputs (controller / port not set yet).
List<OutputResult> allocateOutputs(List<GroupResult> groups, int maxPerOutput) {
  final outs = <OutputResult>[];
  var pixel = 0;
  OutputResult? cur;
  for (var gi = 0; gi < groups.length; gi++) {
    final g = groups[gi];
    if (!g.addressable || g.pixels <= 0) continue;
    g.firstPixel = pixel;
    var left = g.pixels;
    if (cur == null || cur.volts != g.volts || cur.pixels + left > maxPerOutput) {
      // A group that fits on an output never gets cut: start a new one.
      cur = OutputResult(outs.length, 0, 0, g.volts);
      outs.add(cur);
    }
    while (left > 0) {
      final room = maxPerOutput - cur!.pixels;
      if (room <= 0) {
        cur = OutputResult(outs.length, 0, 0, g.volts);
        outs.add(cur);
        continue;
      }
      final take = math.min(room, left);
      cur.pieces.add(OutputPiece(gi, g.group.name, pixel, take));
      if (!g.outputs.contains(cur.index)) g.outputs.add(cur.index);
      pixel += take;
      left -= take;
    }
  }
  return outs;
}

/// The whole calculation.
PlanResult planSign(SignPlan plan, ComponentLibrary lib) {
  final s = plan.settings;
  final warnings = <PlanWarning>[];
  final rate = s.usdRate;
  double clp(Component c, double qtyUnits) => toClp(qtyUnits * c.unitPrice, c.currency, rate);

  // 1. Group sizes.
  final measured = [for (final g in plan.groups) measureGroup(g, lib)];
  for (final g in measured) {
    if (g.light == null) {
      final bad = lib.byId(g.group.componentId);
      warnings.add(bad != null && bad.cat.isLight
          ? PlanWarning('"${g.group.name}": "${bad.name}" no tiene voltaje en la biblioteca.',
              '"${g.group.name}": "${bad.name}" has no voltage in the library.',
              serious: true)
          : PlanWarning('"${g.group.name}": elige una cinta, neón o módulo de la biblioteca.',
              '"${g.group.name}": pick a strip, neon or module from the library.',
              serious: true));
    } else if (g.watts <= 0) {
      warnings.add(PlanWarning('"${g.group.name}": falta el largo, el área o la cantidad.',
          '"${g.group.name}": length, area or number missing.'));
    }
  }
  final voltages = {for (final g in measured) if (g.light != null && g.watts > 0) g.volts}.toList()..sort();

  // 2. Controller: the chosen one, or the cheapest set that fits.
  final relayChannels =
      measured.where((g) => g.light != null && !g.addressable && g.group.onRelay && g.watts > 0).length +
          s.extraRelays;
  final controllers = lib.ofCat(CompCat.controller);
  Component? ctl;
  List<GroupResult> groups = measured;
  List<OutputResult> outs = const [];
  var ctlCount = 0;
  if (controllers.isEmpty) {
    warnings.add(const PlanWarning('No hay controladores en la biblioteca.', 'No controllers in the library.',
        serious: true));
    outs = allocateOutputs(groups, 800);
  } else {
    final candidates = s.controllerId.isNotEmpty && lib.byId(s.controllerId) != null
        ? [lib.byId(s.controllerId)!]
        : controllers;
    double? bestCost;
    for (final c in candidates) {
      final trial = [for (final g in plan.groups) measureGroup(g, lib)];
      final per = math.max(1, c.spec('maxPixelsPerOutput', 800).round());
      final o = allocateOutputs(trial, per);
      final ports = math.max(1, c.spec('outputs', 1).round());
      final n = math.max(1, (o.length / ports).ceil());
      var cost = clp(c, n.toDouble());
      if (s.needMic && !c.flag('hasMic')) {
        final mic = lib.cheapest('mic', rate);
        if (mic != null) cost += clp(mic, 1);
      }
      if (!c.flag('levelShifter')) {
        final ls = lib.cheapest('levelShifter', rate);
        if (ls != null) cost += clp(ls, n.toDouble());
      }
      final builtInRelays = c.spec('relays').round() * n;
      if (relayChannels > builtInRelays) {
        cost += _relayCost(lib, relayChannels - builtInRelays, rate);
      }
      if (!_powersController(c, voltages)) {
        final buck = lib.cheapest('buck', rate);
        if (buck != null) cost += clp(buck, n.toDouble());
      }
      if (bestCost == null || cost < bestCost - 0.5) {
        bestCost = cost;
        ctl = c;
        groups = trial;
        outs = o;
        ctlCount = n;
      }
    }
    final ports = math.max(1, ctl!.spec('outputs', 1).round());
    outs = [
      for (final o in outs)
        OutputResult(o.index, o.index ~/ ports, o.index % ports, o.volts)..pieces.addAll(o.pieces)
    ];
    if (outs.isEmpty) ctlCount = groups.any((g) => g.light != null) ? 1 : 0;
  }

  // 3. Power feeds, supplies, cables and fuses per voltage. Power runs
  // along the chain like the data (through the jump cables between
  // letters), so a feed is needed every `maxRunM` metres of the chain,
  // not for every letter.
  final feeds = <Feed>[];
  final chains = <List<({int gi, double len, double watts, double start})>>[];
  for (final o in outs) {
    chains.add([
      for (final p in o.pieces)
        (
          gi: p.groupIndex,
          len: _lenOf(groups[p.groupIndex]) * p.count / groups[p.groupIndex].pixels,
          watts: groups[p.groupIndex].watts * p.count / groups[p.groupIndex].pixels,
          start: _lenOf(groups[p.groupIndex]) * (p.first - groups[p.groupIndex].firstPixel) / groups[p.groupIndex].pixels,
        )
    ]);
  }
  for (var gi = 0; gi < groups.length; gi++) {
    final g = groups[gi];
    if (g.light == null || g.watts <= 0 || (g.addressable && g.pixels > 0)) continue;
    chains.add([(gi: gi, len: _lenOf(g), watts: g.watts, start: 0.0)]);
  }
  for (var ci = 0; ci < chains.length; ci++) {
    var fill = 1.0; // > = 1: the next piece starts a new feed
    Feed? cur;
    var run = 0;
    for (final piece in chains[ci]) {
      final g = groups[piece.gi];
      final per = _runOf(g.light!);
      // A group that fits in one run is not cut between two feeds.
      if (fill > 1e-9 && piece.len <= per + 1e-9 && fill + piece.len / per > 1 + 1e-9) fill = 1;
      var left = piece.len;
      var offset = piece.start;
      while (left > 1e-9) {
        if (fill >= 1 - 1e-9) {
          cur = Feed(piece.gi, ci, run++, g.volts, 0, 0, offsetM: offset);
          cur.groupsFed.add(piece.gi);
          feeds.add(cur);
          fill = 0;
        }
        final take = math.min(left, (1 - fill) * per);
        if (!cur!.groupsFed.contains(piece.gi)) cur.groupsFed.add(piece.gi);
        cur.watts += piece.watts * take / piece.len * s.brightness;
        cur.metres += take;
        fill += take / per;
        left -= take;
        offset += take;
      }
    }
  }

  final banks = <PsuBank>[];
  for (final v in voltages) {
    final vf = feeds.where((f) => f.volts == v).toList();
    final need = vf.fold(0.0, (a, f) => a + f.watts);
    final biggestFeed = vf.fold(0.0, (a, f) => math.max(a, f.watts));
    final models = lib.ofCat(CompCat.psu).where((p) => p.spec('volts') == v && p.spec('watts') > 0).toList();
    if (models.isEmpty) {
      warnings.add(PlanWarning('No hay fuentes de ${_v(v)} en la biblioteca.', 'No ${_v(v)} power supplies in the library.',
          serious: true));
      continue;
    }
    PsuBank? best;
    double bestCost = double.infinity;
    for (final p in models) {
      final usable = p.spec('watts') * s.psuLoad;
      if (usable < biggestFeed) continue;
      final n = _binPack(vf.map((f) => f.watts).toList(), usable);
      final cost = clp(p, n.toDouble());
      if (cost < bestCost - 0.5 || (best != null && (cost - bestCost).abs() <= 0.5 && n < best.count)) {
        bestCost = cost;
        best = PsuBank(v, p, n, need);
      }
    }
    if (best == null) {
      models.sort((a, b) => b.spec('watts').compareTo(a.spec('watts')));
      final p = models.first;
      best = PsuBank(v, p, _binPack(vf.map((f) => f.watts).toList(), p.spec('watts') * s.psuLoad), need);
      warnings.add(PlanWarning(
          'Un tramo de ${_v(v)} pide más que la fuente más grande (${p.spec('watts').round()} W): agrega más puntos de inyección o una fuente mayor.',
          'One ${_v(v)} run needs more than the biggest supply (${p.spec('watts').round()} W): add more feeds or a bigger supply.',
          serious: true));
    }
    banks.add(best);
    // Assign feeds to supplies (first fit, biggest first) for the guide.
    final load = List<double>.filled(best.count, 0);
    final cap = best.psu.spec('watts') * s.psuLoad;
    final sorted = [...vf]..sort((a, b) => b.watts.compareTo(a.watts));
    for (final f in sorted) {
      var i = load.indexWhere((l) => l + f.watts <= cap + 1e-9);
      if (i < 0) i = load.indexOf(load.reduce(math.min));
      load[i] += f.watts;
      f.psu = ((banks.length - 1) << 8) | i;
    }
  }

  final powerCables = lib.ofRole('powerCable')..sort((a, b) => a.spec('mm2').compareTo(b.spec('mm2')));
  for (final f in feeds) {
    f.fuseAmps = _fuseFor(f.amps);
    if (f.amps * 1.25 > standardFuses.last) {
      warnings.add(PlanWarning(
          'Una inyección de ${_es(f.amps)} A supera el fusible más grande (${standardFuses.last.round()} A): divide el tramo en más inyecciones.',
          'A ${f.amps.toStringAsFixed(1)} A feed exceeds the biggest fuse (${standardFuses.last.round()} A): split it into more feeds.',
          serious: true));
    }
    if (powerCables.isEmpty) continue;
    final needMm2 = 2 * s.feedCableM * f.amps * copperResistivity / (f.volts * s.maxDrop);
    Component? pick;
    for (final c in powerCables) {
      // The cable must carry what its fuse lets through.
      final okAmps = c.spec('maxAmps') <= 0 || c.spec('maxAmps') >= f.fuseAmps;
      if (c.spec('mm2') >= needMm2 && okAmps) {
        pick = c;
        break;
      }
    }
    if (pick == null) {
      pick = powerCables.last;
      warnings.add(PlanWarning(
          'Un cable de ${_v(f.volts)} y ${_es(f.amps)} A necesita ${_es(needMm2)} mm²: acerca la fuente o divide el tramo.',
          'A ${_v(f.volts)} ${f.amps.toStringAsFixed(1)} A cable needs ${needMm2.toStringAsFixed(1)} mm²: move the supply closer or split the run.',
          serious: true));
    }
    f.cable = pick;
    final mm2 = pick.spec('mm2', 1);
    f.dropPct = 2 * s.feedCableM * f.amps * copperResistivity / mm2 / f.volts;
  }

  final jump = lib.cheapest('dataCable', rate);
  final jumpAmps = jump?.spec('maxAmps') ?? 0;
  if (jumpAmps > 0 && feeds.any((f) => f.groupsFed.length > 1 && f.amps > jumpAmps)) {
    final worst = feeds.where((f) => f.groupsFed.length > 1).fold(0.0, (a, f) => math.max(a, f.amps));
    warnings.add(PlanWarning(
        'Hasta ${_es(worst)} A pasan por los saltos entre letras (${jump!.name}, ${jumpAmps.round()} A): '
            'usa cable de poder para el + y GND de los saltos, o baja "Inyectar cada" de la cinta.',
        'Up to ${worst.toStringAsFixed(1)} A flow through the jumps between letters (${jump.name}, ${jumpAmps.round()} A): '
            'use power cable for + and GND of the jumps, or lower "Inject power every" of the strip.'));
  }

  // 4. Warnings about the result.
  if (ctl != null) {
    final maxAmps = ctl.spec('maxAmps');
    if (maxAmps > 0) {
      final through = feeds.where((f) => f.volts >= ctl!.spec('inputVmin') && f.volts <= ctl.spec('inputVmax'));
      final amps = through.fold(0.0, (a, f) => a + f.amps);
      if (amps > maxAmps) {
        warnings.add(PlanWarning(
            'Las cintas piden ${_es(amps)} A y la placa ${ctl.name} soporta ${maxAmps.round()} A: conecta la corriente de las cintas directo a la fuente (la guía lo indica).',
            'The strips draw ${amps.toStringAsFixed(1)} A and ${ctl.name} handles ${maxAmps.round()} A: wire strip power straight to the supply (see the guide).'));
      }
    }
    if (!_powersController(ctl, voltages) && voltages.isNotEmpty) {
      warnings.add(PlanWarning(
          '${ctl.name} necesita ${_v(ctl.spec('inputVmin'))}: se agrega un conversor a 5 V.',
          '${ctl.name} needs ${_v(ctl.spec('inputVmin'))}: a 5 V converter is added.'));
    }
  }
  if (voltages.length > 1) {
    warnings.add(PlanWarning(
        'El letrero mezcla ${voltages.map(_v).join(' y ')}: cada voltaje lleva su propia fuente y salida de datos. Une todas las tierras (GND).',
        'The sign mixes ${voltages.map(_v).join(' and ')}: each voltage has its own supply and data output. Join all grounds (GND).'));
  }
  for (final g in groups) {
    if (g.light != null && g.addressable && g.outputs.length > 1) {
      warnings.add(PlanWarning(
          '"${g.group.name}" tiene ${g.pixels} píxeles y se reparte en ${g.outputs.length} salidas: corta la cinta donde lo indica la guía.',
          '"${g.group.name}" has ${g.pixels} pixels and is split over ${g.outputs.length} outputs: cut the strip where the guide says.'));
    }
    if (g.light != null && !g.addressable && !g.group.onRelay && g.watts > 0) {
      warnings.add(PlanWarning('"${g.group.name}" es de un color y queda siempre encendido (sin relé).',
          '"${g.group.name}" is single colour and always on (no relay).'));
    }
  }
  for (final b in banks) {
    if (b.volts <= 5 && b.needWatts > 300) {
      warnings.add(PlanWarning(
          'Más de 300 W en 5 V (${b.needWatts.round()} W): considera cinta de 12 V o 24 V para letreros grandes (menos cables y calor).',
          'Over 300 W at 5 V (${b.needWatts.round()} W): consider 12 V or 24 V strip for big signs (fewer cables, less heat).'));
    }
  }

  // 5. Shopping list.
  final lines = <BuyLine>[];
  void add(Component? c, double qty, String why) {
    if (c == null || qty <= 0) return;
    final i = lines.indexWhere((l) => l.comp.id == c.id);
    if (i >= 0) {
      final old = lines[i];
      lines[i] = BuyLine(c, old.qty + qty, old.why == why ? why : '${old.why}; $why');
    } else {
      lines.add(BuyLine(c, qty, why));
    }
  }

  for (final g in groups) {
    if (g.light == null) continue;
    add(g.light, g.light!.cat == CompCat.module ? g.units.toDouble() : _round2(g.metres), g.group.name);
  }
  final usedOutputs = outs.length;
  if (ctl != null && ctlCount > 0) {
    add(ctl, ctlCount.toDouble(), 'controlador');
    if (s.needMic && !ctl.flag('hasMic')) add(lib.cheapest('mic', rate), 1, 'música');
    if (s.needClock) add(lib.cheapest('rtc', rate), 1, 'horario');
    if (!ctl.flag('levelShifter') && usedOutputs > 0) {
      final ls = lib.cheapest('levelShifter', rate);
      if (ls != null) {
        final ch = math.max(1, ls.spec('channels', 4).round());
        var n = 0;
        for (var k = 0; k < ctlCount; k++) {
          final o = outs.where((x) => x.controller == k).length;
          n += (o / ch).ceil();
        }
        add(ls, n.toDouble(), 'datos 5 V');
      }
    }
    final builtIn = ctl.spec('relays').round() * ctlCount;
    if (relayChannels > builtIn) {
      for (final e in _relayPick(lib, relayChannels - builtIn, rate).entries) {
        add(e.key, e.value.toDouble(), 'relés');
      }
    }
    if (!_powersController(ctl, voltages) && voltages.isNotEmpty) {
      add(lib.cheapest('buck', rate), ctlCount.toDouble(), '5 V para el ESP32');
    }
    if (s.enclosure) add(lib.cheapest('enclosure', rate), ctlCount.toDouble(), 'controlador');
  }
  add(lib.cheapest('capacitor', rate), usedOutputs.toDouble(), 'inicio de cada salida');
  add(lib.cheapest('resistor', rate), usedOutputs.toDouble(), 'línea de datos');
  for (final b in banks) {
    add(b.psu, b.count.toDouble(), 'fuente ${_v(b.volts)}');
    add(lib.cheapest('terminal', rate), b.count.toDouble(), 'distribución');
    add(lib.cheapest('mainsCable', rate), b.count.toDouble(), '220 V');
  }
  for (final f in feeds) {
    add(f.cable, s.feedCableM, 'inyección');
  }
  final fuseCounts = <double, int>{};
  for (final f in feeds) {
    fuseCounts[f.fuseAmps] = (fuseCounts[f.fuseAmps] ?? 0) + 1;
  }
  for (final e in fuseCounts.entries) {
    final exact = lib.cheapest('fuse', rate, where: (c) => c.spec('amps') == e.key);
    final any = lib.cheapest('fuse', rate, where: (c) => c.spec('amps') >= e.key) ?? lib.cheapest('fuse', rate);
    add(exact ?? any, e.value.toDouble(), 'fusible ${_es(e.key)} A');
  }
  add(lib.cheapest('fuseHolder', rate), feeds.length.toDouble(), 'un fusible por inyección');
  final groupCopies = groups.where((g) => g.light != null && g.watts > 0).fold(0, (a, g) => a + math.max(1, g.group.copies));
  final jumps = math.max(0, groupCopies - usedOutputs);
  add(lib.cheapest('dataCable', rate), _round2(usedOutputs * s.dataCableM + jumps * s.jumpCableM),
      'datos y saltos entre grupos');
  if (s.connectors) add(lib.cheapest('connector', rate), groupCopies.toDouble(), 'un par por grupo');
  final joints = groupCopies * 2 + feeds.length;
  add(lib.cheapest('heatShrink', rate), joints.toDouble(), 'soldaduras');
  for (final e in plan.extras) {
    final c = lib.byId(e.componentId);
    if (c == null) {
      warnings.add(PlanWarning('Un extra usa "${e.componentId}", que ya no está en la biblioteca.',
          'An extra uses "${e.componentId}", which is no longer in the library.'));
      continue;
    }
    add(c, e.qty, e.notes.isEmpty ? 'extra' : e.notes);
  }

  // 6. Labour.
  final unitsAsMetres = groups.fold(0.0, (a, g) => a + g.units / 10);
  final labour = groups.isEmpty
      ? 0.0
      : s.hoursSetup + s.hoursPerMetre * (groups.fold(0.0, (a, g) => a + g.metres) + unitsAsMetres) +
          s.hoursPerGroup * groupCopies + s.hoursInstall;

  return PlanResult(
    plan: plan,
    groups: groups,
    outputs: outs,
    controller: ctl,
    controllerCount: ctlCount,
    psus: banks,
    feeds: feeds,
    lines: lines,
    warnings: warnings,
    labourHours: labour,
  );
}

/// Supply index inside its bank (see [Feed.psu]).
({int bank, int unit}) psuOf(Feed f) => (bank: f.psu >> 8, unit: f.psu & 0xff);

bool _powersController(Component c, List<double> voltages) {
  if (voltages.isEmpty) return true;
  final lo = c.spec('inputVmin', 5);
  final hi = c.spec('inputVmax', 5);
  return voltages.any((v) => v >= lo - 0.01 && v <= hi + 0.01);
}

int _binPack(List<double> items, double cap) {
  final sorted = [...items]..sort((a, b) => b.compareTo(a));
  final bins = <double>[];
  for (final w in sorted) {
    final i = bins.indexWhere((b) => b + w <= cap + 1e-9);
    if (i >= 0) {
      bins[i] += w;
    } else {
      bins.add(w);
    }
  }
  return math.max(1, bins.length);
}

double _relayCost(ComponentLibrary lib, int channels, double rate) {
  var cost = 0.0;
  for (final e in _relayPick(lib, channels, rate).entries) {
    cost += toClp(e.key.unitPrice * e.value, e.key.currency, rate);
  }
  return cost;
}

/// Cheapest mix of relay modules for [channels] channels (one model).
Map<Component, int> _relayPick(ComponentLibrary lib, int channels, double rate) {
  final mods = lib.ofRole('relay');
  if (mods.isEmpty || channels <= 0) return const {};
  Component? best;
  var bestN = 0;
  var bestCost = double.infinity;
  for (final m in mods) {
    final ch = math.max(1, m.spec('channels', 1).round());
    final n = (channels / ch).ceil();
    final cost = toClp(m.unitPrice * n, m.currency, rate);
    if (cost < bestCost) {
      bestCost = cost;
      best = m;
      bestN = n;
    }
  }
  return {best!: bestN};
}

/// Length used for power runs: metres for strips, units for modules.
double _lenOf(GroupResult g) => g.light?.cat == CompCat.module ? g.units.toDouble() : g.metres;

double _runOf(Component c) =>
    c.cat == CompCat.module ? math.max(1.0, c.spec('maxRunUnits', 50)) : math.max(0.2, c.spec('maxRunM', 5));

String _es(double v, [int d = 1]) => v.toStringAsFixed(d).replaceAll('.', ',');

double _round2(double v) => (v * 100).ceil() / 100;

String _v(double v) => '${v == v.roundToDouble() ? v.round() : v} V';

/// Strip for a fill group: with a drawing, the real columns inside each
/// closed piece (see fill.dart); without one (or with no closed piece),
/// area / spacing.
double _fillMetres(PlanGroup g) {
  if (g.spacingCm <= 0) return 0;
  final columns = g.hasShape ? fillLengthM(g.shape, g.spacingCm) : 0.0;
  return columns > 0 ? columns : g.areaM2 / (g.spacingCm / 100);
}
