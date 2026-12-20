import 'calc.dart';
import 'plan.dart';

/// Sales argument for the quote: the same sign as classic glass neon.
///
/// Glass neon (tube + high-voltage transformer) is usually quoted at
/// 15–20 W per metre and is always on at full power; we use the middle,
/// [glassNeonWattsPerMetre]. The LED sign uses [PlanResult.avgWatts]
/// (shows are not all white). Both run the plan's hours a day, 30 days a
/// month, at the plan's kWh price. Only outline groups are compared.
const double glassNeonWattsPerMetre = 18;

/// Months per year used to turn the monthly figures into a yearly saving.
const int _monthsPerYear = 12;

class NeonComparison {
  /// Metres of outline light (strip or neon flex along a line) in the
  /// plan. Fills and modules are left out: nobody would make a light box
  /// or a pixel screen from glass neon.
  final double metres;

  /// Electricity cost of those outline groups only.
  final double ledCostPerMonth;
  final double glassKwhPerMonth;
  final double glassCostPerMonth;

  const NeonComparison._(this.metres, this.ledCostPerMonth, this.glassKwhPerMonth, this.glassCostPerMonth);

  /// Null when the plan has no outline light or the LED sign would not
  /// use less (nothing to sell then).
  static NeonComparison? of(PlanResult r) {
    final outline = r.groups.where((g) => g.group.mode == GroupMode.outline && g.metres > 0 && g.watts > 0);
    final m = outline.fold(0.0, (a, g) => a + g.metres);
    if (m <= 0) return null;
    final s = r.s;
    final ledWatts = outline.fold(0.0, (a, g) => a + g.watts) * s.brightness * s.avgLoad;
    final ledCost = ledWatts * s.hoursPerDay * 30 / 1000 * s.kwhPrice;
    final glassKwh = m * glassNeonWattsPerMetre * s.hoursPerDay * 30 / 1000;
    final c = NeonComparison._(m, ledCost, glassKwh, glassKwh * s.kwhPrice);
    return c.savingPerMonth > 0 ? c : null;
  }

  double get savingPerMonth => glassCostPerMonth - ledCostPerMonth;
  double get savingPerYear => savingPerMonth * _monthsPerYear;

  /// How much less electricity the LED sign uses, 0..100.
  int get percentLess => glassCostPerMonth <= 0 ? 0 : (100 * savingPerMonth / glassCostPerMonth).round();
}

/// Highest voltage still called "low voltage" on the quote.
const double _lowVoltageMax = 50;

/// Voltage range of the lit groups, e.g. (5, 12), or null when there is
/// no light or any group runs above [_lowVoltageMax].
(double, double)? lightVoltages(PlanResult r) {
  final v = [for (final g in r.groups) if (g.light != null && g.watts > 0) g.volts];
  if (v.isEmpty || v.any((x) => x <= 0 || x > _lowVoltageMax)) return null;
  v.sort();
  return (v.first, v.last);
}
