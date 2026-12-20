import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  final lib = ComponentLibrary(defaultComponents);

  test('the example sign uses far less than glass neon of the same length', () {
    final r = planSign(SignPlan.example(), lib);
    final c = NeonComparison.of(r)!;
    // The example is all outline strip, so the whole plan is compared.
    expect(c.metres, closeTo(r.metres, 1e-9));
    expect(c.ledCostPerMonth, closeTo(r.energyCostPerMonth, 1e-6));
    // Glass: metres x 18 W x 12 h x 30 days.
    expect(c.glassKwhPerMonth, closeTo(r.metres * 18 * 12 * 30 / 1000, 1e-9));
    expect(c.savingPerYear, closeTo((c.glassCostPerMonth - c.ledCostPerMonth) * 12, 1e-6));
    expect(c.percentLess, inInclusiveRange(1, 99));
  });

  test('the quote names the yearly saving and low voltage', () {
    final r = planSign(SignPlan.example(), lib);
    final pts = sellingPoints(r).join('\n');
    expect(pts, contains('neón de vidrio'));
    expect(pts, contains('menos electricidad'));
    expect(pts, contains('baja tensión (5 V)'));
  });

  test('fill and module groups are not compared with glass neon', () {
    final ex = SignPlan.example();
    final plan = ex.copyWith(groups: [for (final g in ex.groups) g.copyWith(mode: GroupMode.fill, areaM2: 0.5)]);
    final r = planSign(plan, lib);
    expect(r.metres, greaterThan(0));
    expect(NeonComparison.of(r), isNull);
    expect(sellingPoints(r).join('\n'), isNot(contains('neón de vidrio')));
  });

  test('a plan without metres has no comparison', () {
    final r = planSign(SignPlan.example().copyWith(groups: const []), lib);
    expect(NeonComparison.of(r), isNull);
  });

  test('default kWh price follows Chile 2026', () {
    expect(const PlanSettings().kwhPrice, 250);
  });
}
