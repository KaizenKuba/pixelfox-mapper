import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

/// Cases found by the code review (ECC flutter-reviewer), kept as tests.
void main() {
  final lib = defaultLibrary();

  test('numbers after Z do not freeze the SVG parser', () {
    final p = parsePathData('M0 0 L10 0 Z 5 5 M0 0 L0 10');
    expect(p.length, 2);
  });

  test('compact arc flags before a decimal (svgo output)', () {
    final p = parsePathData('M0 0 a1 1 0 01.5 0');
    expect(SvgPart('a', p).lengthMm, greaterThan(0.5));
  });

  test('CSV keeps specs with three decimals', () {
    final c = defaultComponents.first.copyWith(specs: {'maxRunM': 1.125, 'wattsPerM': 0.072});
    final back = ComponentLibrary.fromCsv(ComponentLibrary([c]).toCsv()).single;
    expect(back.spec('maxRunM'), 1.125);
    expect(back.spec('wattsPerM'), 0.072);
  });

  test('USD money rounds cents once, negatives keep their sign', () {
    expect(money(12.996, currency: 'USD', usdRate: 1), 'US\$ 13.00');
    expect(money(-5.5, currency: 'USD', usdRate: 1), '-US\$ 5.50');
  });

  test('cable always carries its fuse current', () {
    final plan = SignPlan(groups: [
      const PlanGroup(name: 'A', componentId: 'led-24v-addr-60', lengthM: 9),
    ], settings: const PlanSettings(brightness: 0.95));
    final r = planSign(plan, lib);
    for (final f in r.feeds) {
      expect(f.cable!.spec('maxAmps'), greaterThanOrEqualTo(f.fuseAmps));
    }
  });

  test('feeds on the second output of a split group are placed from the group start', () {
    final plan = SignPlan(groups: [
      const PlanGroup(name: 'C', componentId: 'led-ws2811-12v-60', lengthM: 60), // 1200 px
    ], settings: const PlanSettings(controllerId: 'ctl-esp32-devkit'));
    final r = planSign(plan, lib);
    final second = r.feeds.where((f) => f.chain == 1).toList();
    expect(second.first.offsetM, closeTo(40, 1e-6));
  });

  test('supply load is the real share of the supply', () {
    final r = planSign(SignPlan.example(), lib);
    final b = r.psus.single;
    expect(b.loadPct, closeTo(r.maxWatts / b.capacity, 1e-9));
  });

  test('a light with 0 V is reported, not a crash', () {
    final bad = lib.upsert(lib.byId('led-ws2812b-5v-30')!.copyWith(specs: {'volts': 0, 'pixelsPerM': 30, 'wattsPerM': 9}));
    final r = planSign(SignPlan.example(), bad);
    expect(r.warnings.any((w) => w.serious), isTrue);
    expect(() => buildGuide(r), returnsNormally);
  });
}
