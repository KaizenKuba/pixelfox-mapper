import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  final lib = defaultLibrary();

  test('every template uses only components from the library', () {
    for (final t in planTemplates) {
      final ids = [...t.plan().groups.map((g) => g.componentId), ...t.plan().extras.map((e) => e.componentId)];
      for (final id in ids) {
        expect(lib.byId(id), isNotNull, reason: '${t.id} uses unknown $id');
      }
    }
  });

  test('every template plans to a working sign with LEDs and a power supply', () {
    for (final t in planTemplates) {
      final r = planSign(t.plan(), lib);
      expect(r.pixels, greaterThan(0), reason: t.id);
      expect(r.groups, hasLength(t.plan().groups.length), reason: t.id);
      expect(r.psus, isNotEmpty, reason: t.id);
      expect(r.warnings.where((w) => w.serious), isEmpty, reason: '${t.id}: ${r.warnings.map((w) => w.es)}');
    }
  });

  test('templates with a drawing place every LED without scanning', () {
    for (final t in planTemplates.where((t) => t.plan().groups.any((g) => g.hasShape))) {
      final l = SignLayout.fromResult(planSign(t.plan(), lib));
      expect(l.missing, isEmpty, reason: t.id);
    }
  });

  test('start keeps the user settings and template ids are unique', () {
    const s = PlanSettings(margin: 0.55);
    expect(planTemplates.first.start(s).settings.margin, 0.55);
    expect(planTemplates.map((t) => t.id).toSet(), hasLength(planTemplates.length));
    expect(planTemplates.firstWhere((t) => t.id == 'neon').plan(es: false).groups.first.name, 'Circle');
  });

  test("Mamfred's signs come first: pixel sign 2 x 1 m, LED neon, acrylic letters", () {
    expect(planTemplates.take(3).map((t) => t.id), ['pixelsign', 'ledneon', 'acrylic']);
    final lib = defaultLibrary();
    final r = planSign(planTemplates.first.plan(), lib);
    expect(r.pixels, 450); // columns every 3 cm: 0.45 m² / 0.03 m = 15 m of 30 LED/m
    expect(planTemplates.first.plan().groups.every((g) => g.mode == GroupMode.fill && g.spacingCm == 3), isTrue);
    final ids = r.lines.map((l) => l.comp.id).toSet();
    expect(ids, containsAll(['mat-acm-3mm', 'mat-pvc-10mm', 'mat-pvc-5mm', 'srv-uv-print']));
  });
}
