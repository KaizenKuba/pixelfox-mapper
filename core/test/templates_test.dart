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
    expect(planTemplates[2].plan(es: false).groups.first.name, 'Circle');
  });
}
