import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  final lib = defaultLibrary();

  group('component library', () {
    test('default ids are unique and every light has its numbers', () {
      final ids = <String>{};
      for (final c in defaultComponents) {
        expect(ids.add(c.id), isTrue, reason: 'duplicate ${c.id}');
        if (c.cat == CompCat.led || c.cat == CompCat.neon) {
          expect(c.spec('volts'), greaterThan(0), reason: c.id);
          expect(c.spec('wattsPerM'), greaterThan(0), reason: c.id);
          expect(c.spec('maxRunM'), greaterThan(0), reason: c.id);
        }
        if (c.cat == CompCat.psu) expect(c.spec('watts'), greaterThan(0), reason: c.id);
      }
    });

    test('Excel numbers', () {
      expect(parseNumber('12.000'), 12000);
      expect(parseNumber('\$ 1.234.567'), 1234567);
      expect(parseNumber('14,4'), 14.4);
      expect(parseNumber('1.234,5'), 1234.5);
      expect(parseNumber('1,234.5'), 1234.5);
      expect(parseNumber('2.5'), 2.5);
      expect(parseNumber(''), isNull);
    });

    test('CSV round trip keeps prices, specs and text with ; and quotes', () {
      final odd = defaultComponents.first.copyWith(id: 'x1', name: 'Cinta "nueva"; 5 V', price: 12345.5);
      final csv = ComponentLibrary([odd, ...defaultComponents.skip(1)]).toCsv();
      final back = ComponentLibrary.fromCsv(csv);
      expect(back.length, defaultComponents.length);
      expect(back.first.name, 'Cinta "nueva"; 5 V');
      expect(back.first.price, 12345.5);
      expect(back.first.specs, odd.specs);
      expect(back.every((c) => c.custom), isTrue);
    });

    test('JSON round trip', () {
      final back = ComponentLibrary.fromJsonText(lib.toJsonText());
      expect(back.items.length, lib.items.length);
      expect(back.byId('ctl-gledopto-616wl')!.flag('hasMic'), isTrue);
    });

    test('merge: user items win, deleted defaults stay deleted, new defaults appear', () {
      final mine = lib.byId('psu-5v-40a')!.copyWith(price: 1, custom: true);
      final own = const Component(id: 'my-led', cat: CompCat.led, name: 'Mi LED', custom: true);
      final merged = ComponentLibrary.merge(defaultComponents, [mine, own], {'psu-5v-10a'});
      expect(merged.byId('psu-5v-40a')!.price, 1);
      expect(merged.byId('my-led'), isNotNull);
      expect(merged.byId('psu-5v-10a'), isNull);
      expect(merged.byId('led-ws2812b-5v-60'), isNotNull);
    });
  });

  group('planner', () {
    test('Pixel Fox test sign: 190 pixels, one ESP32, one 5 V supply', () {
      final r = planSign(SignPlan.example(), lib);
      expect(r.pixels, 190);
      expect(r.groups.first.pixels, 116);
      expect(r.scanGroups().map((g) => g.count).fold(0, (a, b) => a + b), 190);
      expect(r.outputs.length, 1);
      expect(r.controller!.id, 'ctl-esp32-devkit');
      expect(r.controllerCount, 1);
      expect(r.psus.single.volts, 5);
      // 6.35 m x 9 W/m = 57 W, at 80 % load -> one 100 W supply.
      expect(r.maxWatts, closeTo(57.15, 0.01));
      expect(r.psus.single.psu.id, 'psu-5v-20a');
      expect(r.psus.single.count, 1);
      // Fox feed 34.8 W / 5 V = 7 A -> 10 A fuse.
      final fox = r.feeds.firstWhere((f) => f.groupIndex == 0);
      expect(fox.fuseAmps, 10);
      expect(fox.dropPct, lessThanOrEqualTo(0.03));
      // Mic + clock + level shifter for a bare DevKit.
      final ids = r.lines.map((l) => l.comp.id).toSet();
      expect(ids, containsAll(['acc-inmp441', 'acc-ds3231', 'acc-level-shifter', 'ctl-esp32-devkit']));
      expect(r.total, greaterThan(r.subtotal));
      expect(r.total, closeTo(r.subtotal * 1.19, 1));
    });

    test('a group too big for one output is split', () {
      final plan = SignPlan(groups: [
        const PlanGroup(name: 'Logo', componentId: 'led-ws2812b-5v-60', lengthM: 20), // 1200 px
      ], settings: const PlanSettings(controllerId: 'ctl-esp32-devkit'));
      final r = planSign(plan, lib);
      expect(r.outputs.length, 2);
      expect(r.outputs[0].pixels, 800);
      expect(r.outputs[1].pixels, 400);
      expect(r.outputs[1].first, 800);
      expect(r.groups.single.outputs, [0, 1]);
      // 13.3 m + 6.7 m chains, a feed every 2.5 m = 6 + 3.
      expect(r.feeds.length, 9);
    });

    test('groups are never cut when they fit on a new output', () {
      final plan = SignPlan(groups: [
        for (var i = 0; i < 3; i++) PlanGroup(name: 'L$i', componentId: 'led-ws2812b-5v-60', lengthM: 5), // 300 px
      ], settings: const PlanSettings(controllerId: 'ctl-esp32-devkit'));
      final r = planSign(plan, lib);
      expect(r.outputs.map((o) => o.pixels), [600, 300]);
      expect(r.groups.map((g) => g.firstPixel), [0, 300, 600]);
    });

    test('mixed voltages: own outputs and supplies; 12 V sign gets a 5 V converter for the DevKit', () {
      final plan = SignPlan(groups: [
        const PlanGroup(name: 'A', componentId: 'led-ws2811-12v-60', lengthM: 3),
        const PlanGroup(name: 'Neon', componentId: 'neon-mono-12v', lengthM: 2),
      ], settings: const PlanSettings(controllerId: 'ctl-esp32-devkit'));
      final r = planSign(plan, lib);
      expect(r.groups[0].pixels, 60);
      expect(r.groups[1].addressable, isFalse);
      expect(r.outputs.length, 1);
      final ids = r.lines.map((l) => l.comp.id).toSet();
      expect(ids, contains('acc-buck-5v'));
      expect(ids, contains('acc-relay-1ch'));
      expect(r.psus.single.volts, 12);
    });

    test('Gledopto is picked when the sign is 12 V and needs the mic (no converter, no extra mic)', () {
      final plan = SignPlan(groups: [
        for (var i = 0; i < 9; i++) PlanGroup(name: 'G$i', componentId: 'led-ws2811-12v-60', lengthM: 3),
      ], settings: const PlanSettings(controllerId: 'ctl-gledopto-616wl'));
      final r = planSign(plan, lib);
      final ids = r.lines.map((l) => l.comp.id).toSet();
      expect(ids.contains('acc-inmp441'), isFalse);
      expect(ids.contains('acc-buck-5v'), isFalse);
      expect(ids.contains('acc-level-shifter'), isFalse);
      expect(r.pixels, 540);
    });

    test('fill mode: rows of strip over an area', () {
      final g = measureGroup(
          const PlanGroup(name: 'Caja', componentId: 'led-ws2811-12v-60', mode: GroupMode.fill, areaM2: 0.5, spacingCm: 10),
          lib);
      expect(g.metres, closeTo(5, 1e-9));
      expect(g.pixels, 100);
    });

    test('copies and modules', () {
      final g = measureGroup(
          const PlanGroup(name: 'M', componentId: 'mod-ws2811-12v-3led', mode: GroupMode.units, units: 30, copies: 2),
          lib);
      expect(g.pixels, 60);
      expect(g.watts, closeTo(43.2, 1e-9));
    });

    test('plan file round trip', () {
      final p = SignPlan.example();
      final back = SignPlan.fromJsonText(p.toJsonText());
      expect(back.groups.length, p.groups.length);
      expect(back.groups.first.lengthM, p.groups.first.lengthM);
      expect(back.extras.first.componentId, 'mat-pvc-10mm');
      expect(back.settings.tax, 0.19);
    });

    test('money', () {
      expect(money(1234567), '\$ 1.234.567');
      expect(money(950, currency: 'USD'), 'US\$ 1.00');
      expect(num2(2.50), '2,5');
    });
  });
}

// PDFs are checked in pdf_test.dart.
